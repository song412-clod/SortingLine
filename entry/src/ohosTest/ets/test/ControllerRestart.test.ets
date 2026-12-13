import { preferences } from '@kit.ArkData';
import { process } from '@kit.ArkTS';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { CargoStage, ExitId, FaultType, LineStatus, MotionState } from '../../../main/ets/models/Enums';
import { CommandType, LineCommand } from '../../../main/ets/models/LineCommand';
import { RepositoryControllerStorage } from '../../../main/ets/services/ControllerStorage';
import { SortingLineController } from '../../../main/ets/services/SortingLineController';
import { StorageService } from '../../../main/ets/services/StorageService';
import { advanceFor, ManualClock } from '../../../test/SimulationFixtures';

const RESTART_PREFERENCES = 'sorting_line_m3_restart_test';

// These two classes may also be run separately, with an app force-stop between invocations.
export default function controllerRestartTest() {
  describe('M3RestartSeed', () => {
    it('persist_controller_site_for_process_restart', 0, async (): Promise<void> => {
      const delegator = abilityDelegatorRegistry.getAbilityDelegator();
      delegator.printSync(`M3_PROCESS_ID seed=${process.pid}\n`);
      const context = (await delegator.getCurrentTopAbility()).context;
      const databaseName = `sorting_line_m3_restart_${Date.now()}.db`;
      const service = await StorageService.open(context, databaseName);
      const clock = new ManualClock();
      const controller = await SortingLineController.create(new RepositoryControllerStorage(service), clock);
      try {
        if (!(await controller.execute(new LineCommand(CommandType.START))).accepted) { throw new Error('启动失败'); }
        if (!(await controller.execute(new LineCommand(CommandType.ADD_CARGO))).accepted) { throw new Error('上料失败'); }
        await advanceFor(controller, clock, 8000);
        if (controller.snapshot().storageBlocked) { throw new Error(controller.snapshot().lastError); }
        expect((await service.runtime.statistics()).completedB).assertEqual(1);
        const heavy = new LineCommand(CommandType.ADD_CARGO); heavy.weightGrams = 6000;
        if (!(await controller.execute(heavy)).accepted) { throw new Error('重货上料失败'); }
        await advanceFor(controller, clock, 2400);
        const cargo = controller.snapshot().checkpoint.stateDto.cargos[0];
        expect(cargo.stage).assertEqual(CargoStage.IDENTIFIED);
        expect(cargo.decision.targetExit).assertEqual(ExitId.A);
        const inject = new LineCommand(CommandType.INJECT_FAULT); inject.faultType = FaultType.DIVERTER;
        if (!(await controller.execute(inject)).accepted) { throw new Error('故障注入失败'); }
        const fault = controller.snapshot().checkpoint.stateDto.faults[0];
        const state = await preferences.getPreferences(context, { name: RESTART_PREFERENCES });
        await state.put('database', databaseName); await state.put('cargo', cargo.id);
        await state.put('distance', cargo.distanceMm); await state.put('fault', fault.id);
        await state.flush();
      } finally { await controller.close(); }
    });
  });

  describe('M3RestartVerify', () => {
    it('restore_controller_site_in_new_process_and_finish_once', 0, async (): Promise<void> => {
      const delegator = abilityDelegatorRegistry.getAbilityDelegator();
      delegator.printSync(`M3_PROCESS_ID verify=${process.pid}\n`);
      const context = (await delegator.getCurrentTopAbility()).context;
      const state = await preferences.getPreferences(context, { name: RESTART_PREFERENCES });
      const databaseName = await state.get('database', '');
      const cargoId = await state.get('cargo', '');
      const distance = await state.get('distance', 0);
      const faultId = await state.get('fault', '');
      if (typeof databaseName !== 'string' || databaseName.length === 0 || typeof cargoId !== 'string' ||
        typeof distance !== 'number' || typeof faultId !== 'string') { throw new Error('缺少 M3 重启测试现场'); }
      const service = await StorageService.open(context, databaseName);
      const clock = new ManualClock();
      const controller = await SortingLineController.create(new RepositoryControllerStorage(service), clock);
      try {
        const restored = controller.snapshot().checkpoint.stateDto;
        expect(restored.lineStatus).assertEqual(LineStatus.FAULTED);
        expect(restored.conveyor.motion).assertEqual(MotionState.STOPPED);
        expect(restored.cargos.length).assertEqual(1);
        expect(restored.cargos[0].id).assertEqual(cargoId);
        expect(restored.cargos[0].distanceMm).assertEqual(distance);
        expect(restored.cargos[0].decision.targetExit).assertEqual(ExitId.A);
        expect(restored.faults[0].id).assertEqual(faultId);
        expect((await service.runtime.statistics()).completedB).assertEqual(1);
        const clear = new LineCommand(CommandType.CLEAR_FAULT); clear.faultId = faultId;
        const acknowledge = new LineCommand(CommandType.ACKNOWLEDGE_FAULT); acknowledge.faultId = faultId;
        if (!(await controller.execute(clear)).accepted || !(await controller.execute(acknowledge)).accepted ||
          !(await controller.execute(new LineCommand(CommandType.RESUME))).accepted) { throw new Error('故障恢复失败'); }
        await advanceFor(controller, clock, 6000);
        if (controller.snapshot().storageBlocked) { throw new Error(controller.snapshot().lastError); }
        const stats = await service.runtime.statistics();
        expect(stats.completedA).assertEqual(1); expect(stats.completedB).assertEqual(1);
        expect(stats.activeCount).assertEqual(0);
      } finally { await controller.close(); }
    });
  });
}
