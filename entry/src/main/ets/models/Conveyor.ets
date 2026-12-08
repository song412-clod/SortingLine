import { DeviceHealth, MotionState } from './Enums';

export class Conveyor {
  id: string = 'conveyor-main';
  health: DeviceHealth = DeviceHealth.HEALTHY;
  motion: MotionState = MotionState.STOPPED;
  speedMmPerSec: number = 600;
  minGapMm: number = 200;
  activeCargoCount: number = 0;
}
