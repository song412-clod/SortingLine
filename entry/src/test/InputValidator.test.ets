import { describe, expect, it } from '@ohos/hypium';
import { InputValidator } from '../main/ets/common/InputValidator';
import { CargoColor } from '../main/ets/models/Enums';

export default function inputValidatorTest() {
  describe('InputValidator', () => {
    it('decimal_kg_is_converted_to_exact_integer_grams', 0, () => {
      expect(InputValidator.weightFromKilograms('1.005').grams).assertEqual(1005);
      expect(InputValidator.weightFromKilograms('0.029').grams).assertEqual(29);
      expect(InputValidator.weightFromKilograms(' 5.001 ').grams).assertEqual(5001);
    });

    it('minimum_and_maximum_cargo_weight_are_valid', 0, () => {
      expect(InputValidator.weightFromKilograms('0.001').valid).assertTrue();
      expect(InputValidator.weightFromKilograms('20.000').valid).assertTrue();
      expect(InputValidator.cargo(CargoColor.RED, 1).isValid).assertTrue();
      expect(InputValidator.cargo(CargoColor.OTHER, 20000).isValid).assertTrue();
    });

    it('invalid_number_formats_and_out_of_range_values_are_rejected', 0, () => {
      const invalid: string[] = ['', ' ', '-1', '0', '0.000', '0.0001', '1.0001', '20.001',
        '1e2', 'Infinity', 'NaN', '1,2', '1kg', '99999999999999999999999999999999999999999'];
      for (let i = 0; i < invalid.length; i++) {
        expect(InputValidator.weightFromKilograms(invalid[i]).valid).assertFalse();
      }
    });

    it('unknown_color_and_non_integer_grams_are_rejected', 0, () => {
      expect(InputValidator.cargo(CargoColor.UNKNOWN, 1000).isValid).assertFalse();
      expect(InputValidator.cargo(CargoColor.RED, 1000.5).isValid).assertFalse();
      expect(InputValidator.cargo(CargoColor.RED, Number.NaN).isValid).assertFalse();
    });
  });
}
