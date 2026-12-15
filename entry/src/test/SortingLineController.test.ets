import { describe, expect, it } from '@ohos/hypium';
import { CargoColor, CargoStage, DeviceHealth, DiverterPhase, ExitId, FaultType, LineStatus, RouteId, RunMode } from '../main/ets/models/Enums';
import { CommandResult, CommandType, LineCommand } from '../main/ets/models/LineCommand';
import { RuntimeTransition } from '../main/ets/storage/RuntimeRepository';
import { ControllerSnapshot, SortingLineController } from '../main/ets/services/SortingLineController';
import { advanceFor, ManualClock, MemoryControllerStorage } from './SimulationFixtures';

async function send(controller: SortingLineController, type: CommandType): Promise<CommandResult> {
  return controller.execute(new LineCommand(type));
}

export default function sortingLineControllerTest() {
  describe('SortingLineController', () => {
    it('default_red_cargo_completes_once', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage(); const clock = new ManualClock();
      const controller = await SortingLineController.create(storage, clock);
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START);
      await advanceFor(controller, clock, 8000);
      expect(storage.resultIds.length).assertEqual(1);
      expect(controller.snapshot().checkpoint.stateDto.cargos.length).assertEqual(0);
      await advanceFor(controller, clock, 2000);
      expect(storage.resultIds.length).assertEqual(1);
      await controller.close();
    });
    it('pause_freezes_and_resume_continues_from_same_position', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START);
      await controller.advance(200); await send(controller, CommandType.PAUSE);
      const before = controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm;
      await controller.advance(200);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm).assertEqual(before);
      await send(controller, CommandType.RESUME); await controller.advance(20);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm).assertEqual(before + 12);
      await controller.close();
    });
    it('speed_change_updates_config_checkpoint_and_motion', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START);
      const speed = new LineCommand(CommandType.SET_SPEED); speed.speedMmPerSec = 1000;
      expect((await controller.execute(speed)).accepted).assertTrue();
      await controller.advance(20);
      const snapshot = controller.snapshot();
      expect(snapshot.checkpoint.stateDto.cargos[0].distanceMm).assertEqual(20);
      expect(snapshot.configuration.revision).assertEqual(2);
      expect(snapshot.checkpoint.configurationRevision).assertEqual(2);
      speed.speedMmPerSec = -1;
      expect((await controller.execute(speed)).accepted).assertFalse(); await controller.close();
    });
    it('configuration_is_atomic_bounded_and_blocked_while_running', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage();
      const clock = new ManualClock();
      const controller = await SortingLineController.create(storage, clock);
      expect((await send(controller, CommandType.ADD_CARGO)).accepted).assertTrue();
      await send(controller, CommandType.START);
      const command = new LineCommand(CommandType.SET_CONFIGURATION);
      command.speedMmPerSec = 900;
      command.minGapMm = 350;
      command.diverterSwitchMs = 500;
      command.generationIntervalMs = 2000;
      command.maxActiveCargo = 8;
      command.mode = RunMode.AUTO;
      command.autoGenerate = true;
      expect((await controller.execute(command)).accepted).assertFalse();
      await advanceFor(controller, clock, 1000);
      expect((await send(controller, CommandType.ADD_CARGO)).accepted).assertTrue();
      await send(controller, CommandType.PAUSE);
      command.maxActiveCargo = 0;
      expect((await controller.execute(command)).accepted).assertFalse();
      command.maxActiveCargo = 1;
      expect((await controller.execute(command)).accepted).assertFalse();
      command.maxActiveCargo = 8;
      expect((await controller.execute(command)).accepted).assertTrue();
      const snapshot = controller.snapshot();
      expect(snapshot.configuration.devices.speedMmPerSec).assertEqual(900);
      expect(snapshot.configuration.devices.minGapMm).assertEqual(350);
      expect(snapshot.configuration.devices.diverterSwitchMs).assertEqual(500);
      expect(snapshot.configuration.simulation.maxActiveCargo).assertEqual(8);
      expect(snapshot.configuration.simulation.autoGenerate).assertTrue();
      expect(snapshot.checkpoint.configurationRevision).assertEqual(snapshot.configuration.revision);
      const transition = JSON.parse(storage.lastAttempt) as RuntimeTransition;
      expect(transition.configuration!.revision).assertEqual(snapshot.configuration.revision);
      await controller.close();
    });
    it('stop_preserves_site_and_start_rechecks_interlocks', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START);
      await controller.advance(200); await send(controller, CommandType.STOP);
      const before = controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm;
      await controller.advance(100);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm).assertEqual(before);
      const disable = new LineCommand(CommandType.SET_SENSOR_ENABLED); disable.deviceId = 'color-main'; disable.enabled = false;
      await controller.execute(disable);
      expect((await send(controller, CommandType.START)).accepted).assertFalse();
      disable.enabled = true; await controller.execute(disable);
      expect((await send(controller, CommandType.START)).accepted).assertTrue(); await controller.close();
    });
    it('same_fault_injection_is_idempotent_and_freezes_site', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START); await controller.advance(200);
      const fault = new LineCommand(CommandType.INJECT_FAULT);
      await controller.execute(fault);
      const before = controller.snapshot(); await controller.execute(fault); await controller.advance(200);
      const after = controller.snapshot();
      expect(after.checkpoint.stateDto.faults.length).assertEqual(1);
      expect(after.checkpoint.lastEventSequence).assertEqual(before.checkpoint.lastEventSequence);
      expect(after.checkpoint.stateDto.cargos[0].distanceMm).assertEqual(before.checkpoint.stateDto.cargos[0].distanceMm);
      expect((await send(controller, CommandType.START)).accepted).assertFalse(); await controller.close();
    });
    it('multiple_faults_require_clear_and_ack_all_before_manual_resume', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      const inject = new LineCommand(CommandType.INJECT_FAULT); await controller.execute(inject);
      inject.faultType = FaultType.COLOR_SENSOR; await controller.execute(inject);
      const faults = controller.snapshot().checkpoint.stateDto.faults;
      const clear = new LineCommand(CommandType.CLEAR_FAULT); const ack = new LineCommand(CommandType.ACKNOWLEDGE_FAULT);
      ack.faultId = faults[0].id; await controller.execute(ack);
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.FAULTED);
      clear.faultId = faults[0].id; await controller.execute(clear);
      expect((await send(controller, CommandType.RESUME)).accepted).assertFalse();
      clear.faultId = faults[1].id; await controller.execute(clear);
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.FAULTED);
      ack.faultId = faults[1].id; await controller.execute(ack);
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      expect((await send(controller, CommandType.RESUME)).accepted).assertTrue(); await controller.close();
    });
    it('diverter_fault_freezes_switch_until_cleared_acknowledged_and_resumed', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage(); const clock = new ManualClock();
      const controller = await SortingLineController.create(storage, clock);
      expect((await send(controller, CommandType.ADD_CARGO)).accepted).assertTrue();
      expect((await send(controller, CommandType.START)).accepted).assertTrue();
      await advanceFor(controller, clock, 4300);
      const switching = controller.snapshot().checkpoint.stateDto;
      expect(switching.cargos[0].stage).assertEqual(CargoStage.DIVERTING);
      expect(switching.diverter.phase).assertEqual(DiverterPhase.SWITCHING);
      expect(switching.diverter.switchRemainingMs > 0).assertTrue();

      const inject = new LineCommand(CommandType.INJECT_FAULT); inject.faultType = FaultType.DIVERTER;
      expect((await controller.execute(inject)).accepted).assertTrue();
      const faulted = controller.snapshot().checkpoint.stateDto;
      const faultId = faulted.faults[0].id;
      expect(faulted.lineStatus).assertEqual(LineStatus.FAULTED);
      expect(faulted.diverter.health).assertEqual(DeviceHealth.FAULTED);
      await advanceFor(controller, clock, 200);
      const frozen = controller.snapshot().checkpoint.stateDto;
      expect(frozen.cargos[0].distanceMm).assertEqual(faulted.cargos[0].distanceMm);
      expect(frozen.diverter.switchRemainingMs).assertEqual(faulted.diverter.switchRemainingMs);
      expect((await send(controller, CommandType.RESUME)).accepted).assertFalse();

      const clear = new LineCommand(CommandType.CLEAR_FAULT); clear.faultId = faultId;
      expect((await controller.execute(clear)).accepted).assertTrue();
      expect(controller.snapshot().checkpoint.stateDto.diverter.switchRemainingMs)
        .assertEqual(controller.snapshot().configuration.devices.diverterSwitchMs);
      expect((await send(controller, CommandType.RESUME)).accepted).assertFalse();
      const ack = new LineCommand(CommandType.ACKNOWLEDGE_FAULT); ack.faultId = faultId;
      expect((await controller.execute(ack)).accepted).assertTrue();
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      await advanceFor(controller, clock, 200);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].routeId).assertEqual(RouteId.MAIN);
      expect((await send(controller, CommandType.RESUME)).accepted).assertTrue();
      await advanceFor(controller, clock, 280);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].routeId).assertEqual(RouteId.MAIN);
      await advanceFor(controller, clock, 20);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].routeId).assertEqual(RouteId.B);
      await advanceFor(controller, clock, 2400);
      expect(storage.resultIds.length).assertEqual(1);
      const last: RuntimeTransition = JSON.parse(storage.lastAttempt);
      expect(last.results.length).assertEqual(1);
      expect(last.results[0].actualExit).assertEqual(ExitId.B);
      await controller.close();
    });
    it('sensor_fault_restarts_incomplete_reading_after_recovery', 0, async (): Promise<void> => {
      const clock = new ManualClock(); const controller = await SortingLineController.create(new MemoryControllerStorage(), clock);
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START);
      await advanceFor(controller, clock, 2000);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].stage).assertEqual(CargoStage.READING);
      const inject = new LineCommand(CommandType.INJECT_FAULT); inject.faultType = FaultType.COLOR_SENSOR;
      await controller.execute(inject);
      const id = controller.snapshot().checkpoint.stateDto.faults[0].id;
      const clear = new LineCommand(CommandType.CLEAR_FAULT); clear.faultId = id; await controller.execute(clear);
      const ack = new LineCommand(CommandType.ACKNOWLEDGE_FAULT); ack.faultId = id; await controller.execute(ack);
      await send(controller, CommandType.RESUME); await controller.advance(20);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].stage).assertEqual(CargoStage.READING);
      await controller.advance(180);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].stage).assertEqual(CargoStage.IDENTIFIED);
      await controller.close();
    });
    it('priority_hot_update_only_applies_before_identification', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage(); const clock = new ManualClock();
      const controller = await SortingLineController.create(storage, clock);
      const add = new LineCommand(CommandType.ADD_CARGO); add.weightGrams = 6000;
      await controller.execute(add); await send(controller, CommandType.START);
      await advanceFor(controller, clock, 2400);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].decision.targetExit).assertEqual(ExitId.A);
      const rules = controller.snapshot().rules; rules.version = 2; rules.rules[0].targetExit = ExitId.C;
      await controller.saveRules(rules); await controller.execute(add); await advanceFor(controller, clock, 2400);
      const cargos = controller.snapshot().checkpoint.stateDto.cargos;
      expect(cargos[0].decision.ruleSetVersion).assertEqual(1);
      expect(cargos[1].decision.ruleSetVersion).assertEqual(2);
      expect(cargos[1].decision.targetExit).assertEqual(ExitId.C); await controller.close();
    });
    it('background_saves_and_foreground_does_not_auto_resume', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage(); const controller = await SortingLineController.create(storage, new ManualClock());
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START); await controller.advance(200);
      await controller.setBackground(true);
      const distance = controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm;
      await controller.advance(200); expect((await send(controller, CommandType.START)).accepted).assertFalse();
      await controller.setBackground(false);
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      expect(storage.lastSaved.stateDto.cargos[0].distanceMm).assertEqual(distance); await controller.close();
    });
    it('long_stall_pauses_instead_of_teleporting_cargo', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      await send(controller, CommandType.ADD_CARGO); await send(controller, CommandType.START);
      await controller.advance(1000);
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm).assertEqual(0); await controller.close();
    });
    it('fixed_step_accumulates_small_delta_and_periodically_saves', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage(); const controller = await SortingLineController.create(storage, new ManualClock());
      await send(controller, CommandType.START); const before = storage.commits;
      await controller.advance(10); expect(controller.snapshot().checkpoint.stateDto.elapsedRunMs).assertEqual(0);
      await controller.advance(10); expect(controller.snapshot().checkpoint.stateDto.elapsedRunMs).assertEqual(20);
      for (let i = 0; i < 10; i++) { await controller.advance(200); }
      expect(storage.commits).assertEqual(before + 1); await controller.close();
    });
    it('write_failure_freezes_and_retry_reuses_original_request_then_pauses', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage(); const controller = await SortingLineController.create(storage, new ManualClock());
      await send(controller, CommandType.ADD_CARGO); storage.failuresRemaining = 1;
      expect((await send(controller, CommandType.START)).accepted).assertFalse();
      const failedAttempt = storage.lastAttempt;
      expect(controller.snapshot().storageBlocked).assertTrue(); await controller.advance(200);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].distanceMm).assertEqual(0);
      expect((await send(controller, CommandType.ADD_CARGO)).accepted).assertFalse();
      expect((await send(controller, CommandType.RETRY_SAVE)).accepted).assertTrue();
      expect(controller.snapshot().storageBlocked).assertFalse();
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      expect(JSON.parse(failedAttempt).checkpoint.stateRevision).assertEqual(3);
      await controller.close();
    });
    it('cancellation_requires_confirmation_and_never_counts_as_success', 0, async (): Promise<void> => {
      const storage = new MemoryControllerStorage(); const controller = await SortingLineController.create(storage, new ManualClock());
      await send(controller, CommandType.ADD_CARGO);
      expect((await send(controller, CommandType.CLEAR_CARGOS)).accepted).assertFalse();
      const clear = new LineCommand(CommandType.CLEAR_CARGOS); clear.confirmed = true;
      expect((await controller.execute(clear)).accepted).assertTrue();
      const last: RuntimeTransition = JSON.parse(storage.lastAttempt);
      expect(last.results[0].stage).assertEqual(CargoStage.CANCELLED);
      expect(last.results[0].actualExit).assertEqual(ExitId.NONE); await controller.close();
    });
    it('mode_switch_is_blocked_during_run_and_auto_mode_generates', 0, async (): Promise<void> => {
      const clock = new ManualClock(); const controller = await SortingLineController.create(new MemoryControllerStorage(), clock);
      await send(controller, CommandType.START);
      const mode = new LineCommand(CommandType.SET_MODE); mode.mode = RunMode.AUTO; mode.autoGenerate = true;
      expect((await controller.execute(mode)).accepted).assertFalse();
      await send(controller, CommandType.PAUSE); expect((await controller.execute(mode)).accepted).assertTrue();
      await send(controller, CommandType.RESUME); await advanceFor(controller, clock, 1600);
      expect(controller.snapshot().checkpoint.stateDto.cargos.length).assertEqual(1); await controller.close();
    });
    it('snapshot_mutation_and_disposed_observer_do_not_change_controller', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      let notifications = 0;
      const subscription = controller.subscribe((snapshot: ControllerSnapshot): void => {
        notifications++; snapshot.configuration.devices.speedMmPerSec = 100;
      });
      subscription.dispose(); subscription.dispose();
      await send(controller, CommandType.START);
      expect(notifications).assertEqual(1);
      expect(controller.snapshot().configuration.devices.speedMmPerSec).assertEqual(600); await controller.close();
    });
    it('queued_commands_run_serially_and_close_rejects_new_operations', 0, async (): Promise<void> => {
      const controller = await SortingLineController.create(new MemoryControllerStorage(), new ManualClock());
      const start = send(controller, CommandType.START); const pause = send(controller, CommandType.PAUSE);
      expect((await start).accepted).assertTrue(); expect((await pause).accepted).assertTrue();
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      await controller.close(); let failed = false;
      try { await send(controller, CommandType.START); } catch (_) { failed = true; }
      expect(failed).assertTrue();
    });
  });
}
