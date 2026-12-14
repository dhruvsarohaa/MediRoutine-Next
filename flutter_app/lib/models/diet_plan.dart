import 'medicine.dart' show newId;

/// One meal of a diet plan. Calories and protein are the assistant's estimates.
class PlanMeal {
  PlanMeal({
    required this.name,
    required this.time,
    required this.items,
    this.kcal,
    this.proteinG,
  });

  /// "Breakfast", "Lunch", "Evening snack", "Dinner"...
  final String name;

  /// As shown, e.g. "08:30 AM".
  final String time;
  final List<String> items;
  final int? kcal;
  final int? proteinG;

  Map<String, dynamic> toJson() => {
    'name': name,
    'time': time,
    'items': items,
    'kcal': kcal,
    'proteinG': proteinG,
  };

  factory PlanMeal.fromJson(Map<String, dynamic> j) => PlanMeal(
    name: '${j['name'] ?? 'Meal'}',
    time: '${j['time'] ?? ''}',
    items: [for (final i in (j['items'] as List?) ?? const []) '$i'],
    kcal: (j['kcal'] as num?)?.toInt(),
    proteinG: (j['proteinG'] as num?)?.toInt(),
  );
}

/// A diet plan: a person's own (made with Ask Voice from their answers) or the editable sample.
/// General guidance only; never medicines or supplement doses (medical review).
class PersonalDietPlan {
  PersonalDietPlan({
    String? id,
    required this.title,
    required this.memberName,
    required this.meals,
    this.goal = '',
    this.dietType = '',
    this.cuisine = '',
    this.likes = const [],
    this.dislikes = const [],
    this.allergies = const [],
    this.notes = '',
    this.isSample = false,
    DateTime? updatedAt,
  }) : id = id ?? newId(),
       updatedAt = updatedAt ?? DateTime.now();

  static const sampleId = 'sample-diet-plan';
  static const safetyNote =
      'General guidance, not medical advice. Calories and protein are estimates. Check with your '
      'doctor or a dietitian, especially for diabetes, kidney, heart or liver conditions and in pregnancy.';

  final String id;
  final String title;

  /// Whose plan it is ('' for the sample).
  final String memberName;
  final String goal;

  /// "vegetarian", "eggetarian", "non-vegetarian"...
  final String dietType;
  final String cuisine;
  final List<String> likes;
  final List<String> dislikes;
  final List<String> allergies;
  final String notes;
  final List<PlanMeal> meals;
  final bool isSample;
  final DateTime updatedAt;

  int? get totalKcal => _sum((m) => m.kcal);
  int? get totalProteinG => _sum((m) => m.proteinG);

  int? _sum(int? Function(PlanMeal) f) {
    final values = [for (final m in meals) f(m)].whereType<int>().toList();
    return values.isEmpty ? null : values.reduce((a, b) => a + b);
  }

  PersonalDietPlan copyWith({
    List<PlanMeal>? meals,
    String? title,
    String? notes,
  }) => PersonalDietPlan(
    id: id,
    title: title ?? this.title,
    memberName: memberName,
    meals: meals ?? this.meals,
    goal: goal,
    dietType: dietType,
    cuisine: cuisine,
    likes: likes,
    dislikes: dislikes,
    allergies: allergies,
    notes: notes ?? this.notes,
    isSample: isSample,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'memberName': memberName,
    'goal': goal,
    'dietType': dietType,
    'cuisine': cuisine,
    'likes': likes,
    'dislikes': dislikes,
    'allergies': allergies,
    'notes': notes,
    'isSample': isSample,
    'updatedAt': updatedAt.toIso8601String(),
    'meals': [for (final m in meals) m.toJson()],
  };

  factory PersonalDietPlan.fromJson(Map<String, dynamic> j) => PersonalDietPlan(
    id: j['id'] as String?,
    title: '${j['title'] ?? 'Diet plan'}',
    memberName: '${j['memberName'] ?? ''}',
    goal: '${j['goal'] ?? ''}',
    dietType: '${j['dietType'] ?? ''}',
    cuisine: '${j['cuisine'] ?? ''}',
    likes: _strings(j['likes']),
    dislikes: _strings(j['dislikes']),
    allergies: _strings(j['allergies']),
    notes: '${j['notes'] ?? ''}',
    isSample: j['isSample'] == true,
    updatedAt: DateTime.tryParse('${j['updatedAt']}'),
    meals: [
      for (final m in (j['meals'] as List?) ?? const [])
        if (m is Map) PlanMeal.fromJson(m.cast<String, dynamic>()),
    ],
  );

  static List<String> _strings(Object? v) => [
    for (final s in (v as List?) ?? const []) '$s',
  ];
}
