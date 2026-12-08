import { DeviceHealth, DiverterPhase, ExitId } from './Enums';

export class Diverter {
  id: string = 'diverter-main';
  health: DeviceHealth = DeviceHealth.HEALTHY;
  phase: DiverterPhase = DiverterPhase.IDLE;
  currentExit: ExitId = ExitId.PENDING;
  targetExit: ExitId = ExitId.NONE;
  occupiedCargoId: string = '';
  switchRemainingMs: number = 0;
}
