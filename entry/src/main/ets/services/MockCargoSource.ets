import { InputValidator } from '../common/InputValidator';
import { Cargo } from '../models/Cargo';
import { CargoColor, LogType } from '../models/Enums';
import { RunLog } from '../models/RunLog';
import { SimulationConfig, SimulationState } from '../models/SimulationState';
import { emitEvent } from './DomainEvents';
import { DeviceService } from './DeviceService';

export class MockCargoSource {
  static add(state: SimulationState, config: SimulationConfig, color: CargoColor, weightGrams: number,
    nowMs: number, events: RunLog[]): string {
    if (!InputValidator.cargo(color, weightGrams).isValid) { return '货物颜色或重量无效'; }
    const reason = DeviceService.feedReason(state, config);
    if (reason.length > 0) { return reason; }
    const cargo = new Cargo();
    cargo.sequence = state.generatorState.nextSequence++;
    cargo.id = `${state.sessionId}-${cargo.sequence}`;
    cargo.sourceColor = color;
    cargo.sourceWeightGrams = weightGrams;
    cargo.createdAtMs = nowMs;
    state.cargos.push(cargo);
    state.conveyor.activeCargoCount = state.cargos.length;
    emitEvent(state, events, nowMs, LogType.CARGO_CREATED, '货物已进入输送线', cargo.id);
    return '';
  }

  static generate(state: SimulationState, config: SimulationConfig, nowMs: number, events: RunLog[]): boolean {
    if (DeviceService.feedReason(state, config).length > 0) { return false; }
    let random = MockCargoSource.nextRandom(state.generatorState.randomState);
    const choice = random / 4294967296 * 100;
    const dist = config.colorDistribution;
    const color = choice < dist.red ? CargoColor.RED : choice < dist.red + dist.blue ? CargoColor.BLUE :
      choice < dist.red + dist.blue + dist.yellow ? CargoColor.YELLOW : CargoColor.OTHER;
    random = MockCargoSource.nextRandom(random);
    const grams = config.weightMinGrams + Math.floor(random / 4294967296 *
      (config.weightMaxGrams - config.weightMinGrams + 1));
    const reason = MockCargoSource.add(state, config, color, grams, nowMs, events);
    if (reason.length > 0) { return false; }
    state.generatorState.randomState = random;
    return true;
  }

  private static nextRandom(seed: number): number {
    // Full-period 32-bit LCG; arithmetic stays below JS integer precision limits.
    return (Math.imul(seed, 1664525) + 1013904223) >>> 0 || 1;
  }
}
