import { SortingRule } from '../models/SortingRule';

export class RuleDraftOperations {
  static orderByPriority(rules: SortingRule[]): void {
    rules.sort((left: SortingRule, right: SortingRule): number => left.priority - right.priority);
  }

  static parseWeightInput(value: string): number | null {
    if (value.trim().length === 0) { return null; }
    const grams = Number(value);
    return Number.isInteger(grams) ? grams : null;
  }

  // Reorder the displayed array and restore the invariant priority === index + 1.
  static move(rules: SortingRule[], index: number, delta: number): boolean {
    const target = index + delta;
    if (!Number.isInteger(index) || !Number.isInteger(delta) || Math.abs(delta) !== 1 ||
      index < 0 || index >= rules.length || target < 0 || target >= rules.length) {
      return false;
    }
    const current = rules[index];
    rules[index] = rules[target];
    rules[target] = current;
    for (let i = 0; i < rules.length; i++) {
      rules[i].priority = i + 1;
    }
    return true;
  }

  static remove(rules: SortingRule[], index: number): boolean {
    if (!Number.isInteger(index) || index < 0 || index >= rules.length) { return false; }
    rules.splice(index, 1);
    for (let i = 0; i < rules.length; i++) {
      rules[i].priority = i + 1;
    }
    return true;
  }
}
