import domainModelsTest from './DomainModels.test';
import inputValidatorTest from './InputValidator.test';
import ruleEngineTest from './RuleEngine.test';
import storageCodecTest from './StorageCodec.test';

export default function testsuite() {
  domainModelsTest();
  inputValidatorTest();
  ruleEngineTest();
  storageCodecTest();
}
