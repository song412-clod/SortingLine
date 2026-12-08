import { CargoColor, CompareOperator, ExitId } from '../models/Enums';
import { RuleCondition, RuleSet, SortingRule } from '../models/SortingRule';

export function createDefaultRuleSet(): RuleSet {
  const heavyRed = new SortingRule();
  heavyRed.id = 'heavy-red';
  heavyRed.name = '红色重货';
  heavyRed.priority = 1;
  heavyRed.conditions = [RuleCondition.color(CargoColor.RED), RuleCondition.weight(CompareOperator.GT, 5000)];
  heavyRed.targetExit = ExitId.A;

  const red = new SortingRule();
  red.id = 'red';
  red.name = '红色货物';
  red.priority = 2;
  red.conditions = [RuleCondition.color(CargoColor.RED)];
  red.targetExit = ExitId.B;

  const blue = new SortingRule();
  blue.id = 'blue';
  blue.name = '蓝色货物';
  blue.priority = 3;
  blue.conditions = [RuleCondition.color(CargoColor.BLUE)];
  blue.targetExit = ExitId.C;

  const ruleSet = new RuleSet();
  ruleSet.rules = [heavyRed, red, blue];
  return ruleSet;
}
