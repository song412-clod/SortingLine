import { describe, expect, it } from '@ohos/hypium';
import { LineGeometry } from '../main/ets/common/LineGeometry';
import { Cargo, CargoMeasurement } from '../main/ets/models/Cargo';
import { createDefaultConfiguration } from '../main/ets/models/Configuration';
import { CargoColor, CargoStage, DecisionStatus, DeviceHealth, DiverterPhase, ExitId, LineStatus,
  LogType, MotionState, RouteId, RunMode } from '../main/ets/models/Enums';
import { RunLog } from '../main/ets/models/RunLog';
import { SimulationState } from '../main/ets/models/SimulationState';
import { createDefaultRuleSet } from '../main/ets/services/DefaultRules';
import { DeviceService } from '../main/ets/services/DeviceService';
import { MockCargoSource } from '../main/ets/services/MockCargoSource';
import { RuleEngine } from '../main/ets/services/RuleEngine';
import { SensorSimulator } from '../main/ets/services/SensorSimulator';
import { SimulationEngine } from '../main/ets/services/SimulationEngine';
import { StorageCodec } from '../main/ets/storage/StorageCodec';
import { initialCheckpoint } from './SimulationFixtures';

function running(): SimulationState {
  const state = initialCheckpoint().stateDto;
  state.lineStatus = LineStatus.RUNNING; state.conveyor.motion = MotionState.RUNNING;
  return state;
}

function branchCargo(sequence: number, distance: number): Cargo {
  const cargo = new Cargo(); cargo.id = `session-1-${sequence}`; cargo.sequence = sequence;
  cargo.sourceColor = CargoColor.RED; cargo.sourceWeightGrams = 6000;
  cargo.measurement = CargoMeasurement.valid(CargoColor.RED, 6000, 10000);
  cargo.decision = RuleEngine.evaluate(cargo.measurement, createDefaultRuleSet(), 10000);
  cargo.routeId = RouteId.A; cargo.stage = CargoStage.EXITING; cargo.distanceMm = distance;
  return cargo;
}

