import { CargoMeasurement } from '../models/Cargo';
import { ConfigurationSnapshot } from '../models/Configuration';
import { DeviceFault } from '../models/DeviceFault';
import { CargoStage, DeviceHealth, DiverterPhase, FaultType, LineStatus, LogLevel, LogType, MotionState, SensorType } from '../models/Enums';
import { CommandResult } from '../models/LineCommand';
import { RunLog } from '../models/RunLog';
import { SimulationState } from '../models/SimulationState';
import { emitEvent } from './DomainEvents';

export class FaultService {
  static inject(state: SimulationState, type: FaultType, nowMs: number, events: RunLog[]): CommandResult {
    const existing = state.faults.find((fault: DeviceFault): boolean => fault.type === type && fault.active);
    if (existing !== undefined) { return new CommandResult(true, '该故障已处于活动状态'); }
    // Keep unresolved alarms; only prune fully handled history from the live site.
    state.faults = state.faults.filter((fault: DeviceFault): boolean => fault.active || !fault.acknowledged);
    if (state.faults.length >= 100) { return new CommandResult(false, '请先处理现有故障'); }
    const fault = new DeviceFault();
    fault.id = `${state.sessionId}-fault-${state.eventSequence + 1}`;
    fault.type = type;
    fault.raisedAtMs = nowMs;
    fault.deviceId = type === FaultType.CONVEYOR_JAM ? state.conveyor.id : type === FaultType.DIVERTER ?
      state.diverter.id : (state.sensors.find((sensor): boolean => sensor.type === SensorType.COLOR)?.id ?? 'color-main');
    fault.message = type === FaultType.CONVEYOR_JAM ? '传送带堵塞' : type === FaultType.DIVERTER ? '分流机构故障' :
      type === FaultType.COLOR_SENSOR ? '颜色传感器故障' : '识别数据无效';
    state.faults.push(fault);
    state.lineStatus = LineStatus.FAULTED;
    state.pauseReason = fault.message;
    state.conveyor.motion = MotionState.STOPPED;
    FaultService.refreshHealth(state);
    if (type === FaultType.COLOR_SENSOR || type === FaultType.INVALID_MEASUREMENT) {
      for (let i = 0; i < state.cargos.length; i++) {
        if (state.cargos[i].stage === CargoStage.READING) {
          state.cargos[i].processingRemainingMs = 0;
          state.cargos[i].measurement = new CargoMeasurement();
        }
      }
    }
    emitEvent(state, events, nowMs, LogType.FAULT_RAISED, fault.message, '', fault.deviceId, fault.id, LogLevel.ERROR);
    return new CommandResult(true, fault.message, true);
  }

  static clear(state: SimulationState, id: string, config: ConfigurationSnapshot, nowMs: number,
    events: RunLog[]): CommandResult {
    const fault = state.faults.find((item: DeviceFault): boolean => item.id === id);
    if (fault === undefined) { return new CommandResult(false, '故障记录不存在'); }
    if (!fault.active) { return new CommandResult(true, '故障原因已经解除'); }
    fault.active = false;
    fault.clearedAtMs = nowMs;
    if (fault.acknowledged) { fault.resolvedAtMs = nowMs; }
    if (fault.type === FaultType.DIVERTER && state.diverter.phase === DiverterPhase.SWITCHING) {
      state.diverter.switchRemainingMs = config.devices.diverterSwitchMs;
    }
    FaultService.refreshHealth(state);
    FaultService.updateLine(state);
    emitEvent(state, events, nowMs, LogType.FAULT_CLEARED, '故障原因已解除，需确认报警并手动继续', '', fault.deviceId, fault.id);
    return new CommandResult(true, '故障原因已解除', true);
  }

  static acknowledge(state: SimulationState, id: string, nowMs: number, events: RunLog[]): CommandResult {
    const fault = state.faults.find((item: DeviceFault): boolean => item.id === id);
    if (fault === undefined) { return new CommandResult(false, '故障记录不存在'); }
    if (fault.acknowledged) { return new CommandResult(true, '报警已经确认'); }
    fault.acknowledged = true;
    if (!fault.active) { fault.resolvedAtMs = nowMs; }
    FaultService.updateLine(state);
    emitEvent(state, events, nowMs, LogType.FAULT_ACKNOWLEDGED, '报警已确认', '', fault.deviceId, fault.id);
    return new CommandResult(true, '报警已确认', true);
  }

  private static updateLine(state: SimulationState): void {
    const blocking = state.faults.some((fault: DeviceFault): boolean => fault.isBlocking());
    state.lineStatus = blocking ? LineStatus.FAULTED : LineStatus.PAUSED;
    state.pauseReason = blocking ? '仍有未处理的阻断故障' : '故障已处理，等待手动继续';
    state.conveyor.motion = MotionState.STOPPED;
  }

  private static refreshHealth(state: SimulationState): void {
    state.conveyor.health = state.faults.some((f: DeviceFault): boolean => f.active && f.type === FaultType.CONVEYOR_JAM) ?
      DeviceHealth.FAULTED : DeviceHealth.HEALTHY;
    state.diverter.health = state.faults.some((f: DeviceFault): boolean => f.active && f.type === FaultType.DIVERTER) ?
      DeviceHealth.FAULTED : DeviceHealth.HEALTHY;
    for (let i = 0; i < state.sensors.length; i++) {
      if (state.sensors[i].type === SensorType.COLOR) {
        state.sensors[i].health = state.faults.some((f: DeviceFault): boolean => f.active && f.type === FaultType.COLOR_SENSOR) ?
          DeviceHealth.FAULTED : DeviceHealth.HEALTHY;
      }
    }
  }
}
