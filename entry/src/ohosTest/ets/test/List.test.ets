import domainModelsTest from '../../../test/DomainModels.test';
import inputValidatorTest from '../../../test/InputValidator.test';
import ruleEngineTest from '../../../test/RuleEngine.test';
import storageCodecTest from '../../../test/StorageCodec.test';
import storageTest from './Storage.test';
import restartRecoveryTest from './RestartRecovery.test';
import simulationEngineTest from '../../../test/SimulationEngine.test';
import sortingLineControllerTest from '../../../test/SortingLineController.test';
import runtimeOwnerTest from '../../../test/RuntimeOwner.test';
import controllerIntegrationTest from './ControllerIntegration.test';
import controllerRestartTest from './ControllerRestart.test';
import ruleDraftOperationsTest from '../../../test/RuleDraftOperations.test';

export default function testsuite() {
  domainModelsTest();
  inputValidatorTest();
  ruleEngineTest();
  storageCodecTest();
  storageTest();
  restartRecoveryTest();
  simulationEngineTest();
  sortingLineControllerTest();
  runtimeOwnerTest();
  controllerIntegrationTest();
  controllerRestartTest();
  ruleDraftOperationsTest();
}
