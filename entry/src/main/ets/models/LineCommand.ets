import { CargoColor, FaultType, RunMode } from './Enums';

export enum CommandType {
  START = 'START', PAUSE = 'PAUSE', RESUME = 'RESUME', STOP = 'STOP', ADD_CARGO = 'ADD_CARGO',
  SET_SPEED = 'SET_SPEED', SET_MODE = 'SET_MODE', SET_CONFIGURATION = 'SET_CONFIGURATION',
  SET_SENSOR_ENABLED = 'SET_SENSOR_ENABLED',
  INJECT_FAULT = 'INJECT_FAULT', CLEAR_FAULT = 'CLEAR_FAULT', ACKNOWLEDGE_FAULT = 'ACKNOWLEDGE_FAULT',
  CLEAR_CARGOS = 'CLEAR_CARGOS', RETRY_SAVE = 'RETRY_SAVE'
}

export class LineCommand {
  type: CommandType;
  color: CargoColor = CargoColor.RED;
  weightGrams: number = 1000;
  speedMmPerSec: number = 600;
  mode: RunMode = RunMode.MANUAL;
  autoGenerate: boolean = false;
  minGapMm: number = 200;
  diverterSwitchMs: number = 300;
  generationIntervalMs: number = 1500;
  maxActiveCargo: number = 32;
  deviceId: string = '';
  enabled: boolean = true;
  faultType: FaultType = FaultType.CONVEYOR_JAM;
  faultId: string = '';
  confirmed: boolean = false;

  constructor(type: CommandType) { this.type = type; }
}

export class CommandResult {
  accepted: boolean;
  message: string;
  changed: boolean;

  constructor(accepted: boolean, message: string, changed: boolean = false) {
    this.accepted = accepted;
    this.message = message;
    this.changed = changed;
  }
}
