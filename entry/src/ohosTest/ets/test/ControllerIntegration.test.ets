import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { afterEach, beforeEach, describe, expect, it } from '@ohos/hypium';
import { Cargo } from '../../../main/ets/models/Cargo';
import { CargoColor, CargoStage, ExitId, FaultType, LineStatus, LogType, MotionState } from '../../../main/ets/models/Enums';
import { CommandType, LineCommand } from '../../../main/ets/models/LineCommand';
import { RepositoryControllerStorage } from '../../../main/ets/services/ControllerStorage';
import { SortingLineController } from '../../../main/ets/services/SortingLineController';
import { StorageService } from '../../../main/ets/services/StorageService';
import { readPayload } from '../../../main/ets/storage/Database';
import { JsonReader } from '../../../main/ets/storage/JsonReader';
import { LogFilter } from '../../../main/ets/storage/LogRepository';
import { StorageCodec } from '../../../main/ets/storage/StorageCodec';
import { advanceFor, ManualClock } from '../../../test/SimulationFixtures';

let databaseSequence: number = 0;

async function accepted(controller: SortingLineController, command: LineCommand): Promise<void> {
  const result = await controller.execute(command);
  if (!result.accepted) { throw new Error(`命令 ${command.type} 失败：${result.message}`); }
}

async function storedCargo(service: StorageService, id: string): Promise<Cargo> {
  const payload = await service.database.run((store: relationalStore.RdbStore): Promise<string | null> =>
    readPayload(store, 'SELECT payload FROM cargo_results WHERE cargo_id=?', [id]));
  if (payload === null) { throw new Error(`未找到分拣结果 ${id}`); }
  return StorageCodec.cargo(JsonReader.parse(payload));
}

