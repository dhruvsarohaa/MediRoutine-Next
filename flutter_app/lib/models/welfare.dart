import 'dart:math';

import 'medicine.dart';

class GovtHealthScheme {
  const GovtHealthScheme({
    required this.name,
    required this.acronym,
    required this.ministry,
    required this.coverageAmount,
    required this.category,
    required this.summary,
    required this.eligibility,
    required this.benefits,
    required this.source,
    required this.portal,
    required this.portalLabel,
    required this.badgeColorHex,
    required this.searchTerms,
    this.hospitals,
    this.helpline,
  });

  final String name, acronym, ministry, coverageAmount, category, summary;
  final String eligibility,
      source,
      portal,
      portalLabel,
      badgeColorHex,
      searchTerms;
  final List<String> benefits;
  final String? hospitals, helpline;
}

/// MedicinePriceComparison, Models.swift:550-570. Example arithmetic, not a quote.
class MedicinePriceComparison {
  MedicinePriceComparison.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String? ?? newId(),
      brandedName = j['brandedName'] as String,
      genericName = j['genericName'] as String,
      manufacturer = j['manufacturer'] as String,
      brandedPrice = (j['brandedPrice'] as num).toDouble(),
      genericPrice = (j['genericPrice'] as num).toDouble(),
      packageSize = j['packageSize'] as String,
      dosageForm = j['dosageForm'] as String,
      janAushadhiAvailable = j['janAushadhiAvailable'] as bool,
      savingsTip = j['savingsTip'] as String;
  final String id,
      brandedName,
      genericName,
      manufacturer,
      packageSize,
      dosageForm,
      savingsTip;
  final double brandedPrice, genericPrice;
  final bool janAushadhiAvailable;
  double get savingsAmount => max(brandedPrice - genericPrice, 0);
  int get savingsPercentage => brandedPrice > 0
      ? (((brandedPrice - genericPrice) / brandedPrice) * 100).truncate()
      : 0;
  Map<String, dynamic> toJson() => {
    'id': id,
    'brandedName': brandedName,
    'genericName': genericName,
    'manufacturer': manufacturer,
    'brandedPrice': brandedPrice,
    'genericPrice': genericPrice,
    'packageSize': packageSize,
    'dosageForm': dosageForm,
    'janAushadhiAvailable': janAushadhiAvailable,
    'savingsTip': savingsTip,
  };
}

/// MedicineSavingsGuideView.swift:23-26: an explicit 80% simulation assumption.
double annualSavingsExample(double monthlySpend) => monthlySpend * 12 * .80;

/// DietMealPlan, Models.swift:573-588. Source-app examples needing medical review.
class DietMealPlan {
  DietMealPlan.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String? ?? newId(),
      mealTime = j['mealTime'] as String,
      optimalTime = j['optimalTime'] as String,
      title = j['title'] as String,
      calories = j['calories'] as int,
      glycemicIndex = j['glycemicIndex'] as String,
      recommendedFoods = List<String>.from(j['recommendedFoods'] as List),
      medicinesToTakeWith = List<String>.from(j['medicinesToTakeWith'] as List),
      foodsToAvoid = List<String>.from(j['foodsToAvoid'] as List),
      hydrationTargetML = j['hydrationTargetML'] as int,
      clinicalBenefit = j['clinicalBenefit'] as String,
      iconName = j['iconName'] as String,
      accentColorHex = j['accentColorHex'] as String;
  final String id,
      mealTime,
      optimalTime,
      title,
      glycemicIndex,
      clinicalBenefit,
      iconName,
      accentColorHex;
  final int calories, hydrationTargetML;
  final List<String> recommendedFoods, medicinesToTakeWith, foodsToAvoid;
  Map<String, dynamic> toJson() => {
    'id': id,
    'mealTime': mealTime,
    'optimalTime': optimalTime,
    'title': title,
    'calories': calories,
    'glycemicIndex': glycemicIndex,
    'recommendedFoods': recommendedFoods,
    'medicinesToTakeWith': medicinesToTakeWith,
    'foodsToAvoid': foodsToAvoid,
    'hydrationTargetML': hydrationTargetML,
    'clinicalBenefit': clinicalBenefit,
    'iconName': iconName,
    'accentColorHex': accentColorHex,
  };
}
