import '../core/util/dates.dart';
import 'medicine.dart';

/// `struct VoiceHealthInteraction` (Models.swift:590-598), plus [isSample]: the three seeded
/// conversations are canned text, not AI output, and the screen says so.
class VoiceHealthInteraction {
  VoiceHealthInteraction({
    String? id,
    required this.userQuestion,
    required this.spokenAnswer,
    DateTime? timestamp,
    required this.category,
    this.isEmergencyWarning = false,
    this.actionSuggestion,
    this.isSample = false,
  }) : id = id ?? newId(),
       timestamp = timestamp ?? DateTime.now();

  final String id;
  final String userQuestion;
  final String spokenAnswer;
  final DateTime timestamp;
  final String category;
  final bool isEmergencyWarning;
  final String? actionSuggestion;
  final bool isSample;

  Map<String, dynamic> toJson() => {
    'id': id,
    'userQuestion': userQuestion,
    'spokenAnswer': spokenAnswer,
    'timestamp': timestamp.toIso8601String(),
    'category': category,
    'isEmergencyWarning': isEmergencyWarning,
    'actionSuggestion': actionSuggestion,
    'isSample': isSample,
  };

  factory VoiceHealthInteraction.fromJson(Map<String, dynamic> j) =>
      VoiceHealthInteraction(
        id: j['id'] as String,
        userQuestion: j['userQuestion'] as String,
        spokenAnswer: j['spokenAnswer'] as String,
        timestamp: parseDate(j['timestamp']),
        category: j['category'] as String,
        isEmergencyWarning: j['isEmergencyWarning'] as bool? ?? false,
        actionSuggestion: j['actionSuggestion'] as String?,
        isSample: j['isSample'] as bool? ?? false,
      );
}

/// Seed conversations (DataStore.swift:1817-1846). ⚕️ These are canned medical statements shown in
/// the Swift app as if the assistant had said them; here they are marked as samples.
List<VoiceHealthInteraction> seedVoiceInteractions(DateTime now) => [
  VoiceHealthInteraction(
    userQuestion: 'Can I take Paracetamol with Metformin?',
    spokenAnswer: 'Yes, standard Paracetamol and Metformin do not have direct severe drug-drug interactions. Ensure you stay well-hydrated and take Metformin with or immediately after food to avoid stomach upset.',
    timestamp: now.subtract(const Duration(seconds: 3600)),
    category: 'Drug Interaction',
    actionSuggestion: 'Take Metformin with food',
    isSample: true,
  ),
  VoiceHealthInteraction(
    userQuestion:
        'Are Jan Aushadhi generic medicines as effective as branded ones?',
    spokenAnswer: 'Yes! Pradhan Mantri Jan Aushadhi generic medicines undergo strict NABL-accredited laboratory testing and contain identical active pharmaceutical ingredients (API) with matching bioavailability and bioequivalence.',
    timestamp: now.subtract(const Duration(seconds: 10800)),
    category: 'Cost Saving',
    actionSuggestion: 'View Generic Price Comparison',
    isSample: true,
  ),
  VoiceHealthInteraction(
    userQuestion: 'What should I do if I missed my morning BP dose?',
    spokenAnswer: 'If remembered within 4-6 hours, take your Telmisartan immediately. If it is already close to your next scheduled dose, skip the missed tablet and resume normal schedule. Never double up on BP pills.',
    timestamp: now.subtract(const Duration(seconds: 86400)),
    category: 'Missed Dose',
    actionSuggestion: "Log pill status in Today's Schedule",
    isSample: true,
  ),
];
