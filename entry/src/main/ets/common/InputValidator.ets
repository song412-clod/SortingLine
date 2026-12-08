import { CargoColor } from '../models/Enums';
import { Limits } from './Limits';
import { ValidationResult } from './Validation';

export class WeightParseResult {
  valid: boolean = false;
  grams: number = 0;
  message: string = '';
}

export class InputValidator {
  static isIntegerInRange(value: number, min: number, max: number): boolean {
    return Number.isFinite(value) && Number.isInteger(value) && value >= min && value <= max;
  }

  static isKnownColor(color: CargoColor): boolean {
    return color === CargoColor.RED || color === CargoColor.BLUE || color === CargoColor.YELLOW ||
      color === CargoColor.OTHER;
  }

  static cargo(color: CargoColor, weightGrams: number): ValidationResult {
    const result = new ValidationResult();
    if (!InputValidator.isKnownColor(color)) {
      result.add('INVALID_COLOR', 'color', '请选择有效货物颜色');
    }
    if (!InputValidator.isIntegerInRange(weightGrams, Limits.MIN_WEIGHT_GRAMS, Limits.MAX_WEIGHT_GRAMS)) {
      result.add('INVALID_WEIGHT', 'weightGrams', '重量必须为 1—20000 的整数克');
    }
    return result;
  }

  static weightFromKilograms(text: string): WeightParseResult {
    const result = new WeightParseResult();
    const normalized = text.trim();
    if (!/^\d+(\.\d{1,3})?$/.test(normalized)) {
      result.message = '请输入最多三位小数的正数重量（kg）';
      return result;
    }
    const parts = normalized.split('.');
    const fraction = parts.length === 2 ? parts[1] : '';
    // Convert decimal text to integer grams without floating-point multiplication.
    const grams = Number(parts[0]) * 1000 + Number((fraction + '000').slice(0, 3));
    if (!InputValidator.isIntegerInRange(grams, Limits.MIN_WEIGHT_GRAMS, Limits.MAX_WEIGHT_GRAMS)) {
      result.message = '重量范围为 0.001—20kg';
      return result;
    }
    result.valid = true;
    result.grams = grams;
    return result;
  }
}
