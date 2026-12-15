import domainModelsTest from './DomainModels.test';
import inputValidatorTest from './InputValidator.test';
import ruleEngineTest from './RuleEngine.test';
import storageCodecTest from './StorageCodec.test';
import simulationEngineTest from './SimulationEngine.test';
import sortingLineControllerTest from './SortingLineController.test';
import runtimeOwnerTest from './RuntimeOwner.test';
import ruleDraftOperationsTest from './RuleDraftOperations.test';

export default function testsuite() {
  domainModelsTest();
  inputValidatorTest();
  ruleEngineTest();
  storageCodecTest();
  simulationEngineTest();
  sortingLineControllerTest();
  runtimeOwnerTest();
  ruleDraftOperationsTest();
}
