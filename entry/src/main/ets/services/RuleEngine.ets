import { InputValidator } from '../common/InputValidator';
import { Limits } from '../common/Limits';
import { ValidationResult, ValidationSeverity } from '../common/Validation';
import { CargoMeasurement } from '../models/Cargo';
import {
  CargoColor, CompareOperator, ConditionField, DataQuality, DecisionStatus, ExitId, MatchMode, MeasurementStatus
} from '../models/Enums';
import { RuleDecision } from '../models/RuleDecision';
import { RuleCondition, RuleSet, SortingRule } from '../models/SortingRule';

export class RuleEngine {
  static validate(ruleSet: RuleSet): ValidationResult {
    const result = new ValidationResult();
    if (!InputValidator.isIntegerInRange(ruleSet.version, 1, Number.MAX_SAFE_INTEGER)) {
      result.add('INVALID_VERSION', 'version', '规则版本必须为正整数');
    }
    if (ruleSet.defaultExit !== ExitId.PENDING) {
      result.add('INVALID_DEFAULT', 'defaultExit', '默认出口必须为待处理区');
    }
    if (ruleSet.rules.length > Limits.MAX_RULES) {
      result.add('TOO_MANY_RULES', 'rules', '规则数量不能超过 50 条');
      return result;
    }
    const ids: string[] = [];
    const priorities: number[] = [];
    for (let i = 0; i < ruleSet.rules.length; i++) {
      const rule = ruleSet.rules[i];
      const field = `rules[${i}]`;
      if (rule.id.trim().length === 0 || rule.id.length > 64 || ids.indexOf(rule.id) >= 0) {
        result.add('INVALID_ID', `${field}.id`, '规则编号必须非空、唯一且不超过 64 字符');
      }
      ids.push(rule.id);
      if (rule.name.trim().length === 0 || rule.name.length > 64) {
        result.add('INVALID_NAME', `${field}.name`, '规则名称必须为 1—64 字符');
      }
      if (!InputValidator.isIntegerInRange(rule.priority, 1, ruleSet.rules.length) ||
        priorities.indexOf(rule.priority) >= 0) {
        result.add('INVALID_PRIORITY', `${field}.priority`, '优先级必须从 1 连续排列且不重复');
      }
      priorities.push(rule.priority);
      if (!RuleEngine.isTargetExit(rule.targetExit)) {
        result.add('INVALID_EXIT', `${field}.targetExit`, '请选择 A、B、C 或待处理区');
      }
      if (rule.matchMode !== MatchMode.ALL && rule.matchMode !== MatchMode.ANY) {
        result.add('INVALID_MATCH_MODE', `${field}.matchMode`, '条件组合必须为 ALL 或 ANY');
      }
      if (rule.conditions.length < 1 || rule.conditions.length > Limits.MAX_CONDITIONS) {
        result.add('INVALID_CONDITION_COUNT', `${field}.conditions`, '每条规则需要 1—4 个条件');
        continue;
      }
      let validConditions = true;
      for (let j = 0; j < rule.conditions.length; j++) {
        if (!RuleEngine.validateCondition(rule.conditions[j], `${field}.conditions[${j}]`, result)) {
          validConditions = false;
        }
      }
      if (validConditions && (rule.matchMode === MatchMode.ALL || rule.matchMode === MatchMode.ANY) &&
        !RuleEngine.hasWitness(rule, null)) {
        result.add('IMPOSSIBLE_RULE', `${field}.conditions`, '此规则在有效颜色和重量范围内无法满足');
      }
    }
    if (result.isValid) {
      RuleEngine.addShadowWarnings(ruleSet, result);
    }
    return result;
  }

  static evaluate(measurement: CargoMeasurement, ruleSet: RuleSet, decidedAtMs: number): RuleDecision {
    const decision = new RuleDecision();
    decision.status = DecisionStatus.BLOCKED;
    if (!Number.isFinite(decidedAtMs) || decidedAtMs < 0) {
      decision.reason = '判定时间无效';
      return decision;
    }
    decision.decidedAtMs = decidedAtMs;
    if (measurement.status !== MeasurementStatus.VALID || measurement.colorQuality !== DataQuality.GOOD ||
      measurement.weightQuality !== DataQuality.GOOD ||
      !InputValidator.cargo(measurement.color, measurement.weightGrams).isValid ||
      !Number.isFinite(measurement.measuredAtMs) || measurement.measuredAtMs < 0 ||
      measurement.measuredAtMs > decidedAtMs) {
      decision.reason = '识别数据无效，请检查传感器并重新识别';
      return decision;
    }
    const validation = RuleEngine.validate(ruleSet);
    if (!validation.isValid) {
      decision.reason = '规则配置无效，请修复后重试';
      return decision;
    }
    decision.ruleSetVersion = ruleSet.version;
    const ordered = RuleEngine.orderedRules(ruleSet);
    for (let i = 0; i < ordered.length; i++) {
      const rule = ordered[i];
      if (rule.enabled && RuleEngine.matches(rule, measurement.color, measurement.weightGrams)) {
        decision.status = DecisionStatus.MATCHED;
        decision.ruleId = rule.id;
        decision.ruleNameSnapshot = rule.name;
        decision.conditionSummary = RuleEngine.describeRule(rule);
        decision.targetExit = rule.targetExit;
        decision.reason = `${RuleEngine.colorLabel(measurement.color)}、${measurement.weightGrams}g，命中“${rule.name}”`;
        return decision;
      }
    }
    decision.status = DecisionStatus.DEFAULT;
    decision.targetExit = ExitId.PENDING;
    decision.isDefault = true;
    decision.reason = '没有匹配的启用规则，进入待处理区';
    return decision;
  }

