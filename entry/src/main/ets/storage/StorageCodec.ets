import { InputValidator } from '../common/InputValidator';
import { Cargo, CargoMeasurement } from '../models/Cargo';
import { ConfigurationSnapshot, SensorConfiguration } from '../models/Configuration';
import { Conveyor } from '../models/Conveyor';
import { DeviceFault } from '../models/DeviceFault';
import { Diverter } from '../models/Diverter';
import {
  CargoColor, CargoStage, CompareOperator, ConditionField, DataQuality, DecisionStatus, DeviceHealth,
  DiverterPhase, ExitId, FaultSeverity, FaultType, LineStatus, LogLevel, LogType, MatchMode,
  MeasurementStatus, MotionState, RouteId, RunMode, SensorType
} from '../models/Enums';
import { RuleDecision } from '../models/RuleDecision';
import { RunLog } from '../models/RunLog';
import { Sensor, SensorReading } from '../models/Sensor';
import { RuntimeCheckpoint, SimulationState } from '../models/SimulationState';
import { RuleCondition, RuleSet, SortingRule } from '../models/SortingRule';
import { RuleEngine } from '../services/RuleEngine';
import { JsonReader } from './JsonReader';
import { StorageError } from './StorageError';

const COLORS: CargoColor[] = [CargoColor.UNKNOWN, CargoColor.RED, CargoColor.BLUE, CargoColor.YELLOW, CargoColor.OTHER];
const EXITS: ExitId[] = [ExitId.NONE, ExitId.A, ExitId.B, ExitId.C, ExitId.PENDING];
const QUALITIES: DataQuality[] = [DataQuality.UNKNOWN, DataQuality.GOOD, DataQuality.FAULT, DataQuality.STALE];
const HEALTH: DeviceHealth[] = [DeviceHealth.HEALTHY, DeviceHealth.OFFLINE, DeviceHealth.FAULTED];
const SENSOR_TYPES: SensorType[] = [SensorType.PRESENCE, SensorType.COLOR, SensorType.WEIGHT];

export class StorageCodec {
  static ruleSet(text: string): RuleSet {
    const json = JsonReader.parse(text);
    const result = new RuleSet();
    result.version = json.number('version', 1);
    result.defaultExit = json.enumValue('defaultExit', EXITS);
    result.updatedAtMs = json.number('updatedAtMs');
    result.rules = json.array('rules', 50).map((item: JsonReader): SortingRule => {
      const rule = new SortingRule();
      rule.id = item.text('id', 64, false);
      rule.name = item.text('name', 64, false);
      rule.enabled = item.boolean('enabled');
      rule.priority = item.number('priority', 1, 50);
      rule.matchMode = item.enumValue('matchMode', [MatchMode.ALL, MatchMode.ANY]);
      rule.targetExit = item.enumValue('targetExit', EXITS);
      rule.conditions = item.array('conditions', 4).map((raw: JsonReader): RuleCondition => {
        const condition = new RuleCondition();
        condition.field = raw.enumValue('field', [ConditionField.COLOR, ConditionField.WEIGHT]);
        condition.operator = raw.enumValue('operator', [CompareOperator.EQ, CompareOperator.NE, CompareOperator.GT,
          CompareOperator.GE, CompareOperator.LT, CompareOperator.LE]);
        condition.colorValue = raw.enumValue('colorValue', COLORS);
        condition.weightGrams = raw.number('weightGrams', 0, 20000);
        return condition;
      });
      return rule;
    });
    if (!RuleEngine.validate(result).isValid) {
      throw new StorageError('INVALID_RULES', '保存的规则未通过业务校验');
    }
    return result;
  }

