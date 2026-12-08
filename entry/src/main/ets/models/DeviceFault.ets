import { FaultSeverity, FaultType } from './Enums';

export class DeviceFault {
  id: string = '';
  type: FaultType = FaultType.CONVEYOR_JAM;
  deviceId: string = '';
  severity: FaultSeverity = FaultSeverity.BLOCKING;
  affectedScope: string = 'LINE';
  active: boolean = true;
  acknowledged: boolean = false;
  raisedAtMs: number = 0;
  clearedAtMs: number = 0;
  resolvedAtMs: number = 0;
  message: string = '';

  isBlocking(): boolean {
    return this.severity === FaultSeverity.BLOCKING && (this.active || !this.acknowledged);
  }
}
