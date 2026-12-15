import { InputValidator } from '../common/InputValidator';
import { LineGeometry } from '../common/LineGeometry';
import { Cargo } from '../models/Cargo';
import { ConfigurationSnapshot } from '../models/Configuration';
import { CargoStage, DiverterPhase, ExitId, FaultType, LineStatus, LogType, MotionState, RunMode } from '../models/Enums';
import { CommandResult, CommandType, LineCommand } from '../models/LineCommand';
import { RunLog } from '../models/RunLog';
import { StatisticsSnapshot } from '../models/Statistics';
import { RuntimeCheckpoint } from '../models/SimulationState';
import { RuleSet } from '../models/SortingRule';
import { RuntimeTransition } from '../storage/RuntimeRepository';
import { LogCursor, LogFilter, LogPage } from '../storage/LogRepository';
import { StorageCodec } from '../storage/StorageCodec';
import { ControllerInitialState, ControllerStorage, OverviewHistory, SimulationClock } from './ControllerStorage';
import { DeviceService } from './DeviceService';
import { emitEvent } from './DomainEvents';
import { FaultService } from './FaultService';
import { MockCargoSource } from './MockCargoSource';
import { SimulationEngine } from './SimulationEngine';

export class ControllerSnapshot {
  checkpoint: RuntimeCheckpoint;
  configuration: ConfigurationSnapshot;
  rules: RuleSet;
  storageBlocked: boolean = false;
  background: boolean = false;
  lastError: string = '';

  constructor(checkpoint: RuntimeCheckpoint, configuration: ConfigurationSnapshot, rules: RuleSet) {
    this.checkpoint = checkpoint;
    this.configuration = configuration;
    this.rules = rules;
  }
}

export interface StateSubscription { dispose(): void; }

class Subscription implements StateSubscription {
  private release: () => void;
  constructor(release: () => void) { this.release = release; }
  dispose(): void { this.release(); }
}

export class SortingLineController {
  private storage: ControllerStorage;
  private clock: SimulationClock;
  private checkpoint: RuntimeCheckpoint;
  private configuration: ConfigurationSnapshot;
  private rules: RuleSet;
  private queue: Promise<void> = Promise.resolve();
  private listeners: ((snapshot: ControllerSnapshot) => void)[] = [];
  private pending: RuntimeTransition | null = null;
  private pendingConfig: ConfigurationSnapshot | null = null;
  private lastError: string = '';
  private background: boolean = false;
  private closed: boolean = false;
  private clockRunning: boolean = false;
  private timerId: number = -1;
  private clockGeneration: number = 0;
  private lastMonotonicMs: number = 0;
  private accumulatorMs: number = 0;
  private unsavedMs: number = 0;

  private constructor(storage: ControllerStorage, clock: SimulationClock, initial: ControllerInitialState) {
    this.storage = storage;
    this.clock = clock;
    this.checkpoint = StorageCodec.checkpoint(JSON.stringify(initial.checkpoint));
    this.configuration = StorageCodec.configuration(JSON.stringify(initial.configuration));
    this.rules = StorageCodec.ruleSet(JSON.stringify(initial.rules));
  }

  static async create(storage: ControllerStorage, clock: SimulationClock): Promise<SortingLineController> {
    const initial = await storage.load(clock.wallMs());
    return new SortingLineController(storage, clock, initial);
  }

  snapshot(): ControllerSnapshot {
    const snapshot = new ControllerSnapshot(StorageCodec.checkpoint(JSON.stringify(this.checkpoint)),
      StorageCodec.configuration(JSON.stringify(this.configuration)), StorageCodec.ruleSet(JSON.stringify(this.rules)));
    snapshot.storageBlocked = this.pending !== null;
    snapshot.lastError = this.lastError;
    snapshot.background = this.background;
    if (snapshot.storageBlocked) {
      snapshot.checkpoint.stateDto.lineStatus = LineStatus.PAUSED;
      snapshot.checkpoint.stateDto.conveyor.motion = MotionState.STOPPED;
      snapshot.checkpoint.stateDto.pauseReason = '保存失败，等待重试';
    }
    return snapshot;
  }

  subscribe(listener: (snapshot: ControllerSnapshot) => void): StateSubscription {
    if (this.closed) { throw new Error('控制器已关闭'); }
    this.listeners.push(listener);
    listener(this.snapshot());
    return new Subscription((): void => {
      this.listeners = this.listeners.filter((item): boolean => item !== listener);
    });
  }

