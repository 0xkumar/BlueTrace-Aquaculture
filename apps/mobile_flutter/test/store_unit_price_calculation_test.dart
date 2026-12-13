import 'package:aqualedger_mobile/core/domain/store_purchase_price.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'entered-unit prices multiply quantity and return two decimal places',
    () {
      for (final example in [
        ('4', '200', '800.00'),
        ('1.5', '70', '105.00'),
        ('0.125', '200', '25.00'),
        ('2', '0', '0.00'),
        ('0.001', '0.01', '0.00'),
        ('12', '12.34', '148.08'),
      ]) {
        expect(
          calculatedStorePurchaseTotal(
            quantity: example.$1,
            unitPrice: example.$2,
          ),
          example.$3,
          reason: '${example.$1} units at ${example.$2} rupees per unit',
        );
      }
    },
  );

  test('fractional units use decimal half-up rounding once', () {
    for (final example in [
      ('2.5', '70.01', '175.03'),
      ('0.5', '0.01', '0.01'),
      ('0.499', '0.01', '0.00'),
      ('0.501', '0.01', '0.01'),
      ('3', '0.33', '0.99'),
    ]) {
      expect(
        calculatedStorePurchaseTotal(
          quantity: example.$1,
          unitPrice: example.$2,
        ),
        example.$3,
      );
    }
  });

  test('Feed kilograms divide by package weight before rounding', () {
    for (final example in [
      ('2.5', '1750.05', '25', '175.01'),
      ('75', '1750', '25', '5250.00'),
      ('0.001', '100', '10', '0.01'),
      ('0.001', '5', '1', '0.01'),
      ('0.001', '0', '25', '0.00'),
      ('1', '1', '0.125', '8.00'),
    ]) {
      expect(
        calculatedStorePurchaseTotal(
          quantity: example.$1,
          unitPrice: example.$2,
          divisor: example.$3,
        ),
        example.$4,
      );
    }
  });

  test('equivalent Feed bag and kg inputs give identical totals', () {
    for (final example in [
      ('3', '75', '25', '1750.05'),
      ('1.125', '22.5', '20', '100.02'),
      ('0.001', '0.01', '10', '15'),
    ]) {
      expect(
        calculatedStorePurchaseTotal(
          quantity: example.$1,
          unitPrice: example.$4,
        ),
        calculatedStorePurchaseTotal(
          quantity: example.$2,
          unitPrice: example.$4,
          divisor: example.$3,
        ),
      );
    }
  });

  test('decimal notation accepts whitespace, dot forms and trailing zeros', () {
    expect(
      calculatedStorePurchaseTotal(
        quantity: '  .5000  ',
        unitPrice: ' 001.23000 ',
        divisor: ' 1.00000 ',
      ),
      '0.62',
    );
    expect(
      calculatedStorePurchaseTotal(quantity: '1.', unitPrice: '.5'),
      '0.50',
    );
    expect(
      calculatedStorePurchaseTotal(
        quantity: '0001.23000',
        unitPrice: '0002.00000',
        divisor: '0000.500000',
      ),
      '4.92',
    );
  });

  test('quantity and price accept their maximum permitted values exactly', () {
    expect(
      calculatedStorePurchaseTotal(
        quantity: '999999999.0000',
        unitPrice: '0.01',
      ),
      '9999999.99',
    );
    expect(
      calculatedStorePurchaseTotal(quantity: '1', unitPrice: '999999999999.99'),
      '999999999999.99',
    );
    expect(
      calculatedStorePurchaseTotal(
        quantity: '999999999',
        unitPrice: '999999999999.99',
        divisor: '999999999',
      ),
      '999999999999.99',
    );
  });

  test('large intermediate products retain whole-paise accuracy', () {
    expect(
      calculatedStorePurchaseTotal(
        quantity: '999999999',
        unitPrice: '999999999999.99',
        divisor: '999999999.001',
      ),
      '999999999998.99',
    );
  });

  test('rejects zero, excessive and overprecise quantity', () {
    for (final quantity in [
      '0',
      '.0000',
      '999999999.001',
      '1000000000',
      '0.0001',
      '1.2341',
    ]) {
      expect(
        () => calculatedStorePurchaseTotal(quantity: quantity, unitPrice: '1'),
        throwsFormatException,
        reason: quantity,
      );
    }
  });

  test('rejects excessive and overprecise unit prices', () {
    for (final price in ['1000000000000', '1.001', '0.001', '1.00001']) {
      expect(
        () => calculatedStorePurchaseTotal(quantity: '1', unitPrice: price),
        throwsFormatException,
        reason: price,
      );
    }
  });

  test('rejects zero and overprecise package weights', () {
    for (final divisor in ['0', '.0000', '.0001', '1.2341']) {
      expect(
        () => calculatedStorePurchaseTotal(
          quantity: '1',
          unitPrice: '1',
          divisor: divisor,
        ),
        throwsFormatException,
        reason: divisor,
      );
    }
  });

  test('rejects computed totals beyond the purchase amount limit', () {
    expect(
      () => calculatedStorePurchaseTotal(
        quantity: '1.001',
        unitPrice: '999999999999.99',
      ),
      throwsFormatException,
    );
    expect(
      () => calculatedStorePurchaseTotal(
        quantity: '1',
        unitPrice: '999999999999.99',
        divisor: '.001',
      ),
      throwsFormatException,
    );
  });

  test('rejects malformed, signed, nonfinite and exponent inputs', () {
    for (final value in [
      '',
      ' ',
      '.',
      '-1',
      '+1',
      '1e3',
      'NaN',
      'Infinity',
      '1,000',
      '1 2',
      '1..2',
    ]) {
      expect(
        () => calculatedStorePurchaseTotal(quantity: value, unitPrice: '1'),
        throwsFormatException,
        reason: 'quantity: $value',
      );
      expect(
        () => calculatedStorePurchaseTotal(quantity: '1', unitPrice: value),
        throwsFormatException,
        reason: 'price: $value',
      );
      expect(
        () => calculatedStorePurchaseTotal(
          quantity: '1',
          unitPrice: '1',
          divisor: value,
        ),
        throwsFormatException,
        reason: 'divisor: $value',
      );
    }
  });

  test('saved repeating rates survive rounded quantity corrections', () {
    for (final example in [('2', '0.67'), ('3', '1.00'), ('6', '2.00')]) {
      expect(
        calculatedStorePurchaseTotalAtSavedRate(
          quantity: example.$1,
          unitCost: '0.333333333333',
        ),
        example.$2,
      );
    }
  });

  test('saved rates retain their precision until final half-up rounding', () {
    for (final example in [
      ('2.5', '70.002', '175.01'),
      ('.001', '5', '0.01'),
      ('.001', '4.999999999999', '0.00'),
      ('.001', '5.000000000001', '0.01'),
      ('6', '20.000666666667', '120.00'),
      ('6', '0', '0.00'),
      ('1000000000', '0.0000000010049999', '1.00'),
      ('1', '0.12345678901234567891', '0.12'),
    ]) {
      expect(
        calculatedStorePurchaseTotalAtSavedRate(
          quantity: example.$1,
          unitCost: example.$2,
        ),
        example.$3,
      );
    }
  });

  test('saved rates may exceed invoice limit for a fractional quantity', () {
    expect(
      calculatedStorePurchaseTotalAtSavedRate(
        quantity: '.001',
        unitCost: '999999999999990',
      ),
      '999999999999.99',
    );
    expect(
      () => calculatedStorePurchaseTotalAtSavedRate(
        quantity: '.002',
        unitCost: '999999999999990',
      ),
      throwsFormatException,
    );
  });

  test('saved rate totals allow the database base-stock quantity range', () {
    expect(
      calculatedStorePurchaseTotalAtSavedRate(
        quantity: '24999999975',
        unitCost: '.01',
      ),
      '249999999.75',
    );
    expect(
      calculatedStorePurchaseTotalAtSavedRate(
        quantity: '99999999999.999',
        unitCost: '10',
      ),
      '999999999999.99',
    );
    expect(
      () => calculatedStorePurchaseTotalAtSavedRate(
        quantity: '100000000000',
        unitCost: '0',
      ),
      throwsFormatException,
    );
  });

  test(
    'saved rates accept normalized decimals and reject invalid precision',
    () {
      expect(
        calculatedStorePurchaseTotalAtSavedRate(
          quantity: ' .50000 ',
          unitCost: ' 0001.2300000000000000 ',
        ),
        '0.62',
      );
      for (final unitCost in [
        '',
        '-1',
        'NaN',
        'Infinity',
        '1e-12',
        '0.000000000000000000001',
        '1.000000000000000000001',
      ]) {
        expect(
          () => calculatedStorePurchaseTotalAtSavedRate(
            quantity: '1',
            unitCost: unitCost,
          ),
          throwsFormatException,
          reason: unitCost,
        );
      }
      for (final quantity in ['0', '.0001', '100000000000', 'NaN']) {
        expect(
          () => calculatedStorePurchaseTotalAtSavedRate(
            quantity: quantity,
            unitCost: '1',
          ),
          throwsFormatException,
          reason: quantity,
        );
      }
    },
  );

  test(
    'package conversion rounds the base quantity half up to three places',
    () {
      for (final example in [
        ('0.1', '.125', '0.013'),
        ('.001', '.5', '0.001'),
        ('2', '25', '50.000'),
        ('1.125', '20', '22.500'),
        ('3.', '.5000', '1.500'),
      ]) {
        expect(
          convertedStorePurchaseBaseQuantity(
            quantity: example.$1,
            packageWeight: example.$2,
          ),
          example.$3,
        );
      }
      expect(convertedStorePurchaseBaseQuantity(quantity: '.5'), '0.500');
    },
  );

  test('package conversion retains the allowed converted stock range', () {
    expect(
      convertedStorePurchaseBaseQuantity(
        quantity: '999999999',
        packageWeight: '25',
      ),
      '24999999975.000',
    );
    expect(
      convertedStorePurchaseBaseQuantity(
        quantity: '999999999',
        packageWeight: '100',
      ),
      '99999999900.000',
    );
    expect(
      () => convertedStorePurchaseBaseQuantity(
        quantity: '999999999',
        packageWeight: '100.001',
      ),
      throwsFormatException,
    );
  });

  test('package conversion rejects quantities that would save as zero', () {
    for (final weight in ['.499', '.001']) {
      expect(
        () => convertedStorePurchaseBaseQuantity(
          quantity: '.001',
          packageWeight: weight,
        ),
        throwsFormatException,
      );
    }
  });

  test('package conversion rejects invalid quantities and package weights', () {
    for (final quantity in ['0', '-1', '.0001', '1000000000', '1e3']) {
      expect(
        () => convertedStorePurchaseBaseQuantity(quantity: quantity),
        throwsFormatException,
        reason: quantity,
      );
    }
    for (final weight in ['0', '-1', '.0001', '1000000000', 'NaN', '1e3']) {
      expect(
        () => convertedStorePurchaseBaseQuantity(
          quantity: '1',
          packageWeight: weight,
        ),
        throwsFormatException,
        reason: weight,
      );
    }
  });
}
