import { LineGeometry } from '../common/LineGeometry';
import { DeviceHealth, LineStatus, RouteId, SensorType } from '../models/Enums';
import { DeviceFault } from '../models/DeviceFault';
import { SimulationConfig, SimulationState } from '../models/SimulationState';

export class DeviceService {
  static startReason(state: SimulationState): string {
    if (state.faults.some((fault: DeviceFault): boolean => fault.isBlocking())) { return '请先解除并确认全部阻断故障'; }
    if (state.conveyor.health !== DeviceHealth.HEALTHY || state.diverter.health !== DeviceHealth.HEALTHY) {
      return '输送带或分流机构不可用';
    }
    const types: SensorType[] = [SensorType.PRESENCE, SensorType.COLOR, SensorType.WEIGHT];
    for (let i = 0; i < types.length; i++) {
      const sensor = state.sensors.find((item): boolean => item.type === types[i]);
      if (sensor === undefined || !sensor.enabled || sensor.health !== DeviceHealth.HEALTHY) { return '必要传感器未就绪'; }
    }
    return '';
  }

  static feedReason(state: SimulationState, config: SimulationConfig): string {
    if (state.lineStatus === LineStatus.FAULTED || state.lineStatus === LineStatus.RECOVERY_REQUIRED) {
      return '故障状态禁止上料';
    }
    if (state.cargos.length >= config.maxActiveCargo) { return '在途货物已达上限'; }
    const clearance = LineGeometry.CARGO_LENGTH_MM + state.conveyor.minGapMm;
    if (state.cargos.some((cargo): boolean => cargo.routeId === RouteId.MAIN && cargo.distanceMm < clearance)) {
      return '入口间距不足，请等待前一件货物离开';
    }
    return '';
  }
}