  private publish(): void {
    const current = this.listeners.slice();
    for (let i = 0; i < current.length; i++) {
      try { current[i](this.snapshot()); } catch (_) { /* A view observer cannot break a committed business operation. */ }
    }
  }

  private enqueue<T>(action: () => Promise<T>): Promise<T> {
    const task = this.queue.then((): Promise<T> => {
      if (this.closed) { throw new Error('控制器已关闭'); }
      return action();
    });
    this.queue = task.then((): void => {}, (): void => {});
    return task;
  }

  execute(command: LineCommand): Promise<CommandResult> {
    // Explicit command copy prevents UI edits from changing a queued command.
    const copy = new LineCommand(command.type);
    copy.color = command.color; copy.weightGrams = command.weightGrams; copy.speedMmPerSec = command.speedMmPerSec;
    copy.mode = command.mode; copy.autoGenerate = command.autoGenerate; copy.deviceId = command.deviceId;
    copy.minGapMm = command.minGapMm; copy.diverterSwitchMs = command.diverterSwitchMs;
    copy.generationIntervalMs = command.generationIntervalMs; copy.maxActiveCargo = command.maxActiveCargo;
    copy.enabled = command.enabled; copy.faultType = command.faultType; copy.faultId = command.faultId;
    copy.confirmed = command.confirmed;
    return this.enqueue(async (): Promise<CommandResult> => {
      if (copy.type === CommandType.RETRY_SAVE) { return this.retrySave(); }
      if (this.pending !== null) { return new CommandResult(false, '请先重试保存'); }
      const next = StorageCodec.checkpoint(JSON.stringify(this.checkpoint));
      const config = StorageCodec.configuration(JSON.stringify(this.configuration));
      const transition = new RuntimeTransition();
      transition.checkpoint = next;
      const result = this.apply(copy, next, config, transition.events, transition.results);
      if (!result.accepted || !result.changed) { return result; }
      if (JSON.stringify(config) !== JSON.stringify(this.configuration)) {
        config.revision++;
        next.configurationRevision = config.revision;
        transition.configuration = config;
      }
      if (!(await this.save(transition, config))) { return new CommandResult(false, this.lastError); }
      return result;
    });
  }

