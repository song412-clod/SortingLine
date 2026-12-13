import { LineGeometry } from '../common/LineGeometry';
import { Cargo } from '../models/Cargo';
import { ConfigurationSnapshot } from '../models/Configuration';
import { CargoStage, DecisionStatus, DiverterPhase, ExitId, FaultType, LineStatus, LogType, MotionState, RouteId, RunMode } from '../models/Enums';
import { RunLog } from '../models/RunLog';
import { SimulationState } from '../models/SimulationState';
import { RuleSet } from '../models/SortingRule';
import { emitEvent } from './DomainEvents';
import { DeviceService } from './DeviceService';
import { FaultService } from './FaultService';
import { MockCargoSource } from './MockCargoSource';
import { RuleEngine } from './RuleEngine';
import { SensorSimulator } from './SensorSimulator';

export class SimulationStepResult {
  events: RunLog[] = [];
  results: Cargo[] = [];
}

// Mutates only the supplied draft; the controller owns snapshots and persistence.
export class SimulationEngine {
  static step(state: SimulationState, config: ConfigurationSnapshot, rules: RuleSet, nowMs: number): SimulationStepResult {
    const result = new SimulationStepResult();
    if (state.lineStatus !== LineStatus.RUNNING || state.conveyor.motion !== MotionState.RUNNING) { return result; }
    const interlock = DeviceService.startReason(state);
    if (interlock.length > 0) {
      state.lineStatus = LineStatus.PAUSED;
      state.pauseReason = interlock;
      state.conveyor.motion = MotionState.STOPPED;
      emitEvent(state, result.events, nowMs, LogType.OPERATION, interlock);
      return result;
    }
    state.elapsedRunMs += LineGeometry.STEP_MS;
    if (config.simulation.mode === RunMode.AUTO && config.simulation.autoGenerate) {
      state.generatorState.remainingMs = Math.max(0, state.generatorState.remainingMs - LineGeometry.STEP_MS);
      if (state.generatorState.remainingMs === 0 && MockCargoSource.generate(state, config.simulation, nowMs, result.events)) {
        state.generatorState.remainingMs = config.simulation.generationIntervalMs;
      }
    }
    const distance = state.conveyor.speedMmPerSec * LineGeometry.STEP_MS / 1000;
    // Branches move first. Vacated entry space is available to the diverter in this step.
    const branches = state.cargos.filter((cargo: Cargo): boolean => cargo.routeId !== RouteId.MAIN)
      .sort((a: Cargo, b: Cargo): number => b.distanceMm - a.distanceMm);
    const completedIds: string[] = [];
    for (let i = 0; i < branches.length; i++) {
      const cargo = branches[i];
      const ahead = branches.filter((item: Cargo): boolean => item.routeId === cargo.routeId &&
        item.distanceMm > cargo.distanceMm && completedIds.indexOf(item.id) < 0);
      ahead.sort((a: Cargo, b: Cargo): number => a.distanceMm - b.distanceMm);
      const leader = ahead.length === 0 ? undefined : ahead[0];
      const maximum = leader === undefined ? LineGeometry.BRANCH_LENGTH_MM :
        leader.distanceMm - LineGeometry.CARGO_LENGTH_MM - state.conveyor.minGapMm;
      cargo.distanceMm = Math.min(cargo.distanceMm + distance, Math.max(cargo.distanceMm, maximum));
      if (cargo.distanceMm >= LineGeometry.BRANCH_LENGTH_MM) {
        cargo.stage = CargoStage.COMPLETED;
        cargo.actualExit = cargo.decision.targetExit;
        cargo.completedAtMs = nowMs;
        result.results.push(cargo);
        completedIds.push(cargo.id);
        emitEvent(state, result.events, nowMs, LogType.COMPLETED, `货物已到达 ${cargo.actualExit} 出口`, cargo.id);
      }
    }
    state.cargos = state.cargos.filter((cargo: Cargo): boolean => completedIds.indexOf(cargo.id) < 0);
    const main = state.cargos.filter((cargo: Cargo): boolean => cargo.routeId === RouteId.MAIN)
      .sort((a: Cargo, b: Cargo): number => b.distanceMm - a.distanceMm);
    let leader: Cargo | null = null;
    for (let i = 0; i < main.length; i++) {
      const cargo = main[i];
      if (cargo.stage === CargoStage.QUEUED) { cargo.stage = CargoStage.CONVEYING; }
      if (cargo.stage === CargoStage.READING) {
        if (cargo.processingRemainingMs === 0) { cargo.processingRemainingMs = SensorSimulator.responseMs(state.sensors); }
        cargo.processingRemainingMs = Math.max(0, cargo.processingRemainingMs - LineGeometry.STEP_MS);
        if (cargo.processingRemainingMs === 0) {
          cargo.measurement = SensorSimulator.sample(cargo, state.sensors, nowMs);
          cargo.decision = RuleEngine.evaluate(cargo.measurement, rules, nowMs);
          if (cargo.decision.status === DecisionStatus.BLOCKED) {
            FaultService.inject(state, FaultType.INVALID_MEASUREMENT, nowMs, result.events);
            break;
          }
          cargo.stage = CargoStage.IDENTIFIED;
          emitEvent(state, result.events, nowMs, LogType.MEASUREMENT,
            `识别颜色 ${cargo.measurement.color}，重量 ${cargo.measurement.weightGrams}g`, cargo.id);
          emitEvent(state, result.events, nowMs, LogType.DECISION, cargo.decision.reason, cargo.id);
        }
      } else if (cargo.stage === CargoStage.DIVERTING) {
        state.diverter.switchRemainingMs = Math.max(0, state.diverter.switchRemainingMs - LineGeometry.STEP_MS);
        if (state.diverter.switchRemainingMs === 0) {
          const route = LineGeometry.route(cargo.decision.targetExit);
          const clear = !state.cargos.some((item: Cargo): boolean => item.routeId === route &&
            item.distanceMm < LineGeometry.CARGO_LENGTH_MM + state.conveyor.minGapMm);
          state.diverter.currentExit = cargo.decision.targetExit;
          state.diverter.phase = DiverterPhase.HOLDING;
          if (clear) {
            cargo.routeId = route;
            cargo.distanceMm = 0;
            cargo.stage = CargoStage.EXITING;
            state.diverter.phase = DiverterPhase.IDLE;
            state.diverter.occupiedCargoId = '';
            state.diverter.targetExit = ExitId.NONE;
            emitEvent(state, result.events, nowMs, LogType.OPERATION, '分流机构已放行货物', cargo.id, state.diverter.id);
          }
        }
      } else {
        const station = cargo.stage === CargoStage.CONVEYING ? LineGeometry.SENSOR_MM : LineGeometry.DIVERTER_MM;
        const maximum = leader === null || leader.routeId !== RouteId.MAIN ? station :
          Math.min(station, leader.distanceMm - LineGeometry.CARGO_LENGTH_MM - state.conveyor.minGapMm);
        cargo.distanceMm = Math.min(cargo.distanceMm + distance, Math.max(cargo.distanceMm, maximum));
        if (cargo.distanceMm >= station) {
          if (cargo.stage === CargoStage.CONVEYING) {
            cargo.stage = CargoStage.READING;
            cargo.processingRemainingMs = SensorSimulator.responseMs(state.sensors);
          } else if (cargo.stage === CargoStage.IDENTIFIED && state.diverter.occupiedCargoId.length === 0) {
            cargo.stage = CargoStage.DIVERTING;
            state.diverter.occupiedCargoId = cargo.id;
            state.diverter.targetExit = cargo.decision.targetExit;
            state.diverter.phase = DiverterPhase.SWITCHING;
            state.diverter.switchRemainingMs = config.devices.diverterSwitchMs;
          }
        }
      }
      if (cargo.routeId === RouteId.MAIN) { leader = cargo; }
    }
    state.conveyor.activeCargoCount = state.cargos.length;
    return result;
  }
}
