import { CargoColor, CompareOperator, ConditionField, ExitId, MatchMode } from './Enums';

export class RuleCondition {
  field: ConditionField = ConditionField.COLOR;
  operator: CompareOperator = CompareOperator.EQ;
  colorValue: CargoColor = CargoColor.RED;
  weightGrams: number = 0;

  static color(color: CargoColor, operator: CompareOperator = CompareOperator.EQ): RuleCondition {
    const condition = new RuleCondition();
    condition.colorValue = color;
    condition.operator = operator;
    return condition;
  }

  static weight(operator: CompareOperator, grams: number): RuleCondition {
    const condition = new RuleCondition();
    condition.field = ConditionField.WEIGHT;
    condition.operator = operator;
    condition.weightGrams = grams;
    return condition;
  }
}

export class SortingRule {
  id: string = '';
  name: string = '';
  enabled: boolean = true;
  priority: number = 1;
  matchMode: MatchMode = MatchMode.ALL;
  conditions: RuleCondition[] = [];
  targetExit: ExitId = ExitId.A;
}

export class RuleSet {
  version: number = 1;
  rules: SortingRule[] = [];
  defaultExit: ExitId = ExitId.PENDING;
  updatedAtMs: number = 0;
}