  static configuration(text: string): ConfigurationSnapshot {
    const json = JsonReader.parse(text);
    const result = new ConfigurationSnapshot();
    result.revision = json.number('revision', 1);
    const device = json.object('devices');
    result.devices.speedMmPerSec = device.number('speedMmPerSec', 100, 2000);
    result.devices.minGapMm = device.number('minGapMm', 200, 2000);
    result.devices.diverterSwitchMs = device.number('diverterSwitchMs', 20, 10000);
    result.devices.sensors = device.array('sensors', 3).map((item: JsonReader): SensorConfiguration => {
      const sensor = new SensorConfiguration();
      sensor.id = item.text('id', 64, false);
      sensor.name = item.text('name', 64, false);
      sensor.type = item.enumValue('type', SENSOR_TYPES);
      sensor.enabled = item.boolean('enabled');
      sensor.responseMs = item.number('responseMs', 20, 10000);
      return sensor;
    });
    const sensorIds: string[] = [];
    const sensorTypes: SensorType[] = [];
    for (let i = 0; i < result.devices.sensors.length; i++) {
      const sensor = result.devices.sensors[i];
      if (sensorIds.indexOf(sensor.id) >= 0 || sensorTypes.indexOf(sensor.type) >= 0) {
        throw new StorageError('INVALID_CONFIG', '传感器编号或类型重复');
      }
      sensorIds.push(sensor.id);
      sensorTypes.push(sensor.type);
    }
    if (sensorTypes.length !== 3) {
      throw new StorageError('INVALID_CONFIG', '必须配置在位、颜色和重量三类传感器');
    }
    const simulation = json.object('simulation');
    result.simulation.mode = simulation.enumValue('mode', [RunMode.MANUAL, RunMode.AUTO]);
    result.simulation.autoGenerate = simulation.boolean('autoGenerate');
    result.simulation.generationIntervalMs = simulation.number('generationIntervalMs', 500, 10000);
    result.simulation.weightMinGrams = simulation.number('weightMinGrams', 1, 20000);
    result.simulation.weightMaxGrams = simulation.number('weightMaxGrams', result.simulation.weightMinGrams, 20000);
    result.simulation.randomSeed = simulation.number('randomSeed', 1, 4294967295);
    result.simulation.maxActiveCargo = simulation.number('maxActiveCargo', 1, 32);
    const distribution = simulation.object('colorDistribution');
    result.simulation.colorDistribution.red = distribution.number('red', 0, 100);
    result.simulation.colorDistribution.blue = distribution.number('blue', 0, 100);
    result.simulation.colorDistribution.yellow = distribution.number('yellow', 0, 100);
    result.simulation.colorDistribution.other = distribution.number('other', 0, 100);
    const colors = result.simulation.colorDistribution;
    if (colors.red + colors.blue + colors.yellow + colors.other !== 100) {
      throw new StorageError('INVALID_CONFIG', '颜色分布之和必须为 100');
    }
    return result;
  }

  static measurement(json: JsonReader): CargoMeasurement {
    const result = new CargoMeasurement();
    result.status = json.enumValue('status', [MeasurementStatus.PENDING, MeasurementStatus.VALID, MeasurementStatus.INVALID]);
    result.color = json.enumValue('color', COLORS);
    result.weightGrams = json.number('weightGrams', -100000, 100000);
    result.colorQuality = json.enumValue('colorQuality', QUALITIES);
    result.weightQuality = json.enumValue('weightQuality', QUALITIES);
    result.measuredAtMs = json.number('measuredAtMs');
    if (result.status === MeasurementStatus.VALID && (!InputValidator.cargo(result.color, result.weightGrams).isValid ||
      result.colorQuality !== DataQuality.GOOD || result.weightQuality !== DataQuality.GOOD)) {
      throw new StorageError('INVALID_MEASUREMENT', '有效测量标记与实际读数不一致');
    }
    return result;
  }

  static decision(json: JsonReader): RuleDecision {
    const result = new RuleDecision();
    result.status = json.enumValue('status', [DecisionStatus.UNDECIDED, DecisionStatus.MATCHED,
      DecisionStatus.DEFAULT, DecisionStatus.BLOCKED]);
    result.ruleId = json.text('ruleId', 64);
    result.ruleNameSnapshot = json.text('ruleNameSnapshot', 64);
    result.ruleSetVersion = json.number('ruleSetVersion');
    result.conditionSummary = json.text('conditionSummary', 1024);
    result.targetExit = json.enumValue('targetExit', EXITS);
    result.isDefault = json.boolean('isDefault');
    result.reason = json.text('reason', 1024);
    result.decidedAtMs = json.number('decidedAtMs');
    if (result.status === DecisionStatus.MATCHED) {
      if (result.ruleId.length === 0 || result.ruleNameSnapshot.length === 0 || result.ruleSetVersion < 1 ||
        result.isDefault || result.targetExit === ExitId.NONE) {
        throw new StorageError('INVALID_DECISION', '命中规则的决策字段不完整');
      }
    } else if (result.status === DecisionStatus.DEFAULT) {
      if (!result.isDefault || result.targetExit !== ExitId.PENDING || result.ruleSetVersion < 1) {
        throw new StorageError('INVALID_DECISION', '默认分拣决策无效');
      }
    } else if (result.targetExit !== ExitId.NONE || result.isDefault) {
      throw new StorageError('INVALID_DECISION', '尚未完成的决策不能包含目标出口');
    }
    return result;
  }

