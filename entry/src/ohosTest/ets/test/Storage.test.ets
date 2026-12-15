import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { afterEach, beforeEach, describe, expect, it } from '@ohos/hypium';
import { DeviceFault } from '../../../main/ets/models/DeviceFault';
import { CargoStage, ExitId, LineStatus, LogType, MotionState } from '../../../main/ets/models/Enums';
import { RuntimeCheckpoint } from '../../../main/ets/models/SimulationState';
import { createDefaultRuleSet } from '../../../main/ets/services/DefaultRules';
import { StorageService } from '../../../main/ets/services/StorageService';
import { Database, readPayload } from '../../../main/ets/storage/Database';
import { LogFilter } from '../../../main/ets/storage/LogRepository';
import { PreferencesStore, UiPreferences } from '../../../main/ets/storage/PreferencesStore';
import { StorageCodec } from '../../../main/ets/storage/StorageCodec';
import { activeCargoTransition, completedTransition, nextTransition } from './StorageFixtures';

const TEST_DATABASE = 'sorting_line_m2_tests.db';
const TEST_PREFERENCES = 'sorting_line_m2_test_ui';

async function rejects(action: () => Promise<void>): Promise<void> {
  let rejected = false;
  try { await action(); } catch (_) { rejected = true; }
  expect(rejected).assertTrue();
}

