import { ConfigurationSnapshot } from '../models/Configuration';
import { RuntimeCheckpoint } from '../models/SimulationState';
import { RuleSet } from '../models/SortingRule';
import { RestoreResult, RuntimeTransition } from '../storage/RuntimeRepository';
import { StorageService } from './StorageService';

export class ControllerInitialState {
  configuration: ConfigurationSnapshot = new ConfigurationSnapshot();
  rules: RuleSet = new RuleSet();
  checkpoint: RuntimeCheckpoint = new RuntimeCheckpoint();
}

export interface ControllerStorage {
  load(nowMs: number): Promise<ControllerInitialState>;
  commit(transition: RuntimeTransition): Promise<boolean>;
  saveRules(rules: RuleSet): Promise<void>;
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
  close(): Promise<void> { return this.service.close(); }
}

export interface SimulationClock {
  monotonicMs(): number;
  wallMs(): number;
}