  private apply(command: LineCommand, next: RuntimeCheckpoint, config: ConfigurationSnapshot,
    events: RunLog[], results: Cargo[]): CommandResult {
    const state = next.stateDto;
    const now = this.now();
    let message = '';
    switch (command.type) {
      case CommandType.START:
      case CommandType.RESUME: {
        if (this.background) { return new CommandResult(false, '应用在后台，不能启动'); }
        if (state.lineStatus === LineStatus.RUNNING) { return new CommandResult(true, '已经运行'); }
        if (command.type === CommandType.RESUME && state.lineStatus !== LineStatus.PAUSED) {
          return new CommandResult(false, '当前状态不能继续运行');
        }
        const reason = DeviceService.startReason(state);
        if (reason.length > 0) { return new CommandResult(false, reason); }
        state.lineStatus = LineStatus.RUNNING; state.conveyor.motion = MotionState.RUNNING;
        state.pauseReason = ''; message = '输送线已启动';
        break;
      }
      case CommandType.PAUSE:
        if (state.lineStatus !== LineStatus.RUNNING) { return new CommandResult(false, '仅运行中可以暂停'); }
        state.lineStatus = LineStatus.PAUSED; state.conveyor.motion = MotionState.PAUSED;
        state.pauseReason = '用户暂停'; message = state.pauseReason;
        break;
      case CommandType.STOP:
        if (state.lineStatus === LineStatus.FAULTED) { return new CommandResult(false, '请先处理故障'); }
        if (state.lineStatus === LineStatus.STOPPED) { return new CommandResult(true, '已经停止'); }
        state.lineStatus = LineStatus.STOPPED; state.conveyor.motion = MotionState.STOPPED;
        state.pauseReason = '用户停止，保留现场'; message = state.pauseReason;
        break;
      case CommandType.ADD_CARGO:
        message = MockCargoSource.add(state, config.simulation, command.color, command.weightGrams, now, events);
        return new CommandResult(message.length === 0, message.length === 0 ? '货物已添加' : message, message.length === 0);
      case CommandType.SET_SPEED:
        if (!InputValidator.isIntegerInRange(command.speedMmPerSec, 100, 2000)) {
          return new CommandResult(false, '速度范围为 100—2000mm/s');
        }
        if (config.devices.speedMmPerSec === command.speedMmPerSec) { return new CommandResult(true, '速度未改变'); }
        state.conveyor.speedMmPerSec = command.speedMmPerSec;
        config.devices.speedMmPerSec = command.speedMmPerSec; message = '输送速度已更新';
        break;
      case CommandType.SET_MODE:
        if (state.lineStatus === LineStatus.RUNNING || state.diverter.phase !== DiverterPhase.IDLE) {
          return new CommandResult(false, '请暂停运行并等待机构空闲后切换模式');
        }
        if (command.mode !== RunMode.MANUAL && command.mode !== RunMode.AUTO) { return new CommandResult(false, '运行模式无效'); }
        config.simulation.mode = command.mode; config.simulation.autoGenerate = command.autoGenerate;
        message = '运行模式已更新'; break;
      case CommandType.SET_CONFIGURATION: {
        if (state.lineStatus === LineStatus.RUNNING || state.diverter.phase !== DiverterPhase.IDLE) {
          return new CommandResult(false, '请暂停运行并等待分流机构空闲后修改参数');
        }
        if (!InputValidator.isIntegerInRange(command.speedMmPerSec, 100, 2000) ||
          !InputValidator.isIntegerInRange(command.minGapMm, 200, 2000) ||
          !InputValidator.isIntegerInRange(command.diverterSwitchMs, 20, 10000) ||
          !InputValidator.isIntegerInRange(command.generationIntervalMs, 500, 10000) ||
          !InputValidator.isIntegerInRange(command.maxActiveCargo, 1, 32)) {
          return new CommandResult(false, '设备或仿真参数超出允许范围');
        }
        if (command.maxActiveCargo < state.cargos.length) {
          return new CommandResult(false, '最大在途数量不能小于当前货物数量');
        }
        if (command.mode !== RunMode.MANUAL && command.mode !== RunMode.AUTO) {
          return new CommandResult(false, '运行模式无效');
        }
        config.devices.speedMmPerSec = command.speedMmPerSec;
        config.devices.minGapMm = command.minGapMm;
        config.devices.diverterSwitchMs = command.diverterSwitchMs;
        config.simulation.mode = command.mode;
        config.simulation.autoGenerate = command.mode === RunMode.AUTO && command.autoGenerate;
        config.simulation.generationIntervalMs = command.generationIntervalMs;
        config.simulation.maxActiveCargo = command.maxActiveCargo;
        state.conveyor.speedMmPerSec = command.speedMmPerSec;
        state.conveyor.minGapMm = command.minGapMm;
        message = '设备与仿真参数已保存';
        break;
      }
      case CommandType.SET_SENSOR_ENABLED: {
        if (state.lineStatus === LineStatus.RUNNING) { return new CommandResult(false, '请先暂停再修改传感器'); }
        const sensor = state.sensors.find((item): boolean => item.id === command.deviceId);
        const configured = config.devices.sensors.find((item): boolean => item.id === command.deviceId);
        if (sensor === undefined || configured === undefined) { return new CommandResult(false, '设备不存在'); }
        sensor.enabled = command.enabled; configured.enabled = command.enabled;
        message = command.enabled ? '传感器已启用' : '传感器已停用'; break;
      }
      case CommandType.INJECT_FAULT:
        if (command.faultType !== FaultType.CONVEYOR_JAM && command.faultType !== FaultType.COLOR_SENSOR &&
          command.faultType !== FaultType.DIVERTER) { return new CommandResult(false, '故障类型不支持手动注入'); }
        return FaultService.inject(state, command.faultType, now, events);
      case CommandType.CLEAR_FAULT: return FaultService.clear(state, command.faultId, config, now, events);
      case CommandType.ACKNOWLEDGE_FAULT: return FaultService.acknowledge(state, command.faultId, now, events);
      case CommandType.CLEAR_CARGOS:
        if (!command.confirmed) { return new CommandResult(false, '清空货物需要明确确认'); }
        if (state.lineStatus === LineStatus.RUNNING) { return new CommandResult(false, '请先暂停或停止'); }
        if (state.cargos.length === 0) { return new CommandResult(true, '没有在途货物'); }
        for (let i = 0; i < state.cargos.length; i++) {
          const cargo = state.cargos[i]; cargo.stage = CargoStage.CANCELLED; cargo.completedAtMs = now;
          results.push(cargo);
          emitEvent(state, events, now, LogType.CANCELLED, '用户确认取消在途货物', cargo.id);
        }
        state.cargos = []; state.conveyor.activeCargoCount = 0;
        state.diverter.phase = DiverterPhase.IDLE; state.diverter.occupiedCargoId = '';
        state.diverter.targetExit = ExitId.NONE; state.diverter.switchRemainingMs = 0;
        return new CommandResult(true, '在途货物已取消', true);
      default: return new CommandResult(false, '未知操作');
    }
    emitEvent(state, events, now, LogType.OPERATION, message, '', command.deviceId);
    return new CommandResult(true, message, true);
  }

