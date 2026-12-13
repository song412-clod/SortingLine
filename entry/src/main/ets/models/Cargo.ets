import { CargoColor, CargoStage, DataQuality, ExitId, MeasurementStatus, RouteId } from './Enums';
import { RuleDecision } from './RuleDecision';

export class CargoMeasurement {
  status: MeasurementStatus = MeasurementStatus.PENDING;
  color: CargoColor = CargoColor.UNKNOWN;
  weightGrams: number = 0;
  colorQuality: DataQuality = DataQuality.UNKNOWN;
  weightQuality: DataQuality = DataQuality.UNKNOWN;
  measuredAtMs: number = 0;

  static valid(color: CargoColor, weightGrams: number, measuredAtMs: number): CargoMeasurement {
    const measurement = new CargoMeasurement();
    measurement.status = MeasurementStatus.VALID;
    measurement.color = color;
    measurement.weightGrams = weightGrams;
    measurement.colorQuality = DataQuality.GOOD;
    measurement.weightQuality = DataQuality.GOOD;
    measurement.measuredAtMs = measuredAtMs;
    return measurement;
  }
}

export class Cargo {
  id: string = '';
  sequence: number = 0;
  sourceColor: CargoColor = CargoColor.UNKNOWN;
  sourceWeightGrams: number = 0;
  measurement: CargoMeasurement = new CargoMeasurement();
  decision: RuleDecision = new RuleDecision();
  stage: CargoStage = CargoStage.QUEUED;
  routeId: RouteId = RouteId.MAIN;
  distanceMm: number = 0;
  processingRemainingMs: number = 0;
  createdAtMs: number = 0;
  completedAtMs: number = 0;
  actualExit: ExitId = ExitId.NONE;
}
