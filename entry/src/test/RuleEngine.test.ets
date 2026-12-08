import { describe, expect, it } from '@ohos/hypium';
import { ValidationIssue } from '../main/ets/common/Validation';
import { CargoMeasurement } from '../main/ets/models/Cargo';
import {
  CargoColor, CompareOperator, DataQuality, DecisionStatus, ExitId, MatchMode, MeasurementStatus
} from '../main/ets/models/Enums';
import { RuleCondition, RuleSet, SortingRule } from '../main/ets/models/SortingRule';
import { createDefaultRuleSet } from '../main/ets/services/DefaultRules';
import { RuleEngine } from '../main/ets/services/RuleEngine';

function reading(color: CargoColor = CargoColor.RED, grams: number = 6000): CargoMeasurement {
  return CargoMeasurement.valid(color, grams, 100);
}

function oneRule(conditions: RuleCondition[], mode: MatchMode = MatchMode.ALL): RuleSet {
  const rule = new SortingRule();
  rule.id = 'custom';
  rule.name = '测试规则';
  rule.conditions = conditions;
  rule.matchMode = mode;
  const set = new RuleSet();
  set.rules = [rule];
  return set;
}

export default function ruleEngineTest() {
  describe('RuleEngine', () => {
    it('default_rules_are_valid', 0, () => {
      const result = RuleEngine.validate(createDefaultRuleSet());
      expect(result.isValid).assertTrue();
      expect(result.issues.length).assertEqual(0);
    });

    it('heavy_red_uses_highest_priority', 0, () => {
      const result = RuleEngine.evaluate(reading(), createDefaultRuleSet(), 200);
      expect(result.targetExit).assertEqual(ExitId.A);
      expect(result.ruleId).assertEqual('heavy-red');
      expect(result.status).assertEqual(DecisionStatus.MATCHED);
      expect(result.reason).assertContain('6000g');
    });

    it('weight_threshold_neighbours_4999_5000_5001', 0, () => {
      const weights: number[] = [4999, 5000, 5001];
      const exits: ExitId[] = [ExitId.B, ExitId.B, ExitId.A];
      for (let i = 0; i < weights.length; i++) {
        expect(RuleEngine.evaluate(reading(CargoColor.RED, weights[i]), createDefaultRuleSet(), 200).targetExit)
          .assertEqual(exits[i]);
      }
    });

    it('blue_uses_c_exit', 0, () => {
      expect(RuleEngine.evaluate(reading(CargoColor.BLUE), createDefaultRuleSet(), 200).targetExit).assertEqual(ExitId.C);
    });

    it('unmatched_valid_color_uses_pending', 0, () => {
      const result = RuleEngine.evaluate(reading(CargoColor.OTHER), createDefaultRuleSet(), 200);
      expect(result.status).assertEqual(DecisionStatus.DEFAULT);
      expect(result.isDefault).assertTrue();
      expect(result.targetExit).assertEqual(ExitId.PENDING);
    });

    it('disabled_high_priority_rule_is_skipped', 0, () => {
      const set = createDefaultRuleSet();
      set.rules[0].enabled = false;
      expect(RuleEngine.evaluate(reading(), set, 200).targetExit).assertEqual(ExitId.B);
    });

    it('priority_does_not_depend_on_array_order_or_mutate_it', 0, () => {
      const set = createDefaultRuleSet();
      set.rules.reverse();
      expect(RuleEngine.evaluate(reading(), set, 200).targetExit).assertEqual(ExitId.A);
      expect(set.rules[0].id).assertEqual('blue');
    });

    it('changed_priority_changes_next_decision', 0, () => {
      const set = createDefaultRuleSet();
      set.rules[0].priority = 2;
      set.rules[1].priority = 1;
      expect(RuleEngine.evaluate(reading(), set, 200).targetExit).assertEqual(ExitId.B);
    });

    it('all_and_any_have_different_meaning', 0, () => {
      const conditions = [RuleCondition.color(CargoColor.RED), RuleCondition.weight(CompareOperator.GT, 5000)];
      const all = oneRule(conditions, MatchMode.ALL);
      const any = oneRule(conditions, MatchMode.ANY);
      expect(RuleEngine.evaluate(reading(CargoColor.BLUE), all, 200).targetExit).assertEqual(ExitId.PENDING);
      expect(RuleEngine.evaluate(reading(CargoColor.BLUE), any, 200).targetExit).assertEqual(ExitId.A);
      expect(RuleEngine.evaluate(reading(CargoColor.RED, 100), any, 200).targetExit).assertEqual(ExitId.A);
    });

    it('all_six_weight_operators_include_correct_boundary', 0, () => {
      const operators: CompareOperator[] = [CompareOperator.EQ, CompareOperator.NE, CompareOperator.GT,
        CompareOperator.GE, CompareOperator.LT, CompareOperator.LE];
      const expectedAt5000: boolean[] = [true, false, false, true, false, true];
      const expectedAt5001: boolean[] = [false, true, true, true, false, false];
      for (let i = 0; i < operators.length; i++) {
        const set = oneRule([RuleCondition.weight(operators[i], 5000)]);
        expect(RuleEngine.evaluate(reading(CargoColor.RED, 5000), set, 200).status === DecisionStatus.MATCHED)
          .assertEqual(expectedAt5000[i]);
        expect(RuleEngine.evaluate(reading(CargoColor.RED, 5001), set, 200).status === DecisionStatus.MATCHED)
          .assertEqual(expectedAt5001[i]);
      }
    });

    it('color_not_equal_is_supported', 0, () => {
      const set = oneRule([RuleCondition.color(CargoColor.RED, CompareOperator.NE)]);
      expect(RuleEngine.evaluate(reading(CargoColor.BLUE), set, 200).targetExit).assertEqual(ExitId.A);
      expect(RuleEngine.evaluate(reading(), set, 200).targetExit).assertEqual(ExitId.PENDING);
    });

    it('empty_ruleset_has_a_valid_default', 0, () => {
      const result = RuleEngine.evaluate(reading(), new RuleSet(), 200);
      expect(result.status).assertEqual(DecisionStatus.DEFAULT);
      expect(result.ruleSetVersion).assertEqual(1);
    });

    it('pending_or_invalid_measurement_is_blocked', 0, () => {
      const measurement = new CargoMeasurement();
      expect(RuleEngine.evaluate(measurement, createDefaultRuleSet(), 200).status).assertEqual(DecisionStatus.BLOCKED);
      measurement.status = MeasurementStatus.INVALID;
      expect(RuleEngine.evaluate(measurement, createDefaultRuleSet(), 200).targetExit).assertEqual(ExitId.NONE);
    });

    it('faulty_or_stale_sensor_cannot_use_default_exit', 0, () => {
      const measurement = reading(CargoColor.OTHER);
      measurement.colorQuality = DataQuality.FAULT;
      const result = RuleEngine.evaluate(measurement, new RuleSet(), 200);
      expect(result.status).assertEqual(DecisionStatus.BLOCKED);
      expect(result.isDefault).assertFalse();
      measurement.colorQuality = DataQuality.GOOD;
      measurement.weightQuality = DataQuality.STALE;
      expect(RuleEngine.evaluate(measurement, new RuleSet(), 200).targetExit).assertEqual(ExitId.NONE);
    });

    it('unknown_color_and_invalid_weight_are_blocked', 0, () => {
      expect(RuleEngine.evaluate(reading(CargoColor.UNKNOWN), createDefaultRuleSet(), 200).status)
        .assertEqual(DecisionStatus.BLOCKED);
      const weights: number[] = [-1, 0, 1.1, 20001, Number.NaN, Number.POSITIVE_INFINITY];
      for (let i = 0; i < weights.length; i++) {
        expect(RuleEngine.evaluate(reading(CargoColor.RED, weights[i]), createDefaultRuleSet(), 200).status)
          .assertEqual(DecisionStatus.BLOCKED);
      }
    });

    it('invalid_time_and_future_reading_are_blocked', 0, () => {
      expect(RuleEngine.evaluate(reading(), createDefaultRuleSet(), -1).status).assertEqual(DecisionStatus.BLOCKED);
      expect(RuleEngine.evaluate(reading(), createDefaultRuleSet(), Number.NaN).status).assertEqual(DecisionStatus.BLOCKED);
      expect(RuleEngine.evaluate(reading(), createDefaultRuleSet(), 99).status).assertEqual(DecisionStatus.BLOCKED);
    });

    it('empty_and_excessive_conditions_are_rejected', 0, () => {
      expect(RuleEngine.validate(oneRule([])).isValid).assertFalse();
      const conditions: RuleCondition[] = [];
      for (let i = 0; i < 5; i++) {
        conditions.push(RuleCondition.color(CargoColor.RED));
      }
      expect(RuleEngine.validate(oneRule(conditions)).isValid).assertFalse();
    });

    it('duplicate_ids_and_priorities_are_rejected', 0, () => {
      const ids = createDefaultRuleSet();
      ids.rules[1].id = ids.rules[0].id;
      expect(RuleEngine.validate(ids).isValid).assertFalse();
      const priorities = createDefaultRuleSet();
      priorities.rules[1].priority = 1;
      expect(RuleEngine.validate(priorities).isValid).assertFalse();
      expect(RuleEngine.evaluate(reading(), priorities, 200).targetExit).assertEqual(ExitId.NONE);
    });

    it('invalid_metadata_and_exit_are_rejected', 0, () => {
      const set = createDefaultRuleSet();
      set.version = 0;
      set.rules[0].name = ' ';
      set.rules[0].targetExit = ExitId.NONE;
      set.defaultExit = ExitId.A;
      expect(RuleEngine.validate(set).isValid).assertFalse();
    });

    it('incompatible_color_operator_and_nan_threshold_are_rejected', 0, () => {
      expect(RuleEngine.validate(oneRule([RuleCondition.color(CargoColor.RED, CompareOperator.GT)])).isValid)
        .assertFalse();
      expect(RuleEngine.validate(oneRule([RuleCondition.weight(CompareOperator.EQ, Number.NaN)])).isValid)
        .assertFalse();
    });

    it('contradictory_color_all_is_rejected_but_any_is_valid', 0, () => {
      const conditions = [RuleCondition.color(CargoColor.RED), RuleCondition.color(CargoColor.BLUE)];
      expect(RuleEngine.validate(oneRule(conditions, MatchMode.ALL)).isValid).assertFalse();
      expect(RuleEngine.validate(oneRule(conditions, MatchMode.ANY)).isValid).assertTrue();
    });

    it('empty_integer_interval_is_rejected', 0, () => {
      expect(RuleEngine.validate(oneRule([
        RuleCondition.weight(CompareOperator.GT, 5000), RuleCondition.weight(CompareOperator.LT, 5001)
      ])).isValid).assertFalse();
      expect(RuleEngine.validate(oneRule([
        RuleCondition.weight(CompareOperator.GE, 5000), RuleCondition.weight(CompareOperator.LE, 5000)
      ])).isValid).assertTrue();
    });

    it('not_equal_can_exclude_the_only_possible_weight', 0, () => {
      const set = oneRule([RuleCondition.weight(CompareOperator.LE, 1), RuleCondition.weight(CompareOperator.NE, 1)]);
      expect(RuleEngine.validate(set).isValid).assertFalse();
    });

    it('any_rule_with_one_possible_branch_remains_valid', 0, () => {
      const set = oneRule([RuleCondition.weight(CompareOperator.GT, 20000), RuleCondition.color(CargoColor.RED)],
        MatchMode.ANY);
      expect(RuleEngine.validate(set).isValid).assertTrue();
      expect(RuleEngine.evaluate(reading(), set, 200).targetExit).assertEqual(ExitId.A);
    });

    it('shadowed_rule_produces_warning_without_blocking_save', 0, () => {
      const set = createDefaultRuleSet();
      set.rules[0].priority = 2;
      set.rules[1].priority = 1;
      const result = RuleEngine.validate(set);
      expect(result.isValid).assertTrue();
      expect(result.issues.some((issue: ValidationIssue): boolean => issue.code === 'SHADOWED_RULE')).assertTrue();
    });

    it('decision_snapshot_survives_rule_edits_and_new_version', 0, () => {
      const set = createDefaultRuleSet();
      const old = RuleEngine.evaluate(reading(), set, 200);
      set.version = 2;
      set.rules[0].name = '修改后的规则';
      set.rules[0].conditions[1].weightGrams = 7000;
      expect(old.ruleSetVersion).assertEqual(1);
      expect(old.ruleNameSnapshot).assertEqual('红色重货');
      expect(old.conditionSummary).assertContain('5000g');
      expect(old.targetExit).assertEqual(ExitId.A);
      const next = RuleEngine.evaluate(reading(), set, 300);
      expect(next.ruleSetVersion).assertEqual(2);
      expect(next.targetExit).assertEqual(ExitId.B);
    });
  });
}