  advance(elapsedMs: number): Promise<void> {
    return this.enqueue(async (): Promise<void> => {
      if (this.background || this.pending !== null || this.checkpoint.stateDto.lineStatus !== LineStatus.RUNNING) {
        this.accumulatorMs = 0; return;
      }
      if (!Number.isFinite(elapsedMs) || elapsedMs < 0) { throw new Error('时间步长无效'); }
      const transition = new RuntimeTransition();
      transition.checkpoint = StorageCodec.checkpoint(JSON.stringify(this.checkpoint));
      if (elapsedMs > LineGeometry.MAX_PULSE_MS) {
        const state = transition.checkpoint.stateDto;
        state.lineStatus = LineStatus.PAUSED; state.conveyor.motion = MotionState.STOPPED;
        state.pauseReason = '运行延迟过大，已暂停，请手动继续'; this.accumulatorMs = 0;
        emitEvent(state, transition.events, this.now(), LogType.OPERATION, state.pauseReason);
      } else {
        this.accumulatorMs += elapsedMs;
        while (this.accumulatorMs >= LineGeometry.STEP_MS && transition.checkpoint.stateDto.lineStatus === LineStatus.RUNNING) {
          this.accumulatorMs -= LineGeometry.STEP_MS;
          this.unsavedMs += LineGeometry.STEP_MS;
          const step = SimulationEngine.step(transition.checkpoint.stateDto, this.configuration, this.rules, this.now());
          transition.events.push(...step.events); transition.results.push(...step.results);
        }
      }
      if (transition.events.length > 0 || this.unsavedMs >= LineGeometry.CHECKPOINT_MS) {
        await this.save(transition, this.configuration);
      } else {
        this.checkpoint = transition.checkpoint;
        this.publish();
      }
    });
  }

  private async save(transition: RuntimeTransition, config: ConfigurationSnapshot): Promise<boolean> {
    const cp = transition.checkpoint;
    cp.stateRevision = this.checkpoint.stateRevision + 1;
    cp.stateDto.revision = cp.stateRevision;
    cp.lastEventSequence = cp.stateDto.eventSequence;
    cp.savedAtMs = this.now();
    try {
      await this.storage.commit(transition);
      this.checkpoint = cp;
      this.configuration = config;
      this.lastError = ''; this.unsavedMs = 0;
      this.lastMonotonicMs = this.clock.monotonicMs();
      this.publish();
      return true;
    } catch (error) {
      this.pending = transition;
      this.pendingConfig = config;
      this.lastError = `保存失败：${(error as Error).message}`;
      this.accumulatorMs = 0;
      this.publish();
      return false;
    }
  }

  private async retrySave(): Promise<CommandResult> {
    if (this.pending === null || this.pendingConfig === null) { return new CommandResult(true, '没有待重试的保存'); }
    try {
      await this.storage.commit(this.pending);
      this.checkpoint = this.pending.checkpoint;
      this.configuration = this.pendingConfig;
      this.pending = null; this.pendingConfig = null; this.lastError = ''; this.unsavedMs = 0;
      const transition = new RuntimeTransition();
      transition.checkpoint = StorageCodec.checkpoint(JSON.stringify(this.checkpoint));
      const state = transition.checkpoint.stateDto;
      if (state.lineStatus !== LineStatus.FAULTED) {
        state.lineStatus = LineStatus.PAUSED; state.conveyor.motion = MotionState.STOPPED;
        state.pauseReason = '保存已恢复，等待手动继续';
      }
      emitEvent(state, transition.events, this.now(), LogType.OPERATION, '保存重试成功，设备保持停止');
      const saved = await this.save(transition, this.configuration);
      return new CommandResult(saved, saved ? '保存已恢复，请手动继续' : this.lastError, saved);
    } catch (error) {
      this.lastError = `保存重试失败：${(error as Error).message}`; this.publish();
      return new CommandResult(false, this.lastError);
    }
  }

