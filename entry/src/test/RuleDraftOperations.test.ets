import { describe, expect, it } from '@ohos/hypium';
import { createDefaultRuleSet } from '../main/ets/services/DefaultRules';
import { RuleEngine } from '../main/ets/services/RuleEngine';
import { CargoMeasurement } from '../main/ets/models/Cargo';
import { CargoColor, DecisionStatus, ExitId } from '../main/ets/models/Enums';
import { RuleDraftOperations } from '../main/ets/services/RuleDraftOperations';

export default function ruleDraftOperationsTest() {
  describe('RuleDraftOperations', () => {
    it('weight_input_ignores_empty_and_whitespace_without_coercing_to_zero', 0, () => {
      expect(RuleDraftOperations.parseWeightInput('')).assertEqual(null);
      expect(RuleDraftOperations.parseWeightInput('   ')).assertEqual(null);
      expect(RuleDraftOperations.parseWeightInput('0')).assertEqual(0);
      expect(RuleDraftOperations.parseWeightInput('5000')).assertEqual(5000);
      expect(RuleDraftOperations.parseWeightInput('1.5')).assertEqual(null);
    });

    it('moving_rule_swaps_array_order_and_keeps_priorities_contiguous', 0, () => {
      const set = createDefaultRuleSet();
      expect(RuleDraftOperations.move(set.rules, 1, -1)).assertTrue();
      expect(set.rules[0].id).assertEqual('red');
      expect(set.rules[1].id).assertEqual('heavy-red');
      for (let i = 0; i < set.rules.length; i++) {
        expect(set.rules[i].priority).assertEqual(i + 1);
      }
      const decision = RuleEngine.evaluate(CargoMeasurement.valid(CargoColor.RED, 6000, 100), set, 200);
      expect(decision.targetExit).assertEqual(ExitId.B);
    });

    it('legacy_array_order_is_normalized_to_stored_priority', 0, () => {
      const set = createDefaultRuleSet();
      const first = set.rules[0];
      set.rules[0] = set.rules[2];
      set.rules[2] = first;
      expect(set.rules[0].priority).assertEqual(3);
      RuleDraftOperations.orderByPriority(set.rules);
      expect(set.rules[0].id).assertEqual('heavy-red');
      expect(set.rules[1].id).assertEqual('red');
      expect(set.rules[2].id).assertEqual('blue');
      for (let i = 0; i < set.rules.length; i++) {
        expect(set.rules[i].priority).assertEqual(i + 1);
      }
    });

    it('moving_down_reorders_and_reassigns_all_priorities', 0, () => {
      const set = createDefaultRuleSet();
      expect(RuleDraftOperations.move(set.rules, 1, 1)).assertTrue();
      expect(set.rules[0].id).assertEqual('heavy-red');
      expect(set.rules[1].id).assertEqual('blue');
      expect(set.rules[2].id).assertEqual('red');
      for (let i = 0; i < set.rules.length; i++) {
        expect(set.rules[i].priority).assertEqual(i + 1);
      }
    });

    it('removing_after_reorder_keeps_remaining_priorities_contiguous', 0, () => {
      const set = createDefaultRuleSet();
      expect(RuleDraftOperations.move(set.rules, 0, 1)).assertTrue();
      expect(RuleDraftOperations.remove(set.rules, 1)).assertTrue();
      expect(set.rules.length).assertEqual(2);
      expect(set.rules[0].id).assertEqual('red');
      expect(set.rules[1].id).assertEqual('blue');
      for (let i = 0; i < set.rules.length; i++) {
        expect(set.rules[i].priority).assertEqual(i + 1);
      }
      expect(RuleDraftOperations.remove(set.rules, 2)).assertFalse();
    });

    it('out_of_range_and_invalid_moves_leave_rules_unchanged', 0, () => {
      const set = createDefaultRuleSet();
      const firstId = set.rules[0].id;
      expect(RuleDraftOperations.move(set.rules, 0, -1)).assertFalse();
      expect(RuleDraftOperations.move(set.rules, set.rules.length - 1, 1)).assertFalse();
      expect(RuleDraftOperations.move(set.rules, 0, 0)).assertFalse();
      expect(RuleDraftOperations.move(set.rules, -1, 1)).assertFalse();
      expect(set.rules[0].id).assertEqual(firstId);
      for (let i = 0; i < set.rules.length; i++) {
        expect(set.rules[i].priority).assertEqual(i + 1);
      }
    });

    it('trial_evaluates_unsaved_draft_without_mutating_rules', 0, () => {
      const set = createDefaultRuleSet();
      set.rules[0].name = '未保存草稿规则';
      const before = JSON.stringify(set);
      const measurement = CargoMeasurement.valid(CargoColor.RED, 6000, 100);
      const result = RuleEngine.evaluate(measurement, set, 200);
      expect(result.status).assertEqual(DecisionStatus.MATCHED);
      expect(result.ruleNameSnapshot).assertEqual('未保存草稿规则');
      expect(result.targetExit).assertEqual(ExitId.A);
      expect(JSON.stringify(set)).assertEqual(before);
    });

    it('trial_reports_default_and_invalid_draft_blocking', 0, () => {
      const set = createDefaultRuleSet();
      const unmatched = RuleEngine.evaluate(CargoMeasurement.valid(CargoColor.OTHER, 1000, 100), set, 200);
      expect(unmatched.status).assertEqual(DecisionStatus.DEFAULT);
      expect(unmatched.targetExit).assertEqual(ExitId.PENDING);
      set.rules[0].priority = 50;
      const blocked = RuleEngine.evaluate(CargoMeasurement.valid(CargoColor.RED, 6000, 100), set, 200);
      expect(blocked.status).assertEqual(DecisionStatus.BLOCKED);
      expect(blocked.targetExit).assertEqual(ExitId.NONE);
    });
  });
}
