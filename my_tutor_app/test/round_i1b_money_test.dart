import 'package:flutter_test/flutter_test.dart';
import 'package:my_tutor_app/widgets/common.dart';

void main() {
  group('Round I1b finding 3: one rounding for pounds everywhere', () {
    setUp(() {
      Money.sypPerUsd = 150;
      Money.showSyp = true;
      Money.arabic = false;
    });
    tearDown(() => Money.sypPerUsd = 0);

    test('24.33 \$ = 3,649.5 pounds shows 3,650 whatever the float noise', () {
      expect(sypOf(24.33), 3650);
      expect(sypOf(24.330000000000002), 3650);
      expect(sypOf(24.329999999999998), 3650);
      expect(sypOf(16 + 8.33), 3650);
      expect(moneyMain(24.33), '3,650 SYP');
    });
    test('negative amounts round the same way', () {
      expect(sypOf(-24.33), -3650);
      expect(moneyMain(-24.33), '-3,650 SYP');
    });
    test('the amount a user types back is the same number', () {
      expect(fromUsd(24.33), 3650);
      expect(fromUsd(16), 2400);
    });
    test('the dashboard uses the same rule (money.js usdToSyp)', () {
      // kept in step by tests/admin_dashboard.test.mjs: 24.33 × 150 → 3,650 there too
      expect(sypOf(0.01), 2); // 1.5 → 2
    });
  });
}