export default function storageTest() {
  describe('M2Storage', () => {
    let service: StorageService;
    let context: common.Context;
    beforeEach(async (): Promise<void> => {
      context = (await abilityDelegatorRegistry.getAbilityDelegator().getCurrentTopAbility()).context;
      await relationalStore.deleteRdbStore(context, TEST_DATABASE);
      service = await StorageService.open(context, TEST_DATABASE);
    });
    afterEach(async (): Promise<void> => {
      if (service !== undefined) { await service.close(); }
      await relationalStore.deleteRdbStore(context, TEST_DATABASE);
    });

    it('first_open_initializes_default_data_once', 0, async (): Promise<void> => {
      expect(service.recovery.status).assertEqual('EMPTY');
      expect((await service.rules.load()).rules.length).assertEqual(3);
      expect((await service.configurations.load()).devices.sensors.length).assertEqual(3);
      await service.close();
      service = await StorageService.open(context, TEST_DATABASE);
      expect((await service.rules.load()).version).assertEqual(1);
    });

    it('rules_are_immutable_versioned_and_survive_reopen', 0, async (): Promise<void> => {
      const rules = await service.rules.load();
      rules.version = 2; rules.rules[0].name = '新重货规则';
      await service.rules.saveVersion(rules);
      rules.rules[0].name = '外部修改';
      expect((await service.rules.loadVersion(1)).rules[0].name).assertEqual('红色重货');
      await service.close();
      service = await StorageService.open(context, TEST_DATABASE);
      expect((await service.rules.load()).rules[0].name).assertEqual('新重货规则');
      await rejects(async (): Promise<void> => { await service.rules.saveVersion(createDefaultRuleSet()); });
    });

    it('invalid_rules_are_not_written', 0, async (): Promise<void> => {
      const rules = await service.rules.load(); rules.version = 2; rules.rules[0].conditions = [];
      await rejects(async (): Promise<void> => { await service.rules.saveVersion(rules); });
      expect((await service.rules.load()).version).assertEqual(1);
    });

    it('configuration_survives_reopen_and_stale_save_is_rejected', 0, async (): Promise<void> => {
      const config = await service.configurations.load();
      config.revision++; config.devices.speedMmPerSec = 900; config.simulation.generationIntervalMs = 2000;
      await service.configurations.save(config);
      await service.close(); service = await StorageService.open(context, TEST_DATABASE);
      expect((await service.configurations.load()).devices.speedMmPerSec).assertEqual(900);
      expect((await service.configurations.load()).simulation.generationIntervalMs).assertEqual(2000);
      await rejects(async (): Promise<void> => { await service.configurations.save(config); });
    });

    it('active_site_restores_paused_with_position_and_decision', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const transition = activeCargoTransition(first);
      await service.runtime.commitTransition(transition);
      await service.close(); service = await StorageService.open(context, TEST_DATABASE);
      const restored = service.recovery;
      expect(restored.status).assertEqual('RESTORED');
      const cp = restored.checkpoint as RuntimeCheckpoint;
      expect(cp.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      expect(cp.stateDto.conveyor.motion).assertEqual(MotionState.STOPPED);
      expect(cp.stateDto.cargos[0].distanceMm).assertEqual(1234.5);
      expect(cp.stateDto.cargos[0].decision.targetExit).assertEqual(ExitId.A);
      expect(cp.stateDto.faults.length).assertEqual(0);
      expect((await service.runtime.statistics()).activeCount).assertEqual(1);
    });

    it('faults_are_real_instances_after_restore', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const transition = nextTransition(first);
      const fault = new DeviceFault(); fault.id = 'fault-1'; fault.deviceId = 'conveyor-main';
      fault.raisedAtMs = 1500; fault.active = false;
      transition.checkpoint.stateDto.faults.push(fault);
      await service.runtime.commitTransition(transition);
      const restored = await service.runtime.restore();
      const cp = restored.checkpoint as RuntimeCheckpoint;
      expect(cp.stateDto.lineStatus).assertEqual(LineStatus.FAULTED);
      expect(cp.stateDto.faults[0].isBlocking()).assertTrue();
      await rejects(async (): Promise<void> => { await service.runtime.beginSession(3000); });
    });

    it('completion_result_log_and_checkpoint_commit_once', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const active = activeCargoTransition(first); await service.runtime.commitTransition(active);
      const done = completedTransition(active.checkpoint);
      expect(await service.runtime.commitTransition(done)).assertTrue();
      expect(await service.runtime.commitTransition(done)).assertFalse();
      const stats = await service.runtime.statistics();
      expect(stats.completedA).assertEqual(1); expect(stats.activeCount).assertEqual(0);
      const page = await service.logs.query(new LogFilter());
      expect(page.items.length).assertEqual(2);
      await service.close(); service = await StorageService.open(context, TEST_DATABASE);
      expect((await service.runtime.statistics()).completedA).assertEqual(1);
    });

    it('recent_completed_reads_committed_results_newest_first_and_excludes_cancelled', 0, async (): Promise<void> => {
      expect((await service.runtime.recentCompleted()).length).assertEqual(0);
      let checkpoint = await service.runtime.beginSession(1000);
      const ids: string[] = [];
      for (let i = 0; i < 2; i++) {
        const active = activeCargoTransition(checkpoint); await service.runtime.commitTransition(active);
        const done = completedTransition(active.checkpoint); await service.runtime.commitTransition(done);
        ids.push(done.results[0].id); checkpoint = done.checkpoint;
      }
      const active = activeCargoTransition(checkpoint); await service.runtime.commitTransition(active);
      const cancelled = completedTransition(active.checkpoint);
      cancelled.results[0].stage = CargoStage.CANCELLED;
      cancelled.results[0].actualExit = ExitId.NONE;
      cancelled.events[0].type = LogType.CANCELLED;
      await service.runtime.commitTransition(cancelled);

      const one = await service.runtime.recentCompleted(1);
      expect(one.length).assertEqual(1); expect(one[0].id).assertEqual(ids[1]);
      expect(one[0].actualExit).assertEqual(ExitId.A); expect(one[0].measurement.weightGrams).assertEqual(6000);
      expect(one[0].decision.ruleId).assertEqual('heavy-red');
      await service.close(); service = await StorageService.open(context, TEST_DATABASE);
      const all = await service.runtime.recentCompleted(10);
      expect(all.length).assertEqual(2); expect(all[0].id).assertEqual(ids[1]); expect(all[1].id).assertEqual(ids[0]);
      await rejects(async (): Promise<void> => { await service.runtime.recentCompleted(0); });
      await rejects(async (): Promise<void> => { await service.runtime.recentCompleted(51); });
      await rejects(async (): Promise<void> => { await service.runtime.recentCompleted(1.5); });
    });

    it('recent_completed_rejects_inconsistent_result_payload', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const active = activeCargoTransition(first); await service.runtime.commitTransition(active);
      const done = completedTransition(active.checkpoint); await service.runtime.commitTransition(done);
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql('UPDATE cargo_results SET exit_id=? WHERE cargo_id=?', [ExitId.B, done.results[0].id]);
      });
      await rejects(async (): Promise<void> => { await service.runtime.recentCompleted(); });
    });

    it('statistics_groups_committed_results_into_seven_local_days', 0, async (): Promise<void> => {
      const today = new Date(); today.setHours(12, 0, 0, 0);
      const now = today.getTime();
      const initial = await service.runtime.beginSession(now - 3000);
      const active = activeCargoTransition(initial);
      await service.runtime.commitTransition(active);
      const completed = completedTransition(active.checkpoint);
      await service.runtime.commitTransition(completed);

      const stats = await service.runtime.statistics(now);
      expect(stats.timeBuckets.length).assertEqual(7);
      expect(stats.timeBuckets[6].startAtMs <= now).assertTrue();
      expect(stats.timeBuckets[6].completed).assertEqual(1);
      expect(stats.completedA).assertEqual(1);
    });

    it('storage_failure_rolls_back_all_writes_and_retry_succeeds', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const active = activeCargoTransition(first); await service.runtime.commitTransition(active);
      const done = completedTransition(active.checkpoint);
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql("CREATE TRIGGER m2_fail_checkpoint BEFORE INSERT ON runtime_checkpoint BEGIN SELECT RAISE(ABORT,'m2 injected failure'); END");
      });
      await rejects(async (): Promise<void> => { await service.runtime.commitTransition(done); });
      expect((await service.runtime.statistics()).completedA).assertEqual(0);
      expect((await service.logs.query(new LogFilter())).items.length).assertEqual(1);
      const restored = (await service.runtime.restore()).checkpoint as RuntimeCheckpoint;
      expect(restored.stateRevision).assertEqual(active.checkpoint.stateRevision);
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql('DROP TRIGGER m2_fail_checkpoint');
      });
      expect(await service.runtime.commitTransition(done)).assertTrue();
      expect((await service.runtime.statistics()).completedA).assertEqual(1);
    });

    it('same_revision_with_changed_payload_is_rejected', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const next = nextTransition(first); await service.runtime.commitTransition(next);
      next.checkpoint.stateDto.pauseReason = 'different';
      await rejects(async (): Promise<void> => { await service.runtime.commitTransition(next); });
    });

    it('event_gap_is_rejected_without_partial_writes', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const next = nextTransition(first); next.events[0].eventSequence = 9;
      await rejects(async (): Promise<void> => { await service.runtime.commitTransition(next); });
      expect((await service.logs.query(new LogFilter())).items.length).assertEqual(0);
    });

    it('in_transit_cargo_cannot_disappear_without_result', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const active = activeCargoTransition(first); await service.runtime.commitTransition(active);
      const missing = nextTransition(active.checkpoint);
      missing.checkpoint.stateDto.cargos = []; missing.checkpoint.stateDto.conveyor.activeCargoCount = 0;
      await rejects(async (): Promise<void> => { await service.runtime.commitTransition(missing); });
      expect((await service.runtime.statistics()).activeCount).assertEqual(1);
    });

    it('unhandled_fault_cannot_be_removed_from_site', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const faulted = nextTransition(first);
      const fault = new DeviceFault(); fault.id = 'fault'; fault.deviceId = 'conveyor-main';
      faulted.checkpoint.stateDto.faults = [fault];
      await service.runtime.commitTransition(faulted);
      const missing = nextTransition(faulted.checkpoint); missing.checkpoint.stateDto.faults = [];
      await rejects(async (): Promise<void> => { await service.runtime.commitTransition(missing); });
      const restored = (await service.runtime.restore()).checkpoint as RuntimeCheckpoint;
      expect(restored.stateDto.lineStatus).assertEqual(LineStatus.FAULTED);
    });

    it('changed_replay_event_is_rejected', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const transition = nextTransition(first); await service.runtime.commitTransition(transition);
      transition.events[0].message = 'different';
      await rejects(async (): Promise<void> => { await service.runtime.commitTransition(transition); });
      expect((await service.logs.query(new LogFilter())).items[0].message).assertEqual('设备测试事件');
    });

    it('failed_configuration_checkpoint_transaction_keeps_old_configuration', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const config = await service.configurations.load(); config.revision++; config.devices.speedMmPerSec = 800;
      const transition = nextTransition(first); transition.configuration = config;
      transition.checkpoint.configurationRevision = 2;
      transition.checkpoint.stateDto.conveyor.speedMmPerSec = 800;
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql("CREATE TRIGGER m2_fail_config BEFORE INSERT ON runtime_checkpoint BEGIN SELECT RAISE(ABORT,'m2 config failure'); END");
      });
      await rejects(async (): Promise<void> => { await service.runtime.commitTransition(transition); });
      expect((await service.configurations.load()).revision).assertEqual(1);
      expect((await service.configurations.load()).devices.speedMmPerSec).assertEqual(600);
      expect((await service.runtime.restore()).status).assertEqual('RESTORED');
    });

    it('session_identifier_is_not_reused_after_reopen', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      await service.close(); service = await StorageService.open(context, TEST_DATABASE);
      const next = await service.runtime.beginSession(2000);
      expect(next.sessionId === first.sessionId).assertFalse();
    });

    it('missing_configuration_with_history_is_not_replaced_by_defaults', 0, async (): Promise<void> => {
      await service.runtime.beginSession(1000);
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql('DELETE FROM configuration'); await store.executeSql('DELETE FROM rule_sets');
      });
      await service.close();
      await rejects(async (): Promise<void> => { await StorageService.open(context, TEST_DATABASE); });
      const raw = await relationalStore.getRdbStore(context,
        { name: TEST_DATABASE, securityLevel: relationalStore.SecurityLevel.S1 });
      const payload = await readPayload(raw, 'SELECT payload FROM configuration');
      expect(payload).assertNull(); await raw.close();
    });

    it('config_change_requires_atomic_checkpoint', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const config = await service.configurations.load(); config.revision++; config.devices.speedMmPerSec = 1200;
      await rejects(async (): Promise<void> => { await service.configurations.save(config); });
      const transition = nextTransition(first);
      transition.configuration = config;
      transition.checkpoint.configurationRevision = config.revision;
      transition.checkpoint.stateDto.conveyor.speedMmPerSec = 1200;
      await service.runtime.commitTransition(transition);
      expect((await service.configurations.load()).revision).assertEqual(2);
      expect((await service.runtime.restore()).status).assertEqual('RESTORED');
    });

    it('rule_changes_do_not_reinterpret_old_in_transit_decision', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      const active = activeCargoTransition(first); await service.runtime.commitTransition(active);
      const rules = await service.rules.load(); rules.version++;
      rules.rules[0].targetExit = ExitId.C; await service.rules.saveVersion(rules);
      const restored = (await service.runtime.restore()).checkpoint as RuntimeCheckpoint;
      expect(restored.stateDto.cargos[0].decision.ruleSetVersion).assertEqual(1);
      expect(restored.stateDto.cargos[0].decision.targetExit).assertEqual(ExitId.A);
    });

    it('corrupt_checkpoint_is_retained_and_requires_recovery', 0, async (): Promise<void> => {
      await service.runtime.beginSession(1000);
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql('UPDATE runtime_checkpoint SET payload=?', ['{"broken":true}']);
      });
      const restored = await service.runtime.restore();
      expect(restored.status).assertEqual('RECOVERY_REQUIRED'); expect(restored.checkpoint).assertNull();
      const retained = await service.database.run((store: relationalStore.RdbStore): Promise<string | null> =>
        readPayload(store, 'SELECT payload FROM runtime_checkpoint'));
      expect(retained).assertEqual('{"broken":true}');
    });

    it('missing_historical_rule_blocks_recovery', 0, async (): Promise<void> => {
      const first = await service.runtime.beginSession(1000);
      await service.runtime.commitTransition(activeCargoTransition(first));
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql('DELETE FROM rule_sets WHERE version=1');
      });
      expect((await service.runtime.restore()).status).assertEqual('RECOVERY_REQUIRED');
    });

    it('newer_schema_is_rejected_without_reinitializing_it', 0, async (): Promise<void> => {
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => { store.version = 2; });
      await service.close();
      await rejects(async (): Promise<void> => { await Database.open(context, TEST_DATABASE); });
      const raw = await relationalStore.getRdbStore(context,
        { name: TEST_DATABASE, securityLevel: relationalStore.SecurityLevel.S1 });
      expect(raw.version).assertEqual(2); raw.version = 1; await raw.close();
    });

    it('log_pagination_and_filters_are_consistent', 0, async (): Promise<void> => {
      let checkpoint = await service.runtime.beginSession(1000);
      for (let i = 0; i < 5; i++) {
        const transition = nextTransition(checkpoint);
        transition.events[0].cargoId = i % 2 === 0 ? 'cargo-even' : 'cargo-odd';
        await service.runtime.commitTransition(transition); checkpoint = transition.checkpoint;
      }
      const first = await service.logs.query(new LogFilter(), null, 2);
      const second = await service.logs.query(new LogFilter(), first.next, 2);
      const third = await service.logs.query(new LogFilter(), second.next, 2);
      expect(first.items.length + second.items.length + third.items.length).assertEqual(5);
      expect(first.items[0].eventSequence > first.items[1].eventSequence).assertTrue();
      expect(first.items[1].id === second.items[0].id).assertFalse(); expect(third.next).assertNull();
      const filter = new LogFilter(); filter.cargoId = 'cargo-even';
      expect((await service.logs.query(filter)).items.length).assertEqual(3);
      filter.cargoId = ''; filter.fromMs = 3000; filter.toMs = 4000;
      expect((await service.logs.query(filter)).items.length).assertEqual(2);
    });

    it('preferences_are_flushed_and_survive_cache_removal', 0, async (): Promise<void> => {
      await preferences.deletePreferences(context, TEST_PREFERENCES);
      const store = await PreferencesStore.open(context, TEST_PREFERENCES);
      const value = new UiPreferences(); value.compactLayout = true; value.showCargoLabels = false;
      await store.save(value);
      await preferences.removePreferencesFromCache(context, TEST_PREFERENCES);
      const reopened = await PreferencesStore.open(context, TEST_PREFERENCES);
      expect((await reopened.load()).compactLayout).assertTrue();
      expect((await reopened.load()).showCargoLabels).assertFalse();
      await preferences.deletePreferences(context, TEST_PREFERENCES);
    });
  });
}
