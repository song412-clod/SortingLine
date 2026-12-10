import { Cargo, CargoMeasurement } from '../../../main/ets/models/Cargo';
import { CargoColor, CargoStage, ExitId, LineStatus, LogType, MotionState } from '../../../main/ets/models/Enums';
import { RunLog } from '../../../main/ets/models/RunLog';
import { RuntimeCheckpoint } from '../../../main/ets/models/SimulationState';
import { createDefaultRuleSet } from '../../../main/ets/services/DefaultRules';
import { RuleEngine } from '../../../main/ets/services/RuleEngine';
import { RuntimeTransition } from '../../../main/ets/storage/RuntimeRepository';
import { StorageCodec } from '../../../main/ets/storage/StorageCodec';

export function nextTransition(previous: RuntimeCheckpoint): RuntimeTransition {
  const result = new RuntimeTransition();
  result.checkpoint = StorageCodec.checkpoint(JSON.stringify(previous));
  result.checkpoint.stateRevision++;
  result.checkpoint.stateDto.revision++;
  result.checkpoint.lastEventSequence++;
  result.checkpoint.stateDto.eventSequence++;
  result.checkpoint.savedAtMs += 1000;
  result.checkpoint.stateDto.elapsedRunMs += 100;
  const event = new RunLog();
  event.sessionId = previous.sessionId;
  event.eventSequence = result.checkpoint.lastEventSequence;
  event.id = `${event.sessionId}:${event.eventSequence}`;
  event.timestampMs = result.checkpoint.savedAtMs;
  event.message = '设备测试事件';
  result.events = [event];
  return result;
}

export function activeCargoTransition(previous: RuntimeCheckpoint): RuntimeTransition {
  const result = nextTransition(previous);
  const cargo = new Cargo();
  cargo.sequence = previous.stateDto.generatorState.nextSequence;
  cargo.id = `${previous.sessionId}-${cargo.sequence}`;
  cargo.sourceColor = CargoColor.RED;
  cargo.sourceWeightGrams = 6000;
  cargo.createdAtMs = previous.savedAtMs + 1;
  cargo.measurement = CargoMeasurement.valid(CargoColor.RED, 6000, previous.savedAtMs + 2);
  cargo.decision = RuleEngine.evaluate(cargo.measurement, createDefaultRuleSet(), previous.savedAtMs + 3);
  cargo.stage = CargoStage.IDENTIFIED;
  cargo.distanceMm = 1234.5;
  result.checkpoint.stateDto.cargos.push(cargo);
  result.checkpoint.stateDto.conveyor.activeCargoCount++;
  result.checkpoint.stateDto.generatorState.nextSequence++;
  result.checkpoint.stateDto.lineStatus = LineStatus.RUNNING;
  result.checkpoint.stateDto.conveyor.motion = MotionState.RUNNING;
  result.events[0].type = LogType.CARGO_CREATED;
  result.events[0].cargoId = cargo.id;
  return result;
}

export function completedTransition(previous: RuntimeCheckpoint): RuntimeTransition {
  const result = nextTransition(previous);
  const cargo = result.checkpoint.stateDto.cargos[0];
  cargo.stage = CargoStage.COMPLETED;
  cargo.actualExit = ExitId.A;
  cargo.completedAtMs = result.checkpoint.savedAtMs;
  result.results = [cargo];
  result.checkpoint.stateDto.cargos = [];
  result.checkpoint.stateDto.conveyor.activeCargoCount = 0;
  result.events[0].type = LogType.COMPLETED;
  result.events[0].cargoId = cargo.id;
  return result;
}
