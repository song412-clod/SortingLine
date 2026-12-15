import { relationalStore } from '@kit.ArkData';
import { Cargo } from '../models/Cargo';
import { ConfigurationSnapshot } from '../models/Configuration';
import { CargoStage, DecisionStatus, ExitId, LineStatus, LogType } from '../models/Enums';
import { RunLog } from '../models/RunLog';
import { Sensor } from '../models/Sensor';
import { RuntimeCheckpoint } from '../models/SimulationState';
import { StatisticsBucket, StatisticsSnapshot } from '../models/Statistics';
import { RuleEngine } from '../services/RuleEngine';
import { readConfiguration, writeConfiguration } from './ConfigurationRepository';
import { Database, readPayload } from './Database';
import { JsonReader } from './JsonReader';
import { readRuleVersion } from './RuleRepository';
import { StorageCodec } from './StorageCodec';
import { StorageError } from './StorageError';

export class RuntimeTransition {
  checkpoint: RuntimeCheckpoint = new RuntimeCheckpoint();
  events: RunLog[] = [];
  results: Cargo[] = [];
  configuration: ConfigurationSnapshot | null = null;
}

export class RestoreResult {
  status: string = 'EMPTY';
  checkpoint: RuntimeCheckpoint | null = null;
  message: string = '';
}

export class RuntimeRepository {
  private db: Database;

  constructor(db: Database) { this.db = db; }

  beginSession(createdAtMs: number): Promise<RuntimeCheckpoint> {
    if (!Number.isSafeInteger(createdAtMs) || createdAtMs < 0) {
      return Promise.reject(new StorageError('INVALID_TIME', '会话时间无效'));
    }
    return this.db.transaction(async (store: relationalStore.RdbStore): Promise<RuntimeCheckpoint> => {
      const previous = await readCheckpoint(store);
      if (previous !== null && (previous.stateDto.cargos.length > 0 ||
        previous.stateDto.faults.some((fault): boolean => fault.isBlocking()) ||
        previous.stateDto.lineStatus === LineStatus.RUNNING)) {
        throw new StorageError('ACTIVE_SESSION', '现有现场尚未结束，不能覆盖');
      }
      const configuration = await readConfiguration(store);
      const values: relationalStore.ValuesBucket = { created_at: createdAtMs, elapsed_run_ms: 0 };
      const id = await store.insert('sessions', values);
      const checkpoint = new RuntimeCheckpoint();
      checkpoint.sessionId = `session-${id}`;
      checkpoint.savedAtMs = createdAtMs;
      checkpoint.stateRevision = 1;
      checkpoint.configurationRevision = configuration.revision;
      const state = checkpoint.stateDto;
      state.sessionId = checkpoint.sessionId;
      state.revision = 1;
      state.conveyor.speedMmPerSec = configuration.devices.speedMmPerSec;
      state.conveyor.minGapMm = configuration.devices.minGapMm;
      state.generatorState.randomState = configuration.simulation.randomSeed;
      state.generatorState.remainingMs = configuration.simulation.generationIntervalMs;
      state.sensors = configuration.devices.sensors.map((config): Sensor => {
        const sensor = new Sensor();
        sensor.id = config.id;
        sensor.name = config.name;
        sensor.type = config.type;
        sensor.enabled = config.enabled;
        sensor.responseMs = config.responseMs;
        return sensor;
      });
      await writeCheckpoint(store, checkpoint);
      return checkpoint;
    });
  }

