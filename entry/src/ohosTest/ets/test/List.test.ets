import domainModelsTest from '../../../test/DomainModels.test';
import inputValidatorTest from '../../../test/InputValidator.test';
import ruleEngineTest from '../../../test/RuleEngine.test';

export default function testsuite() {
  domainModelsTest();
  inputValidatorTest();
  ruleEngineTest();
}
