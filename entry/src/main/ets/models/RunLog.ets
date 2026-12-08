import { LogLevel, LogType } from './Enums';

export class RunLog {
  id: string = '';
  eventSequence: number = 0;
  timestampMs: number = 0;
  level: LogLevel = LogLevel.INFO;
  type: LogType = LogType.OPERATION;
  sessionId: string = '';
  cargoId: string = '';
  deviceId: string = '';
  faultId: string = '';
  message: string = '';
}