export default function simulationEngineTest() {
  describe('SimulationEngine', () => {
    it('max_capacity_32_cargo_stress_completes_without_loss_or_duplicates', 0, () => {
      const state = running();
      const config = createDefaultConfiguration();
      const exits: ExitId[] = [ExitId.A, ExitId.B, ExitId.C, ExitId.PENDING];
      const routes: RouteId[] = [RouteId.A, RouteId.B, RouteId.C, RouteId.PENDING];
      for (let i = 0; i < 32; i++) {
        const cargo = branchCargo(i + 1, (i % 8) * 160);
        cargo.routeId = routes[i % routes.length];
        cargo.decision.targetExit = exits[i % exits.length];
        state.cargos.push(cargo);
      }
      state.conveyor.activeCargoCount = state.cargos.length;

      const startedAt = Date.now();
      let completed = 0;
      const completedIds: string[] = [];
      for (let step = 0; step < 400 && state.cargos.length > 0; step++) {
        const result = SimulationEngine.step(state, config, createDefaultRuleSet(), 10020 + step * LineGeometry.STEP_MS);
        completed += result.results.length;
        for (let i = 0; i < result.results.length; i++) { completedIds.push(result.results[i].id); }
      }
      const elapsedMs = Date.now() - startedAt;

      expect(completed).assertEqual(32);
      expect(state.cargos.length).assertEqual(0);
      expect(completedIds.length).assertEqual(32);
      expect(new Set(completedIds).size).assertEqual(32);
      expect(elapsedMs < 5000).assertTrue();
    });

    it('fixed_step_moves_speed_times_delta', 0, () => {
      const state = running(); const events: RunLog[] = [];
      MockCargoSource.add(state, createDefaultConfiguration().simulation, CargoColor.RED, 6000, 10000, events);
      SimulationEngine.step(state, createDefaultConfiguration(), createDefaultRuleSet(), 10020);
      expect(state.cargos[0].distanceMm).assertEqual(12);
      expect(state.elapsedRunMs).assertEqual(20);
    });
    it('crossed_sensor_is_clamped_and_processing_takes_time', 0, () => {
      const state = running(); const config = createDefaultConfiguration();
      MockCargoSource.add(state, config.simulation, CargoColor.RED, 6000, 10000, []);
      state.cargos[0].distanceMm = 1199;
      SimulationEngine.step(state, config, createDefaultRuleSet(), 10020);
      expect(state.cargos[0].distanceMm).assertEqual(LineGeometry.SENSOR_MM);
      expect(state.cargos[0].stage).assertEqual(CargoStage.READING);
      for (let i = 0; i < 9; i++) { SimulationEngine.step(state, config, createDefaultRuleSet(), 10040 + i * 20); }
      expect(state.cargos[0].stage).assertEqual(CargoStage.READING);
      const last = SimulationEngine.step(state, config, createDefaultRuleSet(), 10220);
      expect(state.cargos[0].stage).assertEqual(CargoStage.IDENTIFIED);
      expect(last.events.filter((log): boolean => log.type === LogType.DECISION).length).assertEqual(1);
    });
    it('paused_step_freezes_position_processing_and_generation', 0, () => {
      const state = running(); const config = createDefaultConfiguration();
      MockCargoSource.add(state, config.simulation, CargoColor.BLUE, 1000, 10000, []);
      state.cargos[0].processingRemainingMs = 100;
      state.lineStatus = LineStatus.PAUSED;
      const before = JSON.stringify(state);
      SimulationEngine.step(state, config, createDefaultRuleSet(), 20000);
      expect(JSON.stringify(state)).assertEqual(before);
    });
    it('trailing_cargo_waits_at_minimum_gap', 0, () => {
      const state = running(); const config = createDefaultConfiguration();
      MockCargoSource.add(state, config.simulation, CargoColor.RED, 6000, 10000, []);
      state.cargos[0].distanceMm = 1200; state.cargos[0].stage = CargoStage.READING;
      state.cargos[0].processingRemainingMs = 200;
      MockCargoSource.add(state, config.simulation, CargoColor.BLUE, 1000, 10001, []);
      state.cargos[1].distanceMm = 879;
      SimulationEngine.step(state, config, createDefaultRuleSet(), 10020);
      expect(state.cargos[1].distanceMm).assertEqual(880);
    });
    it('three_branch_cargos_keep_gap_to_nearest_leader', 0, () => {
      const state = running(); state.cargos = [branchCargo(1, 1200), branchCargo(2, 700), branchCargo(3, 379)];
      state.conveyor.activeCargoCount = 3;
      SimulationEngine.step(state, createDefaultConfiguration(), createDefaultRuleSet(), 10020);
      expect(state.cargos[1].distanceMm - state.cargos[2].distanceMm >= 320).assertTrue();
    });
    it('diverter_waits_for_actuation_and_then_routes_without_counting', 0, () => {
      const state = running(); const config = createDefaultConfiguration();
      const cargo = branchCargo(1, 2400); cargo.routeId = RouteId.MAIN; cargo.stage = CargoStage.IDENTIFIED;
      state.cargos = [cargo]; state.conveyor.activeCargoCount = 1;
      SimulationEngine.step(state, config, createDefaultRuleSet(), 10020);
      expect(cargo.stage).assertEqual(CargoStage.DIVERTING);
      for (let i = 0; i < 14; i++) { SimulationEngine.step(state, config, createDefaultRuleSet(), 10040 + i * 20); }
      expect(cargo.routeId).assertEqual(RouteId.MAIN);
      const result = SimulationEngine.step(state, config, createDefaultRuleSet(), 10320);
      expect(cargo.routeId).assertEqual(RouteId.A); expect(cargo.actualExit).assertEqual(ExitId.NONE);
      expect(result.results.length).assertEqual(0); expect(state.diverter.phase).assertEqual(DiverterPhase.IDLE);
    });
    it('diverter_holds_cargo_until_target_branch_has_safe_gap', 0, () => {
      const state = running(); const config = createDefaultConfiguration();
      const blocking = branchCargo(1, 0);
      const cargo = branchCargo(2, LineGeometry.DIVERTER_MM);
      cargo.routeId = RouteId.MAIN; cargo.stage = CargoStage.DIVERTING;
      state.cargos = [blocking, cargo]; state.conveyor.activeCargoCount = 2;
      state.diverter.occupiedCargoId = cargo.id; state.diverter.targetExit = ExitId.A;
      state.diverter.phase = DiverterPhase.SWITCHING; state.diverter.switchRemainingMs = 20;

      SimulationEngine.step(state, config, createDefaultRuleSet(), 10020);
      expect(state.diverter.phase).assertEqual(DiverterPhase.HOLDING);
      expect(cargo.routeId).assertEqual(RouteId.MAIN);
      expect(state.diverter.occupiedCargoId).assertEqual(cargo.id);
      for (let i = 0; i < 25; i++) { SimulationEngine.step(state, config, createDefaultRuleSet(), 10040 + i * 20); }
      expect(blocking.distanceMm).assertEqual(312);
      expect(cargo.routeId).assertEqual(RouteId.MAIN);
      const released = SimulationEngine.step(state, config, createDefaultRuleSet(), 10540);
      expect(blocking.distanceMm >= LineGeometry.CARGO_LENGTH_MM + state.conveyor.minGapMm).assertTrue();
      expect(cargo.routeId).assertEqual(RouteId.A);
      expect(cargo.stage).assertEqual(CargoStage.EXITING);
      expect(state.diverter.phase).assertEqual(DiverterPhase.IDLE);
      expect(state.diverter.occupiedCargoId).assertEqual('');
      expect(released.results.length).assertEqual(0);
    });
    it('reaching_exit_emits_one_result_and_removes_cargo', 0, () => {
      const state = running(); state.cargos = [branchCargo(1, 1399)]; state.conveyor.activeCargoCount = 1;
      const first = SimulationEngine.step(state, createDefaultConfiguration(), createDefaultRuleSet(), 10020);
      const second = SimulationEngine.step(state, createDefaultConfiguration(), createDefaultRuleSet(), 10040);
      expect(first.results.length).assertEqual(1); expect(first.results[0].actualExit).assertEqual(ExitId.A);
      expect(second.results.length).assertEqual(0); expect(state.conveyor.activeCargoCount).assertEqual(0);
    });
    it('unhealthy_sensor_cannot_return_known_source_color', 0, () => {
      const state = running(); state.sensors[1].health = DeviceHealth.FAULTED;
      const cargo = branchCargo(1, 0);
      const measurement = SensorSimulator.sample(cargo, state.sensors, 10020);
      expect(RuleEngine.evaluate(measurement, createDefaultRuleSet(), 10020).status).assertEqual(DecisionStatus.BLOCKED);
    });
    it('interlock_pauses_before_moving_or_measuring', 0, () => {
      const state = running(); state.sensors[0].enabled = false;
      const result = SimulationEngine.step(state, createDefaultConfiguration(), createDefaultRuleSet(), 10020);
      expect(state.lineStatus).assertEqual(LineStatus.PAUSED); expect(state.elapsedRunMs).assertEqual(0);
      expect(result.events.length).assertEqual(1);
    });
    it('fixed_seed_reproduces_colors_and_weights', 0, () => {
      const first = running(); const second = running(); const config = createDefaultConfiguration();
      MockCargoSource.generate(first, config.simulation, 10000, []);
      MockCargoSource.generate(second, config.simulation, 10000, []);
      expect(first.cargos[0].sourceColor).assertEqual(second.cargos[0].sourceColor);
      expect(first.cargos[0].sourceWeightGrams).assertEqual(second.cargos[0].sourceWeightGrams);
      expect(first.generatorState.randomState).assertEqual(second.generatorState.randomState);
    });
    it('backpressure_preserves_rng_sequence_and_reports_reason', 0, () => {
      const state = running(); const config = createDefaultConfiguration();
      MockCargoSource.generate(state, config.simulation, 10000, []);
      const before = JSON.stringify(state.generatorState);
      expect(MockCargoSource.generate(state, config.simulation, 10020, [])).assertFalse();
      expect(JSON.stringify(state.generatorState)).assertEqual(before);
      expect(DeviceService.feedReason(state, config.simulation)).assertContain('间距');
      config.simulation.maxActiveCargo = 1;
      expect(DeviceService.feedReason(state, config.simulation)).assertContain('上限');
    });
    it('auto_mode_generates_only_at_due_time', 0, () => {
      const state = running(); const config = createDefaultConfiguration();
      config.simulation.mode = RunMode.AUTO; config.simulation.autoGenerate = true;
      state.generatorState.remainingMs = 40;
      SimulationEngine.step(state, config, createDefaultRuleSet(), 10020);
      expect(state.cargos.length).assertEqual(0);
      SimulationEngine.step(state, config, createDefaultRuleSet(), 10040);
      expect(state.cargos.length).assertEqual(1);
      expect(state.generatorState.remainingMs).assertEqual(1500);
    });
    it('legacy_checkpoint_without_timer_is_readable_and_negative_timer_is_rejected', 0, () => {
      const cp = initialCheckpoint();
      MockCargoSource.add(cp.stateDto, createDefaultConfiguration().simulation, CargoColor.RED, 6000, 10000, []);
      cp.lastEventSequence = cp.stateDto.eventSequence;
      const text = JSON.stringify(cp).replace(',"processingRemainingMs":0', '');
      expect(StorageCodec.checkpoint(text).stateDto.cargos[0].processingRemainingMs).assertEqual(0);
      cp.stateDto.cargos[0].processingRemainingMs = -1;
      let failed = false;
      try { StorageCodec.checkpoint(JSON.stringify(cp)); } catch (_) { failed = true; }
      expect(failed).assertTrue();
    });
  });
}