  static cargo(json: JsonReader): Cargo {
    const result = new Cargo();
    result.id = json.text('id', 128, false);
    result.sequence = json.number('sequence', 1);
    result.sourceColor = json.enumValue('sourceColor', COLORS);
    result.sourceWeightGrams = json.number('sourceWeightGrams', 1, 20000);
    if (!InputValidator.isKnownColor(result.sourceColor)) {
      throw new StorageError('INVALID_CARGO', '货物源颜色无效');
    }
    result.measurement = StorageCodec.measurement(json.object('measurement'));
    result.decision = StorageCodec.decision(json.object('decision'));
    result.stage = json.enumValue('stage', [CargoStage.QUEUED, CargoStage.CONVEYING, CargoStage.READING,
      CargoStage.IDENTIFIED, CargoStage.DIVERTING, CargoStage.EXITING, CargoStage.COMPLETED,
      CargoStage.FAILED, CargoStage.CANCELLED]);
    result.routeId = json.enumValue('routeId', [RouteId.MAIN, RouteId.A, RouteId.B, RouteId.C, RouteId.PENDING]);
    result.distanceMm = json.number('distanceMm', 0, 1000000, false);
    // M2 checkpoints did not contain the processing timer. A missing timer restarts
    // sampling; invalid values in new checkpoints still fail validation.
    result.processingRemainingMs = json.has('processingRemainingMs') ? json.number('processingRemainingMs', 0, 10000) : 0;
    result.createdAtMs = json.number('createdAtMs');
    result.completedAtMs = json.number('completedAtMs');
    result.actualExit = json.enumValue('actualExit', EXITS);
    if (StorageCodec.isTerminal(result)) {
      if (result.completedAtMs < result.createdAtMs) {
        throw new StorageError('INVALID_CARGO', '完成时间早于创建时间');
      }
      if (result.stage === CargoStage.COMPLETED && (result.actualExit === ExitId.NONE ||
        result.actualExit !== result.decision.targetExit)) {
        throw new StorageError('INVALID_CARGO', '完成货物的实际出口与分拣决策不一致');
      }
    } else if (result.actualExit !== ExitId.NONE || result.completedAtMs !== 0) {
      throw new StorageError('INVALID_CARGO', '在途货物不能包含已到达结果');
    }
    if ([CargoStage.IDENTIFIED, CargoStage.DIVERTING, CargoStage.EXITING, CargoStage.COMPLETED]
      .indexOf(result.stage) >= 0 && (result.measurement.status !== MeasurementStatus.VALID ||
      (result.decision.status !== DecisionStatus.MATCHED && result.decision.status !== DecisionStatus.DEFAULT))) {
      throw new StorageError('INVALID_CARGO', '已识别或已分拣货物缺少有效测量和决策');
    }
    return result;
  }

  static isTerminal(cargo: Cargo): boolean {
    return cargo.stage === CargoStage.COMPLETED || cargo.stage === CargoStage.FAILED || cargo.stage === CargoStage.CANCELLED;
  }

  static fault(json: JsonReader): DeviceFault {
    const result = new DeviceFault();
    result.id = json.text('id', 128, false);
    result.type = json.enumValue('type', [FaultType.CONVEYOR_JAM, FaultType.COLOR_SENSOR, FaultType.DIVERTER,
      FaultType.INVALID_MEASUREMENT, FaultType.STORAGE]);
    result.deviceId = json.text('deviceId', 64, false);
    result.severity = json.enumValue('severity', [FaultSeverity.WARNING, FaultSeverity.BLOCKING]);
    result.affectedScope = json.text('affectedScope', 64, false);
    result.active = json.boolean('active');
    result.acknowledged = json.boolean('acknowledged');
    result.raisedAtMs = json.number('raisedAtMs');
    result.clearedAtMs = json.number('clearedAtMs');
    result.resolvedAtMs = json.number('resolvedAtMs');
    result.message = json.text('message', 1024);
    if (result.resolvedAtMs > 0 && (result.active || !result.acknowledged)) {
      throw new StorageError('INVALID_FAULT', '故障解决标记与活动状态不一致');
    }
    return result;
  }

