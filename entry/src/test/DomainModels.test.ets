import { describe, expect, it } from '@ohos/hypium';
import { Cargo } from '../main/ets/models/Cargo';
import { DeviceFault } from '../main/ets/models/DeviceFault';
import { CargoColor, DeviceHealth, ExitId, FaultSeverity, LineStatus } from '../main/ets/models/Enums';
import { Sensor } from '../main/ets/models/Sensor';
import { RuntimeCheckpoint, SimulationConfig, SimulationState } from '../main/ets/models/SimulationState';

export default function domainModelsTest() {
  describe('DomainModels', () => {
    it('different_cargos_do_not_share_measurement_or_decision', 0, () => {
      const first = new Cargo();
      const second = new Cargo();
      first.measurement.color = CargoColor.RED;
      first.decision.targetExit = ExitId.A;
      expect(second.measurement.color).assertEqual(CargoColor.UNKNOWN);
      expect(second.decision.targetExit).assertEqual(ExitId.NONE);
      expect(first.actualExit).assertEqual(ExitId.NONE);
    });

    it('fault_acknowledgement_cannot_clear_an_active_fault', 0, () => {
      const fault = new DeviceFault();
      fault.acknowledged = true;
      expect(fault.isBlocking()).assertTrue();
      fault.active = false;
      expect(fault.isBlocking()).assertFalse();
    });

    it('cleared_fault_still_needs_acknowledgement', 0, () => {
      const fault = new DeviceFault();
      fault.active = false;
      expect(fault.isBlocking()).assertTrue();
      fault.acknowledged = true;
      expect(fault.isBlocking()).assertFalse();
      fault.severity = FaultSeverity.WARNING;
      fault.active = true;
      expect(fault.isBlocking()).assertFalse();
    });

    it('independent_states_do_not_share_devices_or_fault_lists', 0, () => {
      const first = new SimulationState();
      const second = new SimulationState();
      first.conveyor.health = DeviceHealth.FAULTED;
      first.faults.push(new DeviceFault());
      first.sensors.push(new Sensor());
      expect(second.conveyor.health).assertEqual(DeviceHealth.HEALTHY);
      expect(second.faults.length).assertEqual(0);
      expect(second.sensors.length).assertEqual(0);
    });

    it('checkpoint_and_configuration_instances_are_independent', 0, () => {
      const checkpoint = new RuntimeCheckpoint();
      const other = new RuntimeCheckpoint();
      checkpoint.stateDto.lineStatus = LineStatus.FAULTED;
      expect(other.stateDto.lineStatus).assertEqual(LineStatus.IDLE);
      const config = new SimulationConfig();
      const next = new SimulationConfig();
      config.colorDistribution.red = 100;
      expect(next.colorDistribution.red).assertEqual(25);
    });
  });
}