  commitTransition(transition: RuntimeTransition): Promise<boolean> {
    // Validate and detach the caller's objects before the first async operation.
    const checkpoint = StorageCodec.checkpoint(JSON.stringify(transition.checkpoint));
    const events = transition.events.map((event: RunLog): RunLog => StorageCodec.log(JSON.stringify(event)));
    const results = transition.results.map((cargo: Cargo): Cargo => StorageCodec.cargo(JsonReader.parse(JSON.stringify(cargo))));
    const configuration = transition.configuration === null ? null :
      StorageCodec.configuration(JSON.stringify(transition.configuration));
    return this.db.transaction(async (store: relationalStore.RdbStore): Promise<boolean> => {
      const current = await readCheckpoint(store);
      if (current === null || current.sessionId !== checkpoint.sessionId) {
        throw new StorageError('SESSION_MISMATCH', '运行会话不存在或已改变');
      }
      if (checkpoint.stateRevision === current.stateRevision) {
        if (JSON.stringify(checkpoint) !== JSON.stringify(current)) {
          throw new StorageError('REVISION_CONFLICT', '相同版本包含不同现场数据');
        }
        await RuntimeRepository.verifyReplay(store, events, results, configuration);
        return false;
      }
      if (checkpoint.stateRevision !== current.stateRevision + 1 ||
        checkpoint.lastEventSequence !== current.lastEventSequence + events.length ||
        checkpoint.savedAtMs < current.savedAtMs ||
        checkpoint.stateDto.elapsedRunMs < current.stateDto.elapsedRunMs ||
        checkpoint.stateDto.generatorState.nextSequence < current.stateDto.generatorState.nextSequence) {
        throw new StorageError('STALE_CHECKPOINT', '运行版本、事件序列或工艺时间不连续');
      }
      for (let i = 0; i < events.length; i++) {
        const event = events[i];
        if (event.sessionId !== checkpoint.sessionId || event.eventSequence !== current.lastEventSequence + i + 1 ||
          event.id !== `${event.sessionId}:${event.eventSequence}` || event.timestampMs > checkpoint.savedAtMs) {
          throw new StorageError('INVALID_EVENTS', '事件编号、顺序或时间无效');
        }
      }
      for (let i = 0; i < current.stateDto.cargos.length; i++) {
        const id = current.stateDto.cargos[i].id;
        if (!checkpoint.stateDto.cargos.some((cargo: Cargo): boolean => cargo.id === id) &&
          !results.some((cargo: Cargo): boolean => cargo.id === id)) {
          throw new StorageError('MISSING_RESULT', '在途货物消失但没有完成或取消记录');
        }
      }
      for (let i = 0; i < current.stateDto.faults.length; i++) {
        const fault = current.stateDto.faults[i];
        if (fault.isBlocking() && !checkpoint.stateDto.faults.some((next): boolean => next.id === fault.id)) {
          throw new StorageError('MISSING_FAULT', '未处理故障不能从检查点中移除');
        }
      }
      if (configuration !== null) { await writeConfiguration(store, configuration); }
      // Use the validated write snapshot inside the transaction. RDB queries may use
      // a pooled read connection that cannot see the uncommitted configuration write.
      const effectiveConfig = configuration === null ? await readConfiguration(store) : configuration;
      await validateReferences(store, checkpoint, effectiveConfig);
      for (let i = 0; i < results.length; i++) {
        const cargo = results[i];
        if (!StorageCodec.isTerminal(cargo) || cargo.id !== `${checkpoint.sessionId}-${cargo.sequence}` ||
          cargo.sequence >= checkpoint.stateDto.generatorState.nextSequence ||
          cargo.completedAtMs > checkpoint.savedAtMs ||
          !events.some((event: RunLog): boolean => event.cargoId === cargo.id &&
            event.type === (cargo.stage === CargoStage.CANCELLED ? LogType.CANCELLED : LogType.COMPLETED))) {
          throw new StorageError('INVALID_RESULT', '终结货物缺少匹配的事件或生成序列');
        }
        if (checkpoint.stateDto.cargos.some((active: Cargo): boolean => active.id === cargo.id)) {
          throw new StorageError('INVALID_RESULT', '已完成货物仍存在于在途列表');
        }
        await validateCargoDecision(store, cargo);
        await store.executeSql('INSERT INTO cargo_results(cargo_id,session_id,stage,exit_id,timestamp,payload) VALUES (?,?,?,?,?,?)',
          [cargo.id, checkpoint.sessionId, cargo.stage, cargo.actualExit, cargo.completedAtMs, JSON.stringify(cargo)]);
      }
      for (let i = 0; i < events.length; i++) {
        const event = events[i];
        if ((event.type === LogType.COMPLETED || event.type === LogType.CANCELLED) &&
          !results.some((cargo: Cargo): boolean => cargo.id === event.cargoId)) {
          throw new StorageError('INVALID_EVENTS', '完成事件缺少相应货物结果');
        }
        await store.executeSql('INSERT INTO run_logs(id,session_id,event_sequence,timestamp,type,level,cargo_id,payload) VALUES (?,?,?,?,?,?,?,?)',
          [event.id, event.sessionId, event.eventSequence, event.timestampMs, event.type, event.level, event.cargoId, JSON.stringify(event)]);
      }
      await writeCheckpoint(store, checkpoint);
      return true;
    });
  }