export default function controllerIntegrationTest() {
  describe('M3ControllerDatabaseIntegration', () => {
    let context: common.Context;
    let databaseName: string;
    let service: StorageService;
    let controller: SortingLineController;
    let clock: ManualClock;
    let controllerOpen: boolean;

    beforeEach(async (): Promise<void> => {
      context = (await abilityDelegatorRegistry.getAbilityDelegator().getCurrentTopAbility()).context;
      databaseSequence++;
      // Each test uses a new isolated DB; it never clears the application's database.
      databaseName = `sorting_line_m3_test_${Date.now()}_${databaseSequence}.db`;
      service = await StorageService.open(context, databaseName);
      clock = new ManualClock();
      controller = await SortingLineController.create(new RepositoryControllerStorage(service), clock);
      controllerOpen = true;
    });

    afterEach(async (): Promise<void> => {
      if (controllerOpen) {
        try { await controller.close(); } catch (_) { await service.close(); }
      }
    });

    it('real_database_persists_each_route_measurement_and_decision_once', 0, async (): Promise<void> => {
      const colors: CargoColor[] = [CargoColor.RED, CargoColor.RED, CargoColor.BLUE, CargoColor.YELLOW];
      const weights: number[] = [6000, 1000, 3000, 2000];
      const exits: ExitId[] = [ExitId.A, ExitId.B, ExitId.C, ExitId.PENDING];
      const rules: string[] = ['heavy-red', 'red', 'blue', ''];
      await accepted(controller, new LineCommand(CommandType.START));
      for (let i = 0; i < colors.length; i++) {
        const add = new LineCommand(CommandType.ADD_CARGO);
        add.color = colors[i]; add.weightGrams = weights[i];
        await accepted(controller, add);
        const id = controller.snapshot().checkpoint.stateDto.cargos[0].id;
        await advanceFor(controller, clock, 8000);
        if (controller.snapshot().storageBlocked) { throw new Error(controller.snapshot().lastError); }
        expect(controller.snapshot().checkpoint.stateDto.cargos.length).assertEqual(0);
        const cargo = await storedCargo(service, id);
        expect(cargo.stage).assertEqual(CargoStage.COMPLETED);
        expect(cargo.measurement.color).assertEqual(colors[i]);
        expect(cargo.measurement.weightGrams).assertEqual(weights[i]);
        expect(cargo.decision.ruleId).assertEqual(rules[i]);
        expect(cargo.decision.ruleSetVersion).assertEqual(1);
        expect(cargo.decision.targetExit).assertEqual(exits[i]);
        expect(cargo.actualExit).assertEqual(exits[i]);
        const filter = new LogFilter(); filter.cargoId = id; filter.type = LogType.COMPLETED;
        expect((await service.logs.query(filter)).items.length).assertEqual(1);
      }
      const stats = await service.runtime.statistics();
      expect(stats.completedA).assertEqual(1); expect(stats.completedB).assertEqual(1);
      expect(stats.completedC).assertEqual(1); expect(stats.pendingCount).assertEqual(1);
      expect(stats.activeCount).assertEqual(0);
      await advanceFor(controller, clock, 2000);
      const after = await service.runtime.statistics();
      expect(after.completedA + after.completedB + after.completedC + after.pendingCount).assertEqual(4);
      const overview = await controller.loadOverview();
      expect(overview.recentResults.length).assertEqual(4);
      expect(overview.recentResults[0].actualExit).assertEqual(ExitId.PENDING);
      expect(overview.statistics.completedA + overview.statistics.completedB +
        overview.statistics.completedC + overview.statistics.pendingCount).assertEqual(4);
    });

    it('active_fault_and_identified_cargo_restore_then_resume_and_complete', 0, async (): Promise<void> => {
      const add = new LineCommand(CommandType.ADD_CARGO); add.weightGrams = 6000;
      await accepted(controller, add);
      await accepted(controller, new LineCommand(CommandType.START));
      await advanceFor(controller, clock, 2400);
      const before = controller.snapshot().checkpoint.stateDto.cargos[0];
      expect(before.stage).assertEqual(CargoStage.IDENTIFIED);
      expect(before.decision.targetExit).assertEqual(ExitId.A);
      const inject = new LineCommand(CommandType.INJECT_FAULT); inject.faultType = FaultType.COLOR_SENSOR;
      await accepted(controller, inject);
      const faultId = controller.snapshot().checkpoint.stateDto.faults[0].id;
      await controller.close(); controllerOpen = false;

      service = await StorageService.open(context, databaseName);
      controller = await SortingLineController.create(new RepositoryControllerStorage(service), clock);
      controllerOpen = true;
      const restored = controller.snapshot().checkpoint.stateDto;
      expect(restored.lineStatus).assertEqual(LineStatus.FAULTED);
      expect(restored.conveyor.motion).assertEqual(MotionState.STOPPED);
      expect(restored.cargos[0].id).assertEqual(before.id);
      expect(restored.cargos[0].distanceMm).assertEqual(before.distanceMm);
      expect(restored.cargos[0].decision.targetExit).assertEqual(ExitId.A);
      expect(restored.faults[0].id).assertEqual(faultId);
      expect((await controller.execute(new LineCommand(CommandType.RESUME))).accepted).assertFalse();
      const clear = new LineCommand(CommandType.CLEAR_FAULT); clear.faultId = faultId;
      const acknowledge = new LineCommand(CommandType.ACKNOWLEDGE_FAULT); acknowledge.faultId = faultId;
      await accepted(controller, clear); await accepted(controller, acknowledge);
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      await accepted(controller, new LineCommand(CommandType.RESUME));
      await advanceFor(controller, clock, 6000);
      if (controller.snapshot().storageBlocked) { throw new Error(controller.snapshot().lastError); }
      expect((await storedCargo(service, before.id)).actualExit).assertEqual(ExitId.A);
      expect((await service.runtime.statistics()).completedA).assertEqual(1);
      const filter = new LogFilter(); filter.type = LogType.FAULT_RAISED;
      expect((await service.logs.query(filter)).items.length).assertEqual(1);
      filter.type = LogType.FAULT_CLEARED; expect((await service.logs.query(filter)).items.length).assertEqual(1);
      filter.type = LogType.FAULT_ACKNOWLEDGED; expect((await service.logs.query(filter)).items.length).assertEqual(1);
    });

    it('database_failure_rolls_back_and_controller_retry_keeps_site_paused', 0, async (): Promise<void> => {
      await accepted(controller, new LineCommand(CommandType.ADD_CARGO));
      const before = controller.snapshot().checkpoint;
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql("CREATE TRIGGER m3_fail_checkpoint BEFORE INSERT ON runtime_checkpoint BEGIN SELECT RAISE(ABORT,'m3 test failure'); END");
      });
      const failed = await controller.execute(new LineCommand(CommandType.START));
      expect(failed.accepted).assertFalse();
      expect(controller.snapshot().storageBlocked).assertTrue();
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      const restored = await service.runtime.restore();
      expect(restored.status).assertEqual('RESTORED');
      expect(restored.checkpoint?.stateRevision).assertEqual(before.stateRevision);
      await service.database.run(async (store: relationalStore.RdbStore): Promise<void> => {
        await store.executeSql('DROP TRIGGER m3_fail_checkpoint');
      });
      await accepted(controller, new LineCommand(CommandType.RETRY_SAVE));
      expect(controller.snapshot().storageBlocked).assertFalse();
      expect(controller.snapshot().checkpoint.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      await accepted(controller, new LineCommand(CommandType.RESUME));
      await advanceFor(controller, clock, 8000);
      if (controller.snapshot().storageBlocked) { throw new Error(controller.snapshot().lastError); }
      expect((await service.runtime.statistics()).completedB).assertEqual(1);
    });

    it('restart_discards_interrupted_sensor_reading_timer', 0, async (): Promise<void> => {
      await accepted(controller, new LineCommand(CommandType.ADD_CARGO));
      await accepted(controller, new LineCommand(CommandType.START));
      await advanceFor(controller, clock, 2100);
      const before = controller.snapshot().checkpoint.stateDto.cargos[0];
      expect(before.stage).assertEqual(CargoStage.READING);
      expect(before.processingRemainingMs > 0).assertTrue();
      await controller.setBackground(true);
      await controller.close(); controllerOpen = false;
      service = await StorageService.open(context, databaseName);
      controller = await SortingLineController.create(new RepositoryControllerStorage(service), clock);
      controllerOpen = true;
      const restored = controller.snapshot().checkpoint.stateDto;
      expect(restored.lineStatus).assertEqual(LineStatus.PAUSED);
      expect(restored.cargos[0].stage).assertEqual(CargoStage.READING);
      expect(restored.cargos[0].processingRemainingMs).assertEqual(0);
      await accepted(controller, new LineCommand(CommandType.RESUME));
      await advanceFor(controller, clock, 100);
      expect(controller.snapshot().checkpoint.stateDto.cargos[0].stage).assertEqual(CargoStage.READING);
      await advanceFor(controller, clock, 8000);
      if (controller.snapshot().storageBlocked) { throw new Error(controller.snapshot().lastError); }
      expect((await service.runtime.statistics()).completedB).assertEqual(1);
    });
  });
}
