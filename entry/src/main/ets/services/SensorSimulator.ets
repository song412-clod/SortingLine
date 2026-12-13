import { Cargo, CargoMeasurement } from '../models/Cargo';
import { DataQuality, DeviceHealth, MeasurementStatus, SensorType } from '../models/Enums';
import { Sensor, SensorReading } from '../models/Sensor';

export class SensorSimulator {
  static responseMs(sensors: Sensor[]): number {
    return sensors.reduce((maximum: number, sensor: Sensor): number => Math.max(maximum, sensor.responseMs), 20);
  }

  static sample(cargo: Cargo, sensors: Sensor[], nowMs: number): CargoMeasurement {
    const required: SensorType[] = [SensorType.PRESENCE, SensorType.COLOR, SensorType.WEIGHT];
    if (required.some((type: SensorType): boolean => !sensors.some((sensor: Sensor): boolean =>
      sensor.type === type && sensor.enabled && sensor.health === DeviceHealth.HEALTHY))) {
      const invalid = new CargoMeasurement();
      invalid.status = MeasurementStatus.INVALID;
      invalid.colorQuality = DataQuality.FAULT;
      invalid.weightQuality = DataQuality.FAULT;
      invalid.measuredAtMs = nowMs;
      return invalid;
    }
    const result = CargoMeasurement.valid(cargo.sourceColor, cargo.sourceWeightGrams, nowMs);
    for (let i = 0; i < sensors.length; i++) {
      const reading = new SensorReading();
      reading.cargoId = cargo.id;
      reading.quality = DataQuality.GOOD;
      reading.timestampMs = nowMs;
      reading.present = true;
      if (sensors[i].type === SensorType.COLOR) { reading.color = result.color; }
      if (sensors[i].type === SensorType.WEIGHT) { reading.weightGrams = result.weightGrams; }
      sensors[i].lastReading = reading;
    }
    return result;
  }
}