  static log(text: string): RunLog {
    const json = JsonReader.parse(text);
    const result = new RunLog();
    result.id = json.text('id', 128, false);
    result.sessionId = json.text('sessionId', 64, false);
    result.eventSequence = json.number('eventSequence', 1);
    result.timestampMs = json.number('timestampMs');
    result.level = json.enumValue('level', [LogLevel.INFO, LogLevel.WARNING, LogLevel.ERROR]);
    result.type = json.enumValue('type', [LogType.OPERATION, LogType.CARGO_CREATED, LogType.MEASUREMENT,
      LogType.DECISION, LogType.COMPLETED, LogType.CANCELLED, LogType.FAULT_RAISED, LogType.FAULT_CLEARED,
      LogType.FAULT_ACKNOWLEDGED]);
    result.cargoId = json.text('cargoId', 128);
    result.deviceId = json.text('deviceId', 64);
    result.faultId = json.text('faultId', 128);
    result.message = json.text('message', 2048);
    return result;
  }

  private static conveyor(json: JsonReader): Conveyor {
    const result = new Conveyor();
    result.id = json.text('id', 64, false);
    result.health = json.enumValue('health', HEALTH);
    result.motion = json.enumValue('motion', [MotionState.STOPPED, MotionState.RUNNING, MotionState.PAUSED]);
    result.speedMmPerSec = json.number('speedMmPerSec', 100, 2000);
    result.minGapMm = json.number('minGapMm', 200, 2000);
    result.activeCargoCount = json.number('activeCargoCount', 0, 32);
    return result;
  }

  private static sensor(json: JsonReader): Sensor {
    const result = new Sensor();
    result.id = json.text('id', 64, false);
    result.name = json.text('name', 64, false);
    result.type = json.enumValue('type', SENSOR_TYPES);
    result.health = json.enumValue('health', HEALTH);
    result.enabled = json.boolean('enabled');
    result.responseMs = json.number('responseMs', 20, 10000);
    const reading = json.object('lastReading');
    result.lastReading.cargoId = reading.text('cargoId', 128);
    result.lastReading.quality = reading.enumValue('quality', QUALITIES);
    result.lastReading.color = reading.enumValue('color', COLORS);
    result.lastReading.weightGrams = reading.number('weightGrams', -100000, 100000);
    result.lastReading.present = reading.boolean('present');
    result.lastReading.timestampMs = reading.number('timestampMs');
    return result;
  }

  private static diverter(json: JsonReader): Diverter {
    const result = new Diverter();
    result.id = json.text('id', 64, false);
    result.health = json.enumValue('health', HEALTH);
    result.phase = json.enumValue('phase', [DiverterPhase.IDLE, DiverterPhase.SWITCHING, DiverterPhase.HOLDING]);
    result.currentExit = json.enumValue('currentExit', EXITS);
    result.targetExit = json.enumValue('targetExit', EXITS);
    result.occupiedCargoId = json.text('occupiedCargoId', 128);
    result.switchRemainingMs = json.number('switchRemainingMs', 0, 10000);
    return result;
  }

