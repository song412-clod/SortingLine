import { CargoColor, DataQuality, DeviceHealth, SensorType } from './Enums';

export class SensorReading {
  cargoId: string = '';
  quality: DataQuality = DataQuality.UNKNOWN;
  color: CargoColor = CargoColor.UNKNOWN;
  weightGrams: number = 0;
  present: boolean = false;
  timestampMs: number = 0;
}

export class Sensor {
  id: string = '';
  name: string = '';
  type: SensorType = SensorType.PRESENCE;
  health: DeviceHealth = DeviceHealth.HEALTHY;
  enabled: boolean = true;
  responseMs: number = 200;
  lastReading: SensorReading = new SensorReading();
}
