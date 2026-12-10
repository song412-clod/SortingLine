import { describe, expect, it } from '@ohos/hypium';
import { Cargo } from '../main/ets/models/Cargo';
import { createDefaultConfiguration } from '../main/ets/models/Configuration';
import { DeviceFault } from '../main/ets/models/DeviceFault';
import { CargoColor, CargoStage, LineStatus, MotionState } from '../main/ets/models/Enums';
import { RuntimeCheckpoint } from '../main/ets/models/SimulationState';
import { createDefaultRuleSet } from '../main/ets/services/DefaultRules';
import { JsonReader } from '../main/ets/storage/JsonReader';
import { StorageCodec } from '../main/ets/storage/StorageCodec';

function checkpoint(): RuntimeCheckpoint {
  const cp = new RuntimeCheckpoint();
  cp.sessionId = 'session-1';
  cp.stateRevision = 1;
  cp.stateDto.sessionId = cp.sessionId;
  cp.stateDto.revision = 1;
  return cp;
}

function rejected(action: () => void): boolean {
  try { action(); return false; } catch (_) { return true; }
}

export default function storageCodecTest() {
  describe('StorageCodec', () => {
    it('valid_rules_and_configuration_rehydrate_as_instances', 0, () => {
      const rules = StorageCodec.ruleSet(JSON.stringify(createDefaultRuleSet()));
      const config = StorageCodec.configuration(JSON.stringify(createDefaultConfiguration()));
      expect(rules.rules[0].name).assertEqual('红色重货');
      expect(config.devices.sensors.length).assertEqual(3);
      config.devices.sensors[0].name = '修改';
      expect(createDefaultConfiguration().devices.sensors[0].name).assertEqual('在位传感器');
    });
    it('malformed_root_missing_fields_and_wrong_types_are_rejected', 0, () => {
      const invalid: string[] = ['null', '[]', 'true', '{', '{}', '{"version":"1"}'];
      for (let i = 0; i < invalid.length; i++) {
        expect(rejected((): void => { StorageCodec.ruleSet(invalid[i]); })).assertTrue();
      }
    });
    it('invalid_enums_cannot_enter_the_domain', 0, () => {
      const text = JSON.stringify(createDefaultRuleSet()).replace('"ALL"', '"INVALID"');
      expect(rejected((): void => { StorageCodec.ruleSet(text); })).assertTrue();
    });
    it('invalid_distribution_and_weight_range_are_rejected', 0, () => {
      const config = createDefaultConfiguration();
      config.simulation.colorDistribution.red = 26;
      expect(rejected((): void => { StorageCodec.configuration(JSON.stringify(config)); })).assertTrue();
      config.simulation.colorDistribution.red = 25;
      config.simulation.weightMinGrams = 1000;
      config.simulation.weightMaxGrams = 999;
      expect(rejected((): void => { StorageCodec.configuration(JSON.stringify(config)); })).assertTrue();
    });
    it('duplicate_sensor_types_are_rejected', 0, () => {
      const config = createDefaultConfiguration();
      config.devices.sensors[1].type = config.devices.sensors[0].type;
      expect(rejected((): void => { StorageCodec.configuration(JSON.stringify(config)); })).assertTrue();
    });
    it('checkpoint_metadata_and_newer_version_are_rejected', 0, () => {
      const cp = checkpoint();
      cp.stateDto.revision = 2;
      expect(rejected((): void => { StorageCodec.checkpoint(JSON.stringify(cp)); })).assertTrue();
      cp.stateDto.revision = 1;
      cp.schemaVersion = 2;
      expect(rejected((): void => { StorageCodec.checkpoint(JSON.stringify(cp)); })).assertTrue();
    });
    it('recovery_stops_drive_and_requires_manual_continue', 0, () => {
      const cp = checkpoint();
      cp.stateDto.lineStatus = LineStatus.RUNNING;
      cp.stateDto.conveyor.motion = MotionState.RUNNING;
      const recovered = StorageCodec.prepareRecovery(cp);
      expect(recovered.stateDto.lineStatus).assertEqual(LineStatus.PAUSED);
      expect(recovered.stateDto.conveyor.motion).assertEqual(MotionState.STOPPED);
      expect(cp.stateDto.lineStatus).assertEqual(LineStatus.RUNNING);
    });
    it('uncleared_or_unacknowledged_fault_recovers_as_faulted', 0, () => {
      const cp = checkpoint();
      const fault = new DeviceFault();
      fault.id = 'fault-1';
      fault.deviceId = 'conveyor-main';
      fault.active = false;
      cp.stateDto.faults.push(fault);
      const recovered = StorageCodec.prepareRecovery(cp);
      expect(recovered.stateDto.lineStatus).assertEqual(LineStatus.FAULTED);
      expect(recovered.stateDto.faults[0].isBlocking()).assertTrue();
    });
    it('duplicate_cargo_and_invalid_generator_sequence_are_rejected', 0, () => {
      const cp = checkpoint();
      const cargo = new Cargo();
      cargo.id = 'session-1-1'; cargo.sequence = 1;
      cargo.sourceColor = CargoColor.RED; cargo.sourceWeightGrams = 6000;
      cp.stateDto.cargos = [cargo, cargo];
      cp.stateDto.conveyor.activeCargoCount = 2;
      cp.stateDto.generatorState.nextSequence = 2;
      expect(rejected((): void => { StorageCodec.checkpoint(JSON.stringify(cp)); })).assertTrue();
      cp.stateDto.cargos = [cargo]; cp.stateDto.conveyor.activeCargoCount = 1;
      cp.stateDto.generatorState.nextSequence = 1;
      expect(rejected((): void => { StorageCodec.checkpoint(JSON.stringify(cp)); })).assertTrue();
    });
    it('in_transit_cargo_cannot_already_be_completed', 0, () => {
      const cargo = new Cargo();
      cargo.id = 'session-1-1'; cargo.sequence = 1;
      cargo.sourceColor = CargoColor.BLUE; cargo.sourceWeightGrams = 1000;
      cargo.stage = CargoStage.IDENTIFIED;
      expect(rejected((): void => { StorageCodec.cargo(JsonReader.parse(JSON.stringify(cargo))); })).assertTrue();
    });
  });
}
