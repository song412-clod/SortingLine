import { SensorType } from './Enums';
import { SimulationConfig } from './SimulationState';

export class SensorConfiguration {
  id: string = '';
  name: string = '';
  type: SensorType = SensorType.PRESENCE;
  enabled: boolean = true;
  responseMs: number = 200;
}

export class DeviceConfiguration {
  speedMmPerSec: number = 600;
  minGapMm: number = 200;
  diverterSwitchMs: number = 300;
  sensors: SensorConfiguration[] = [];
}

export class ConfigurationSnapshot {
  revision: number = 1;
  devices: DeviceConfiguration = new DeviceConfiguration();
  simulation: SimulationConfig = new SimulationConfig();
}

export function createDefaultConfiguration(): ConfigurationSnapshot {
  const config = new ConfigurationSnapshot();
  const ids: string[] = ['presence-main', 'color-main', 'weight-main'];
  const names: string[] = ['在位传感器', '颜色传感器', '称重传感器'];
  const types: SensorType[] = [SensorType.PRESENCE, SensorType.COLOR, SensorType.WEIGHT];
  for (let i = 0; i < ids.length; i++) {
    const sensor = new SensorConfiguration();
    sensor.id = ids[i];
    sensor.name = names[i];
    sensor.type = types[i];
    config.devices.sensors.push(sensor);
  }
  return config;
}
