import { Cargo } from './Cargo';
import { Conveyor } from './Conveyor';
import { DeviceFault } from './DeviceFault';
import { Diverter } from './Diverter';
import { LineStatus, RunMode } from './Enums';
import { Sensor } from './Sensor';

export class ColorDistribution {
  red: number = 25;
  blue: number = 25;
  yellow: number = 25;
  other: number = 25;
}

export class SimulationConfig {
  mode: RunMode = RunMode.MANUAL;
  autoGenerate: boolean = false;
  generationIntervalMs: number = 1500;
  colorDistribution: ColorDistribution = new ColorDistribution();
  weightMinGrams: number = 1;
  weightMaxGrams: number = 20000;
  randomSeed: number = 1;
  maxActiveCargo: number = 32;
}

export class GeneratorState {
  randomState: number = 1;
  nextSequence: number = 1;
  remainingMs: number = 1500;
}

export class SimulationState {
  sessionId: string = '';
  lineStatus: LineStatus = LineStatus.IDLE;
  pauseReason: string = '';
  elapsedRunMs: number = 0;
  cargos: Cargo[] = [];
  conveyor: Conveyor = new Conveyor();
  diverter: Diverter = new Diverter();
  sensors: Sensor[] = [];
  faults: DeviceFault[] = [];
  generatorState: GeneratorState = new GeneratorState();
  eventSequence: number = 0;
  revision: number = 0;
}

export class RuntimeCheckpoint {
  schemaVersion: number = 1;
  configurationRevision: number = 1;
  sessionId: string = '';
  stateRevision: number = 0;
  lastEventSequence: number = 0;
  savedAtMs: number = 0;
  stateDto: SimulationState = new SimulationState();
}