  private static async verifyReplay(store: relationalStore.RdbStore, events: RunLog[], results: Cargo[],
    configuration: ConfigurationSnapshot | null): Promise<void> {
    for (let i = 0; i < events.length; i++) {
      const stored = await readPayload(store, 'SELECT payload FROM run_logs WHERE id=?', [events[i].id]);
      if (stored !== JSON.stringify(events[i])) {
        throw new StorageError('REPLAY_CONFLICT', '重试的事件与已保存事件不同');
      }
    }
    for (let i = 0; i < results.length; i++) {
      const stored = await readPayload(store, 'SELECT payload FROM cargo_results WHERE cargo_id=?', [results[i].id]);
      if (stored !== JSON.stringify(results[i])) {
        throw new StorageError('REPLAY_CONFLICT', '重试的结果与已保存结果不同');
      }
    }
    if (configuration !== null && JSON.stringify(await readConfiguration(store)) !== JSON.stringify(configuration)) {
      throw new StorageError('REPLAY_CONFLICT', '重试的配置与已保存配置不同');
    }
  }

  restore(): Promise<RestoreResult> {
    return this.db.run(async (store: relationalStore.RdbStore): Promise<RestoreResult> => {
      const result = new RestoreResult();
      try {
        const checkpoint = await readCheckpoint(store);
        if (checkpoint === null) { return result; }
        await validateReferences(store, checkpoint, await readConfiguration(store));
        const maximum = await store.querySql('SELECT COALESCE(MAX(event_sequence),0),COUNT(*) FROM run_logs WHERE session_id=?',
          [checkpoint.sessionId]);
        try {
          maximum.goToFirstRow();
          if (maximum.getLong(0) !== checkpoint.lastEventSequence || maximum.getLong(1) !== checkpoint.lastEventSequence) {
            throw new StorageError('INVALID_EVENT_SEQUENCE', '检查点与日志序列不一致');
          }
        } finally { maximum.close(); }
        const terminal = await store.querySql('SELECT cargo_id,payload FROM cargo_results WHERE session_id=?', [checkpoint.sessionId]);
        try {
          while (terminal.goToNextRow()) {
            if (checkpoint.stateDto.cargos.some((cargo: Cargo): boolean => cargo.id === terminal.getString(0))) {
              throw new StorageError('INVALID_CHECKPOINT', '已完成货物不能恢复到传送带');
            }
            const cargo = StorageCodec.cargo(JsonReader.parse(terminal.getString(1)));
            if (cargo.sequence >= checkpoint.stateDto.generatorState.nextSequence || !StorageCodec.isTerminal(cargo)) {
              throw new StorageError('INVALID_CHECKPOINT', '生成器序列与已完成历史冲突');
            }
          }
        } finally { terminal.close(); }
        result.checkpoint = StorageCodec.prepareRecovery(checkpoint);
        result.status = 'RESTORED';
      } catch (error) {
        result.status = 'RECOVERY_REQUIRED';
        result.message = (error as Error).message;
      }
      return result;
    });
  }

