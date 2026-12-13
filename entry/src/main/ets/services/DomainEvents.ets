import { LogLevel, LogType } from '../models/Enums';
import { RunLog } from '../models/RunLog';
import { SimulationState } from '../models/SimulationState';

export function emitEvent(state: SimulationState, events: RunLog[], nowMs: number, type: LogType,
  message: string, cargoId: string = '', deviceId: string = '', faultId: string = '',
  level: LogLevel = LogLevel.INFO): void {
  const event = new RunLog();
  event.sessionId = state.sessionId;
  event.eventSequence = ++state.eventSequence;
  event.id = `${state.sessionId}:${event.eventSequence}`;
  event.timestampMs = nowMs;
  event.type = type;
  event.message = message;
  event.cargoId = cargoId;
  event.deviceId = deviceId;
  event.faultId = faultId;
  event.level = level;
  events.push(event);
}