  static checkpoint(text: string): RuntimeCheckpoint {
    const json = JsonReader.parse(text);
    const result = new RuntimeCheckpoint();
    result.schemaVersion = json.number('schemaVersion', 1, 1);
    result.configurationRevision = json.number('configurationRevision', 1);
    result.sessionId = json.text('sessionId', 64, false);
    result.stateRevision = json.number('stateRevision', 1);
    result.lastEventSequence = json.number('lastEventSequence');
    result.savedAtMs = json.number('savedAtMs');
    const raw = json.object('stateDto');
    const state = new SimulationState();
    state.sessionId = raw.text('sessionId', 64, false);
    state.lineStatus = raw.enumValue('lineStatus', [LineStatus.IDLE, LineStatus.RUNNING, LineStatus.PAUSED,
      LineStatus.STOPPED, LineStatus.FAULTED]);
    state.pauseReason = raw.text('pauseReason', 1024);
    state.elapsedRunMs = raw.number('elapsedRunMs');
    state.eventSequence = raw.number('eventSequence');
    state.revision = raw.number('revision', 1);
    state.conveyor = StorageCodec.conveyor(raw.object('conveyor'));
    state.diverter = StorageCodec.diverter(raw.object('diverter'));
    state.sensors = raw.array('sensors', 3).map((item: JsonReader): Sensor => StorageCodec.sensor(item));
    state.faults = raw.array('faults', 100).map((item: JsonReader): DeviceFault => StorageCodec.fault(item));
    state.cargos = raw.array('cargos', 32).map((item: JsonReader): Cargo => StorageCodec.cargo(item));
    const generator = raw.object('generatorState');
    state.generatorState.nextSequence = generator.number('nextSequence', 1);
    state.generatorState.randomState = generator.number('randomState', 1, 4294967295);
    state.generatorState.remainingMs = generator.number('remainingMs', 0, 10000);
    if (state.sessionId !== result.sessionId || state.revision !== result.stateRevision ||
      state.eventSequence !== result.lastEventSequence || state.conveyor.activeCargoCount !== state.cargos.length) {
      throw new StorageError('INVALID_CHECKPOINT', '运行现场与检查点元数据不一致');
    }
    const ids: string[] = [];
    for (let i = 0; i < state.cargos.length; i++) {
      const cargo = state.cargos[i];
      if (ids.indexOf(cargo.id) >= 0 || StorageCodec.isTerminal(cargo) ||
        cargo.id !== `${state.sessionId}-${cargo.sequence}` || cargo.sequence >= state.generatorState.nextSequence) {
        throw new StorageError('INVALID_CHECKPOINT', '在途货物编号、阶段或生成序列无效');
      }
      ids.push(cargo.id);
    }
    if (state.diverter.occupiedCargoId.length > 0 && ids.indexOf(state.diverter.occupiedCargoId) < 0) {
      throw new StorageError('INVALID_CHECKPOINT', '分流机构占用的货物不存在');
    }
    const faultIds: string[] = [];
    for (let i = 0; i < state.faults.length; i++) {
      if (faultIds.indexOf(state.faults[i].id) >= 0) {
        throw new StorageError('INVALID_CHECKPOINT', '故障编号重复');
      }
      faultIds.push(state.faults[i].id);
    }
    const sensorIds: string[] = [];
    const sensorTypes: SensorType[] = [];
    for (let i = 0; i < state.sensors.length; i++) {
      if (sensorIds.indexOf(state.sensors[i].id) >= 0 || sensorTypes.indexOf(state.sensors[i].type) >= 0) {
        throw new StorageError('INVALID_CHECKPOINT', '运行现场传感器重复');
      }
      sensorIds.push(state.sensors[i].id);
      sensorTypes.push(state.sensors[i].type);
    }
    result.stateDto = state;
    return result;
  }

  static prepareRecovery(checkpoint: RuntimeCheckpoint): RuntimeCheckpoint {
    const copy = StorageCodec.checkpoint(JSON.stringify(checkpoint));
    const state = copy.stateDto;
    state.lineStatus = state.faults.some((fault: DeviceFault): boolean => fault.isBlocking()) ?
      LineStatus.FAULTED : LineStatus.PAUSED;
    state.pauseReason = state.lineStatus === LineStatus.FAULTED ? '存在未处理故障，请解除并确认' : '已恢复现场，等待手动继续';
    state.conveyor.motion = MotionState.STOPPED;
    for (let i = 0; i < state.sensors.length; i++) {
      state.sensors[i].lastReading = new SensorReading();
    }
    for (let i = 0; i < state.cargos.length; i++) {
      const cargo = state.cargos[i];
      if (cargo.decision.status !== DecisionStatus.MATCHED && cargo.decision.status !== DecisionStatus.DEFAULT) {
        cargo.measurement = new CargoMeasurement();
        cargo.decision = new RuleDecision();
        cargo.processingRemainingMs = 0;
      }
    }
    return copy;
  }
}