  // The overview shows only committed arrivals, never an in-flight or cancelled cargo.
  recentCompleted(limit: number = 10): Promise<Cargo[]> {
    if (!Number.isInteger(limit) || limit < 1 || limit > 50) {
      return Promise.reject(new StorageError('INVALID_LIMIT', '最近完成货物的数量范围为 1—50'));
    }
    return this.db.run(async (store: relationalStore.RdbStore): Promise<Cargo[]> => {
      const rows = await store.querySql(
        'SELECT cargo_id,exit_id,timestamp,payload FROM cargo_results WHERE stage=? ORDER BY timestamp DESC,cargo_id DESC LIMIT ?',
        [CargoStage.COMPLETED, limit]);
      const cargos: Cargo[] = [];
      try {
        while (rows.goToNextRow()) {
          const cargo = StorageCodec.cargo(JsonReader.parse(rows.getString(3)));
          if (cargo.id !== rows.getString(0) || cargo.actualExit !== rows.getString(1) ||
            cargo.completedAtMs !== rows.getLong(2) || cargo.stage !== CargoStage.COMPLETED) {
            throw new StorageError('INVALID_RESULT', '完成货物记录与数据库字段不一致');
          }
          cargos.push(cargo);
        }
      } finally { rows.close(); }
      return cargos;
    });
  }

  statistics(nowMs: number = Date.now()): Promise<StatisticsSnapshot> {
    if (!Number.isSafeInteger(nowMs) || nowMs < 0) {
      return Promise.reject(new StorageError('INVALID_TIME', '统计时间无效'));
    }
    return this.db.run(async (store: relationalStore.RdbStore): Promise<StatisticsSnapshot> => {
      const result = new StatisticsSnapshot();
      const rows = await store.querySql('SELECT stage,exit_id,COUNT(*) FROM cargo_results GROUP BY stage,exit_id');
      try {
        while (rows.goToNextRow()) {
          const stage = rows.getString(0);
          const exit = rows.getString(1);
          const count = rows.getLong(2);
          if (stage === CargoStage.CANCELLED) { result.cancelledCount += count; }
          else if (stage === CargoStage.FAILED) { result.failedCount += count; }
          else if (exit === ExitId.A) { result.completedA += count; }
          else if (exit === ExitId.B) { result.completedB += count; }
          else if (exit === ExitId.C) { result.completedC += count; }
          else if (exit === ExitId.PENDING) { result.pendingCount += count; }
        }
      } finally { rows.close(); }
      const elapsed = await store.querySql('SELECT COALESCE(SUM(elapsed_run_ms),0) FROM sessions');
      try { elapsed.goToFirstRow(); result.runDurationMs = elapsed.getLong(0); }
      finally { elapsed.close(); }
      const checkpoint = await readCheckpoint(store);
      if (checkpoint !== null) { result.activeCount = checkpoint.stateDto.cargos.length; }
      const today = new Date(nowMs);
      today.setHours(0, 0, 0, 0);
      for (let offset = 6; offset >= 0; offset--) {
        const day = new Date(today.getTime());
        day.setDate(day.getDate() - offset);
        const bucket = new StatisticsBucket();
        bucket.startAtMs = day.getTime();
        result.timeBuckets.push(bucket);
      }
      const firstDay = result.timeBuckets[0].startAtMs;
      const dailyRows = await store.querySql(
        "SELECT strftime('%Y-%m-%d', timestamp / 1000, 'unixepoch', 'localtime'), stage, exit_id, COUNT(*) " +
        'FROM cargo_results WHERE timestamp>=? AND timestamp<=? GROUP BY 1,2,3',
        [firstDay, nowMs]);
      try {
        while (dailyRows.goToNextRow()) {
          const key = dailyRows.getString(0);
          const stage = dailyRows.getString(1);
          const exit = dailyRows.getString(2);
          const count = dailyRows.getLong(3);
          const bucket = result.timeBuckets.find((item: StatisticsBucket): boolean =>
            localDateKey(item.startAtMs) === key);
          if (bucket === undefined) { continue; }
          if (stage === CargoStage.CANCELLED) { bucket.cancelled += count; }
          else if (stage === CargoStage.FAILED) { bucket.failed += count; }
          else if (exit === ExitId.PENDING) { bucket.pending += count; }
          else if (exit === ExitId.A || exit === ExitId.B || exit === ExitId.C) { bucket.completed += count; }
        }
      } finally { dailyRows.close(); }
      return result;
    });
  }
}

function localDateKey(timestampMs: number): string {
  const date = new Date(timestampMs);
  const month = `${date.getMonth() + 1}`.padStart(2, '0');
  const day = `${date.getDate()}`.padStart(2, '0');
  return `${date.getFullYear()}-${month}-${day}`;
}

