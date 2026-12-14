import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/models/insurance_policy.dart';
import 'package:mediroutine/models/welfare.dart';
import 'package:mediroutine/store/seed_insurance.dart';
import 'package:mediroutine/store/govt_health_schemes.dart';
import 'package:mediroutine/store/welfare_seed_data.dart';

void main() {
  test('all source datasets have expected counts and model round trips', () {
    expect(govtHealthSchemes, hasLength(6));
    expect(kSavingsSeed, hasLength(8));
    expect(kMealSeed, hasLength(4));
    for (final scheme in govtHealthSchemes) {
      expect(Uri.parse(scheme.source).host, endsWith('.gov.in'));
      expect(Uri.parse(scheme.portal).host, endsWith('.gov.in'));
    }
    for (final j in kSavingsSeed) {
      final m = MedicinePriceComparison.fromJson(j);
      expect(MedicinePriceComparison.fromJson(m.toJson()).toJson(), m.toJson());
    }
    for (final j in kMealSeed) {
      final m = DietMealPlan.fromJson(j);
      expect(DietMealPlan.fromJson(m.toJson()).toJson(), m.toJson());
    }
  });
  MedicinePriceComparison prices(double b, double g) =>
      MedicinePriceComparison.fromJson({
        ...kSavingsSeed.first,
        'brandedPrice': b,
        'genericPrice': g,
      });
  test('price difference and truncating percentages match Swift, including zero and negative differences', () {
    expect(prices(32, 6.5).savingsAmount, 25.5);
    expect(prices(32, 6.5).savingsPercentage, 79);
    expect(prices(145, 28).savingsAmount, 117);
    expect(prices(145, 28).savingsPercentage, 80);
    expect(prices(0, 0).savingsPercentage, 0);
    expect(prices(100, 100).savingsAmount, 0);
    expect(prices(100, 125).savingsAmount, 0);
    expect(prices(100, 125).savingsPercentage, -25);
  });
  test(
    'annual illustration uses explicit 80 percent assumption at slider bounds',
    () {
      expect(annualSavingsExample(500), 4800);
      expect(annualSavingsExample(2500), 24000);
      expect(annualSavingsExample(10000), 96000);
    },
  );
  test('daysLeft counts complete days and clamps expired dates to zero', () {
    final now = DateTime(2026, 11, 2, 18);
    final p = seedInsurancePolicies(now).first;
    for (final item in [
      (now.subtract(const Duration(days: 1)), 0),
      (now, 0),
      (now.add(const Duration(hours: 23, minutes: 59)), 0),
      (now.add(const Duration(days: 1)), 1),
      (now.add(const Duration(days: 2)), 2),
    ]) {
      p.validTill = item.$1;
      expect(p.daysLeft(now), item.$2);
    }
    p.validTill = DateTime(2028, 3, 1, 18);
    expect(p.daysLeft(DateTime(2028, 2, 28, 18)), 2);
  });
  test('policy round trip preserves all entered fields and dates', () {
    final p = seedInsurancePolicies(DateTime(2026, 11, 2)).first;
    expect(HealthInsurancePolicy.fromJson(p.toJson()).toJson(), p.toJson());
  });
}
