import { ConfigurationSnapshot } from '../models/Configuration';
import { Cargo } from '../models/Cargo';
import { RuntimeCheckpoint } from '../models/SimulationState';
import { RuleSet } from '../models/SortingRule';
import { StatisticsSnapshot } from '../models/Statistics';
import { RestoreResult, RuntimeTransition } from '../storage/RuntimeRepository';
import { LogCursor, LogFilter, LogPage } from '../storage/LogRepository';
import { StorageService } from './StorageService';

export class ControllerInitialState {
  configuration: ConfigurationSnapshot = new ConfigurationSnapshot();
  rules: RuleSet = new RuleSet();
  checkpoint: RuntimeCheckpoint = new RuntimeCheckpoint();
}

export class OverviewHistory {
  recentResults: Cargo[] = [];
  statistics: StatisticsSnapshot = new StatisticsSnapshot();
}

export interface ControllerStorage {
  load(nowMs: number): Promise<ControllerInitialState>;
  commit(transition: RuntimeTransition): Promise<boolean>;
  saveRules(rules: RuleSet): Promise<void>;
  loadOverview(): Promise<OverviewHistory>;
  loadStatistics(nowMs?: number): Promise<StatisticsSnapshot>;
  queryLogs(filter: LogFilter, cursor: LogCursor | null, limit: number): Promise<LogPage>;
  close(): Promise<void>;
}

export class RepositoryControllerStorage implements ControllerStorage {
  private service: StorageService;
  constructor(service: StorageService) { this.service = service; }

  async load(nowMs: number): Promise<ControllerInitialState> {
    const result = new ControllerInitialState();
    result.configuration = await this.service.configurations.load();
    result.rules = await this.service.rules.load();
    const restored: RestoreResult = await this.service.runtime.restore();
    if (restored.status === 'RECOVERY_REQUIRED') { throw new Error(restored.message); }
    result.checkpoint = restored.checkpoint === null ? await this.service.runtime.beginSession(nowMs) : restored.checkpoint;
    return result;
  }

  commit(transition: RuntimeTransition): Promise<boolean> { return this.service.runtime.commitTransition(transition); }
  saveRules(rules: RuleSet): Promise<void> { return this.service.rules.saveVersion(rules); }
  async loadOverview(): Promise<OverviewHistory> {
    const result = new OverviewHistory();
    result.recentResults = await this.service.runtime.recentCompleted();
    result.statistics = await this.service.runtime.statistics();
    return result;
  }
  loadStatistics(nowMs: number = Date.now()): Promise<StatisticsSnapshot> {
    return this.service.runtime.statistics(nowMs);
  }
  queryLogs(filter: LogFilter, cursor: LogCursor | null, limit: number): Promise<LogPage> {
    return this.service.logs.query(filter, cursor, limit);
  }
  close(): Promise<void> { return this.service.close(); }
}

export interface SimulationClock {
  monotonicMs(): number;
  wallMs(): number;
}