async function readCheckpoint(store: relationalStore.RdbStore): Promise<RuntimeCheckpoint | null> {
  const rows = await store.querySql('SELECT session_id,revision,event_sequence,payload FROM runtime_checkpoint WHERE id=1');
  try {
    if (!rows.goToFirstRow()) { return null; }
    const checkpoint = StorageCodec.checkpoint(rows.getString(3));
    if (checkpoint.sessionId !== rows.getString(0) || checkpoint.stateRevision !== rows.getLong(1) ||
      checkpoint.lastEventSequence !== rows.getLong(2)) {
      throw new StorageError('INVALID_CHECKPOINT', '数据库检查点字段不一致');
    }
    return checkpoint;
  } finally { rows.close(); }
}

async function validateReferences(store: relationalStore.RdbStore, checkpoint: RuntimeCheckpoint,
  config: ConfigurationSnapshot): Promise<void> {
  const session = await store.querySql('SELECT id FROM sessions WHERE id=?', [Number(checkpoint.sessionId.slice(8))]);
  try {
    if (!session.goToFirstRow() || checkpoint.sessionId !== `session-${session.getLong(0)}`) {
      throw new StorageError('INVALID_SESSION', '检查点引用的会话不存在');
    }
  } finally { session.close(); }
  const state = checkpoint.stateDto;
  if (checkpoint.configurationRevision !== config.revision || state.cargos.length > config.simulation.maxActiveCargo ||
    state.conveyor.speedMmPerSec !== config.devices.speedMmPerSec || state.conveyor.minGapMm !== config.devices.minGapMm ||
    state.sensors.length !== config.devices.sensors.length) {
    throw new StorageError('CONFIG_MISMATCH', '现场与配置版本或设备参数不一致');
  }
  for (let i = 0; i < state.sensors.length; i++) {
    const sensor = state.sensors[i];
    const configured = config.devices.sensors.find((item): boolean => item.id === sensor.id);
    if (configured === undefined || configured.type !== sensor.type || configured.enabled !== sensor.enabled ||
      configured.responseMs !== sensor.responseMs) {
      throw new StorageError('CONFIG_MISMATCH', '现场传感器与配置不一致');
    }
  }
  for (let i = 0; i < state.cargos.length; i++) { await validateCargoDecision(store, state.cargos[i]); }
}

async function validateCargoDecision(store: relationalStore.RdbStore, cargo: Cargo): Promise<void> {
  const decision = cargo.decision;
  if (decision.status !== DecisionStatus.MATCHED && decision.status !== DecisionStatus.DEFAULT) { return; }
  const rules = await readRuleVersion(store, decision.ruleSetVersion);
  const expected = RuleEngine.evaluate(cargo.measurement, rules, decision.decidedAtMs);
  if (JSON.stringify(expected) !== JSON.stringify(decision)) {
    throw new StorageError('DECISION_MISMATCH', '货物决策与其规则版本不一致');
  }
}

async function writeCheckpoint(store: relationalStore.RdbStore, checkpoint: RuntimeCheckpoint): Promise<void> {
  await store.executeSql('INSERT OR REPLACE INTO runtime_checkpoint(id,session_id,revision,event_sequence,payload) VALUES (1,?,?,?,?)',
    [checkpoint.sessionId, checkpoint.stateRevision, checkpoint.lastEventSequence, JSON.stringify(checkpoint)]);
  await store.executeSql('UPDATE sessions SET elapsed_run_ms=? WHERE id=?',
    [checkpoint.stateDto.elapsedRunMs, Number(checkpoint.sessionId.slice(8))]);
  for (let i = 0; i < checkpoint.stateDto.faults.length; i++) {
    const fault = checkpoint.stateDto.faults[i];
    await store.executeSql('INSERT OR REPLACE INTO fault_records(id,session_id,active,acknowledged,payload) VALUES (?,?,?,?,?)',
      [fault.id, checkpoint.sessionId, fault.active ? 1 : 0, fault.acknowledged ? 1 : 0, JSON.stringify(fault)]);
  }
}