  private static validateCondition(condition: RuleCondition, field: string, result: ValidationResult): boolean {
    if (condition.field === ConditionField.COLOR) {
      if (!InputValidator.isKnownColor(condition.colorValue) ||
        (condition.operator !== CompareOperator.EQ && condition.operator !== CompareOperator.NE)) {
        result.add('INVALID_COLOR_CONDITION', field, '颜色条件只支持有效颜色的等于或不等于');
        return false;
      }
      return true;
    }
    if (condition.field === ConditionField.WEIGHT) {
      if (!InputValidator.isIntegerInRange(condition.weightGrams, 0, Limits.MAX_WEIGHT_GRAMS) ||
        !RuleEngine.isOperator(condition.operator)) {
        result.add('INVALID_WEIGHT_CONDITION', field, '重量阈值须为 0—20000 的整数克并使用有效比较符');
        return false;
      }
      return true;
    }
    result.add('INVALID_CONDITION_FIELD', field, '条件字段必须为颜色或重量');
    return false;
  }

  private static isTargetExit(exit: ExitId): boolean {
    return exit === ExitId.A || exit === ExitId.B || exit === ExitId.C || exit === ExitId.PENDING;
  }

  private static isOperator(operator: CompareOperator): boolean {
    return operator === CompareOperator.EQ || operator === CompareOperator.NE || operator === CompareOperator.GT ||
      operator === CompareOperator.GE || operator === CompareOperator.LT || operator === CompareOperator.LE;
  }

  private static orderedRules(ruleSet: RuleSet): SortingRule[] {
    return ruleSet.rules.slice().sort((a: SortingRule, b: SortingRule): number => a.priority - b.priority);
  }

  private static compare(actual: number, operator: CompareOperator, expected: number): boolean {
    switch (operator) {
      case CompareOperator.EQ: return actual === expected;
      case CompareOperator.NE: return actual !== expected;
      case CompareOperator.GT: return actual > expected;
      case CompareOperator.GE: return actual >= expected;
      case CompareOperator.LT: return actual < expected;
      case CompareOperator.LE: return actual <= expected;
      default: return false;
    }
  }

  private static matches(rule: SortingRule, color: CargoColor, grams: number): boolean {
    for (let i = 0; i < rule.conditions.length; i++) {
      const condition = rule.conditions[i];
      const matched = condition.field === ConditionField.COLOR ?
        (condition.operator === CompareOperator.EQ ? color === condition.colorValue : color !== condition.colorValue) :
        RuleEngine.compare(grams, condition.operator, condition.weightGrams);
      if (rule.matchMode === MatchMode.ANY && matched) {
        return true;
      }
      if (rule.matchMode === MatchMode.ALL && !matched) {
        return false;
      }
    }
    return rule.matchMode === MatchMode.ALL;
  }

  // Integer comparisons change truth only at a threshold and its neighbouring grams.
  // These representatives cover all possible outcomes without enumerating every gram.
  private static hasWitness(rule: SortingRule, blocker: SortingRule | null): boolean {
    const weights: number[] = [Limits.MIN_WEIGHT_GRAMS, Limits.MAX_WEIGHT_GRAMS];
    const conditions = blocker === null ? rule.conditions : rule.conditions.concat(blocker.conditions);
    for (let i = 0; i < conditions.length; i++) {
      if (conditions[i].field === ConditionField.WEIGHT) {
        for (let offset = -1; offset <= 1; offset++) {
          const candidate = conditions[i].weightGrams + offset;
          if (candidate >= Limits.MIN_WEIGHT_GRAMS && candidate <= Limits.MAX_WEIGHT_GRAMS &&
            weights.indexOf(candidate) < 0) {
            weights.push(candidate);
          }
        }
      }
    }
    const colors: CargoColor[] = [CargoColor.RED, CargoColor.BLUE, CargoColor.YELLOW, CargoColor.OTHER];
    for (let i = 0; i < colors.length; i++) {
      for (let j = 0; j < weights.length; j++) {
        if (RuleEngine.matches(rule, colors[i], weights[j]) &&
          (blocker === null || !RuleEngine.matches(blocker, colors[i], weights[j]))) {
          return true;
        }
      }
    }
    return false;
  }

  private static addShadowWarnings(ruleSet: RuleSet, result: ValidationResult): void {
    const ordered = RuleEngine.orderedRules(ruleSet);
    for (let i = 1; i < ordered.length; i++) {
      if (!ordered[i].enabled) {
        continue;
      }
      for (let j = 0; j < i; j++) {
        if (ordered[j].enabled && !RuleEngine.hasWitness(ordered[i], ordered[j])) {
          result.add('SHADOWED_RULE', `rules.${ordered[i].id}`, `“${ordered[i].name}”被更高优先级“${ordered[j].name}”完全覆盖`,
            ValidationSeverity.WARNING);
          break;
        }
      }
    }
  }

  private static describeRule(rule: SortingRule): string {
    const parts: string[] = [];
    for (let i = 0; i < rule.conditions.length; i++) {
      const condition = rule.conditions[i];
      parts.push(condition.field === ConditionField.COLOR ?
        `颜色 ${condition.operator} ${RuleEngine.colorLabel(condition.colorValue)}` :
        `重量 ${condition.operator} ${condition.weightGrams}g`);
    }
    return parts.join(rule.matchMode === MatchMode.ALL ? ' 且 ' : ' 或 ');
  }

  private static colorLabel(color: CargoColor): string {
    switch (color) {
      case CargoColor.RED: return '红色';
      case CargoColor.BLUE: return '蓝色';
      case CargoColor.YELLOW: return '黄色';
      case CargoColor.OTHER: return '其他颜色';
      default: return '未识别';
    }
  }
}
