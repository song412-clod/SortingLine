import { ConfigurationSnapshot, createDefaultConfiguration } from '../main/ets/models/Configuration';
import { RuntimeCheckpoint } from '../main/ets/models/SimulationState';
import { Sensor } from '../main/ets/models/Sensor';
import { RuleSet } from '../main/ets/models/SortingRule';
import { ControllerInitialState, ControllerStorage, OverviewHistory, SimulationClock } from '../main/ets/services/ControllerStorage';
import { createDefaultRuleSet } from '../main/ets/services/DefaultRules';
import { RuntimeTransition } from '../main/ets/storage/RuntimeRepository';
import { LogCursor, LogFilter, LogPage } from '../main/ets/storage/LogRepository';
import { StatisticsSnapshot } from '../main/ets/models/Statistics';
import { StorageCodec } from '../main/ets/storage/StorageCodec';
import { SortingLineController } from '../main/ets/services/SortingLineController';

export class ManualClock implements SimulationClock {
  time: number = 10000;
  monotonicMs(): number { return this.time; }
  wallMs(): number { return this.time; }
  elapse(ms: number): void { this.time += ms; }
}

export function initialCheckpoint(config: ConfigurationSnapshot = createDefaultConfiguration()): RuntimeCheckpoint {
  const cp = new RuntimeCheckpoint();
  cp.sessionId = 'session-1'; cp.stateRevision = 1; cp.savedAtMs = 10000;
  cp.configurationRevision = config.revision;
  cp.stateDto.sessionId = cp.sessionId; cp.stateDto.revision = 1;
  cp.stateDto.conveyor.speedMmPerSec = config.devices.speedMmPerSec;
  cp.stateDto.sensors = config.devices.sensors.map((value): Sensor => {
    const sensor = new Sensor(); sensor.id = value.id; sensor.name = value.name; sensor.type = value.type;
    sensor.responseMs = value.responseMs; sensor.enabled = value.enabled;
    return sensor;
  });
  return cp;
}

export class MemoryControllerStorage implements ControllerStorage {
  initial: ControllerInitialState = new ControllerInitialState();
  commits: number = 0;
  failuresRemaining: number = 0;
  resultIds: string[] = [];
  lastSaved: RuntimeCheckpoint;
  lastAttempt: string = '';
  closed: boolean = false;

  constructor() {
    this.initial.configuration = createDefaultConfiguration();
    this.initial.rules = createDefaultRuleSet();
    this.initial.checkpoint = initialCheckpoint();
    this.lastSaved = this.initial.checkpoint;
  }

  async load(nowMs: number): Promise<ControllerInitialState> { return this.initial; }
  async commit(transition: RuntimeTransition): Promise<boolean> {
    this.lastAttempt = JSON.stringify(transition);
    if (this.failuresRemaining > 0) { this.failuresRemaining--; throw new Error('测试写入故障'); }
    const next = StorageCodec.checkpoint(JSON.stringify(transition.checkpoint));
    if (next.stateRevision === this.lastSaved.stateRevision) { return false; }
    if (next.stateRevision !== this.lastSaved.stateRevision + 1 ||
      next.lastEventSequence !== this.lastSaved.lastEventSequence + transition.events.length) {
      throw new Error('检查点版本或事件序列不连续');
    }
    for (let i = 0; i < transition.results.length; i++) {
      if (this.resultIds.indexOf(transition.results[i].id) >= 0) { throw new Error('重复完成'); }
      this.resultIds.push(transition.results[i].id);
    }
    this.lastSaved = next; this.commits++;
    return true;
  }
  async saveRules(rules: RuleSet): Promise<void> { this.initial.rules = rules; }
  async loadOverview(): Promise<OverviewHistory> { return new OverviewHistory(); }
  async loadStatistics(nowMs: number = Date.now()): Promise<StatisticsSnapshot> { return new StatisticsSnapshot(); }
  async queryLogs(filter: LogFilter, cursor: LogCursor | null, limit: number): Promise<LogPage> { return new LogPage(); }
  async close(): Promise<void> { this.closed = true; }
}

export async function advanceFor(controller: SortingLineController, clock: ManualClock, ms: number): Promise<void> {
  for (let remaining = ms; remaining > 0; remaining -= 200) {
    const step = Math.min(200, remaining); clock.elapse(step); await controller.advance(step);
  }
}
