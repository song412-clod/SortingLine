import { preferences, relationalStore } from '@kit.ArkData';
import { process } from '@kit.ArkTS';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { DeviceFault } from '../../../main/ets/models/DeviceFault';
import { DataQuality, ExitId, LineStatus, MotionState } from '../../../main/ets/models/Enums';
import { RuntimeCheckpoint } from '../../../main/ets/models/SimulationState';
import { StorageService } from '../../../main/ets/services/StorageService';
import { LogFilter } from '../../../main/ets/storage/LogRepository';
import { PreferencesStore, UiPreferences } from '../../../main/ets/storage/PreferencesStore';
import { activeCargoTransition, completedTransition, nextTransition } from './StorageFixtures';

const RESTART_DB = 'sorting_line_m2_restart_test.db';
const RESTART_UI = 'sorting_line_m2_restart_ui';

// Run these classes in separate aa test invocations, with aa force-stop between them.
export default function restartRecoveryTest() {
  describe('M2RestartSeed', () => {
    it('persist_fixture_for_process_restart', 0, async (): Promise<void> => {
      abilityDelegatorRegistry.getAbilityDelegator().printSync(`M2_PROCESS_ID seed=${process.pid}\n`);
      const context = (await abilityDelegatorRegistry.getAbilityDelegator().getCurrentTopAbility()).context;
      await relationalStore.deleteRdbStore(context, RESTART_DB);
      const storage = await StorageService.open(context, RESTART_DB);
      try {
        const config = await storage.configurations.load();
        config.revision = 2; config.devices.speedMmPerSec = 900;
        config.simulation.generationIntervalMs = 2500;
        await storage.configurations.save(config);
        const first = await storage.runtime.beginSession(1000);
        const active = activeCargoTransition(first); await storage.runtime.commitTransition(active);
        const done = completedTransition(active.checkpoint); await storage.runtime.commitTransition(done);
        const next = activeCargoTransition(done.checkpoint);
        const fault = new DeviceFault(); fault.id = 'restart-fault'; fault.deviceId = 'conveyor-main';
        fault.raisedAtMs = next.checkpoint.savedAtMs;
        next.checkpoint.stateDto.faults.push(fault);
        next.checkpoint.stateDto.sensors[0].lastReading.quality = DataQuality.GOOD;
        await storage.runtime.commitTransition(next);
        const rules = await storage.rules.load(); rules.version = 2; rules.rules[0].targetExit = ExitId.C;
        await storage.rules.saveVersion(rules);
        const ui = await PreferencesStore.open(context, RESTART_UI);
        const settings = new UiPreferences(); settings.showCargoLabels = false; await ui.save(settings);
        expect((await storage.runtime.statistics()).completedA).assertEqual(1);
      } finally { await storage.close(); }
    });
  });

  describe('M2RestartVerify', () => {
    it('recover_saved_site_after_process_restart_without_double_counting', 0, async (): Promise<void> => {
      abilityDelegatorRegistry.getAbilityDelegator().printSync(`M2_PROCESS_ID verify=${process.pid}\n`);
      const context = (await abilityDelegatorRegistry.getAbilityDelegator().getCurrentTopAbility()).context;
      const storage = await StorageService.open(context, RESTART_DB);
      try {
        expect(storage.recovery.status).assertEqual('RESTORED');
        const cp = storage.recovery.checkpoint as RuntimeCheckpoint;
        expect(cp.stateDto.lineStatus).assertEqual(LineStatus.FAULTED);
        expect(cp.stateDto.conveyor.motion).assertEqual(MotionState.STOPPED);
        expect(cp.stateDto.conveyor.speedMmPerSec).assertEqual(900);
        expect(cp.stateDto.cargos.length).assertEqual(1);
        expect(cp.stateDto.cargos[0].sequence).assertEqual(2);
        expect(cp.stateDto.cargos[0].distanceMm).assertEqual(1234.5);
        expect(cp.stateDto.cargos[0].decision.ruleSetVersion).assertEqual(1);
        expect(cp.stateDto.cargos[0].decision.targetExit).assertEqual(ExitId.A);
        expect(cp.stateDto.sensors[0].lastReading.quality).assertEqual(DataQuality.UNKNOWN);
        expect(cp.stateDto.faults[0].isBlocking()).assertTrue();
        expect((await storage.rules.load()).version).assertEqual(2);
        expect((await storage.configurations.load()).simulation.generationIntervalMs).assertEqual(2500);
        expect((await storage.logs.query(new LogFilter())).items.length).assertEqual(3);
        const stats = await storage.runtime.statistics();
        expect(stats.completedA).assertEqual(1); expect(stats.activeCount).assertEqual(1);
        const transition = nextTransition(cp);
        await storage.runtime.commitTransition(transition);
        expect(await storage.runtime.commitTransition(transition)).assertFalse();
        expect((await storage.runtime.statistics()).completedA).assertEqual(1);
        const ui = await PreferencesStore.open(context, RESTART_UI);
        expect((await ui.load()).showCargoLabels).assertFalse();
      } finally {
        await storage.close();
        await relationalStore.deleteRdbStore(context, RESTART_DB);
        await preferences.deletePreferences(context, RESTART_UI);
      }
    });
  });
}