  saveRules(rules: RuleSet): Promise<CommandResult> {
    let copy: RuleSet;
    try { copy = StorageCodec.ruleSet(JSON.stringify(rules)); }
    catch (error) { return Promise.resolve(new CommandResult(false, (error as Error).message)); }
    return this.enqueue(async (): Promise<CommandResult> => {
      if (this.pending !== null) { return new CommandResult(false, '请先重试现场保存'); }
      try {
        await this.storage.saveRules(copy); this.rules = copy; this.lastMonotonicMs = this.clock.monotonicMs();
        this.publish(); return new CommandResult(true, '规则已保存，仅影响后续识别', true);
      } catch (error) { return new CommandResult(false, (error as Error).message); }
    });
  }

  loadOverview(): Promise<OverviewHistory> {
    return this.enqueue((): Promise<OverviewHistory> => this.storage.loadOverview());
  }

  loadStatistics(nowMs: number = Date.now()): Promise<StatisticsSnapshot> {
    return this.enqueue((): Promise<StatisticsSnapshot> => this.storage.loadStatistics(nowMs));
  }

  queryLogs(filter: LogFilter, cursor: LogCursor | null = null, limit: number = 30): Promise<LogPage> {
    const copy = new LogFilter();
    copy.sessionId = filter.sessionId; copy.cargoId = filter.cargoId;
    copy.level = filter.level; copy.type = filter.type;
    copy.fromMs = filter.fromMs; copy.toMs = filter.toMs;
    return this.enqueue((): Promise<LogPage> => this.storage.queryLogs(copy, cursor, limit));
  }

  setBackground(value: boolean): Promise<void> {
    // Set the gate immediately so an already queued START cannot run in background.
    this.background = value;
    return this.enqueue(async (): Promise<void> => {
      this.accumulatorMs = 0;
      if (value && this.pending === null) {
        const transition = new RuntimeTransition();
        transition.checkpoint = StorageCodec.checkpoint(JSON.stringify(this.checkpoint));
        const state = transition.checkpoint.stateDto;
        if (state.lineStatus === LineStatus.RUNNING) {
          state.lineStatus = LineStatus.PAUSED; state.conveyor.motion = MotionState.STOPPED;
          state.pauseReason = '应用进入后台，等待手动继续';
        }
        emitEvent(state, transition.events, this.now(), LogType.OPERATION, '应用进入后台，现场已保存');
        await this.save(transition, this.configuration);
      }
      this.lastMonotonicMs = this.clock.monotonicMs(); this.publish();
    });
  }

  runClock(): void {
    if (this.clockRunning || this.closed) { return; }
    this.clockRunning = true; this.lastMonotonicMs = this.clock.monotonicMs(); this.schedule();
  }

  private schedule(): void {
    if (!this.clockRunning || this.closed) { return; }
    const generation = this.clockGeneration;
    this.timerId = setTimeout((): void => {
      if (generation !== this.clockGeneration || !this.clockRunning || this.closed) { return; }
      const elapsed = Math.max(0, this.clock.monotonicMs() - this.lastMonotonicMs);
      this.advance(elapsed).catch((error: Error): void => { this.lastError = error.message; })
        .finally((): void => {
          this.lastMonotonicMs = this.clock.monotonicMs();
          if (generation === this.clockGeneration) { this.schedule(); }
        });
    }, LineGeometry.STEP_MS);
  }

  stopClock(): void {
    this.clockGeneration++;
    this.clockRunning = false;
    if (this.timerId >= 0) { clearTimeout(this.timerId); this.timerId = -1; }
  }

  close(): Promise<void> {
    this.stopClock();
    return this.enqueue(async (): Promise<void> => {
      if (this.pending === null) {
        const transition = new RuntimeTransition();
        transition.checkpoint = StorageCodec.checkpoint(JSON.stringify(this.checkpoint));
        if (transition.checkpoint.stateDto.lineStatus === LineStatus.RUNNING) {
          transition.checkpoint.stateDto.lineStatus = LineStatus.PAUSED;
          transition.checkpoint.stateDto.conveyor.motion = MotionState.STOPPED;
        }
        if (!(await this.save(transition, this.configuration))) { throw new Error(this.lastError); }
      } else { throw new Error('仍有未保存现场，请重试后关闭'); }
      await this.storage.close(); this.closed = true; this.listeners = [];
    });
  }

  private now(): number { return Math.max(this.checkpoint.savedAtMs, Math.floor(this.clock.wallMs())); }
}
