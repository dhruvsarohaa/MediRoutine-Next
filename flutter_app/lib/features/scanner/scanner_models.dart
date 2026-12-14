import '../../models/medicine.dart';

/// Reminder hours (24 h clock) of the named dose slots (SamplePrescriptions.swift:9-12).
const kSlotHours = {'morning': 8, 'afternoon': 13, 'evening': 18, 'night': 21};
const kSlotOrder = ['morning', 'afternoon', 'evening', 'night'];

/// One medicine read from a picture by the backend reader (`Backend/vision.py`). Replaces Swift's
/// `ScannedMedicineItem`, which only ever held stored sample data.
class ScannedMedicine {
  ScannedMedicine({
    required this.name,
    this.dosage = '',
    this.form = MedicineForm.tablet,
    this.timing = MealTiming.anytime,
    this.frequencyText = '',
    this.slots = const [],
    this.asNeeded = false,
    this.duration = '',
    this.notes = '',
    this.confidence = 0.5,
    this.needsCheck = false,
    this.checkReason = '',
    bool? selected,
  }) : selected = selected ?? !needsCheck;

  String name;
  String dosage;
  MedicineForm form;
  MealTiming timing;
  String frequencyText;
  List<String> slots;
  bool asNeeded;
  String duration;
  String notes;
  double confidence;

  /// The reader was unsure, or the two readers disagreed. Such a medicine starts **unticked**: the
  /// user must look at the picture and tick it (or edit it) before it can be imported.
  bool needsCheck;
  String checkReason;
  bool selected;

  /// Reminder hours for the slots, in day order.
  List<int> get doseHours => [
    for (final s in kSlotOrder)
      if (slots.contains(s)) kSlotHours[s]!,
  ];

  factory ScannedMedicine.fromJson(Map<String, dynamic> j) {
    var form = MedicineForm.values
        .where((f) => f.value == j['form'])
        .firstOrNull;
    var notes = (j['notes'] as String?)?.trim() ?? '';
    if (form == null) {
      // MediRoutine has no icon/form for ointments, creams etc.; keep the information in the notes.
      form = MedicineForm.tablet;
      final other = (j['form'] as String?) ?? '';
      if (other.isNotEmpty && other != 'other') {
        notes = 'Form: $other. $notes'.trim();
      }
    }
    final timing = MealTiming.values
        .where((t) => t.value == j['timing'])
        .firstOrNull;
    final confidence = ((j['confidence'] as num?) ?? 0.5).toDouble().clamp(
      0.0,
      1.0,
    );
    final checkReason = (j['check_reason'] as String?)?.trim() ?? '';
    final requiresConfidenceReview = (confidence * 100).round() <= 80;
    return ScannedMedicine(
      name: ((j['name'] as String?) ?? '').trim().isEmpty
          ? '[illegible]'
          : (j['name'] as String).trim(),
      dosage: (j['dosage'] as String?)?.trim() ?? '',
      form: form,
      timing: timing ?? MealTiming.anytime,
      frequencyText: (j['frequency_text'] as String?)?.trim() ?? '',
      slots: [
        for (final s in (j['slots'] as List? ?? const []))
          if (kSlotHours.containsKey(s)) s as String,
      ],
      asNeeded: j['as_needed'] as bool? ?? false,
      duration: (j['duration'] as String?)?.trim() ?? '',
      notes: notes,
      confidence: confidence,
      needsCheck:
          requiresConfidenceReview || (j['needs_check'] as bool? ?? false),
      checkReason: requiresConfidenceReview && checkReason.isEmpty
          ? 'Check the medicine and schedule against the prescription.'
          : checkReason,
    );
  }
}

/// Response of `POST /ai/prescription` (Backend/vision.py `PrescriptionResponse`).
class PrescriptionScan {
  PrescriptionScan({
    required this.isPrescription,
    required this.legibility,
    required this.doctorName,
    required this.clinic,
    required this.date,
    required this.patientName,
    required this.diagnosis,
    required this.vitals,
    required this.advice,
    required this.transcript,
    required this.medicines,
    required this.warnings,
    required this.method,
  });

  final bool isPrescription;
  final String legibility; // clear | partly_unclear | poor
  final String doctorName;
  final String clinic;
  final String date;
  final String patientName;
  final String diagnosis;
  final String vitals;
  final String advice;
  final String transcript;
  final List<ScannedMedicine> medicines;
  final List<String> warnings;
  final String method;

  factory PrescriptionScan.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] as String?)?.trim() ?? '';
    return PrescriptionScan(
      isPrescription: j['is_prescription'] as bool? ?? true,
      legibility: s('legibility'),
      doctorName: s('doctor_name'),
      clinic: s('clinic'),
      date: s('date'),
      patientName: s('patient_name'),
      diagnosis: s('diagnosis'),
      vitals: s('vitals'),
      advice: s('advice'),
      transcript: s('transcript'),
      medicines: [
        for (final m in (j['medicines'] as List? ?? const []))
          ScannedMedicine.fromJson(m as Map<String, dynamic>),
      ],
      warnings: [for (final w in (j['warnings'] as List? ?? const [])) '$w'],
      method: s('method'),
    );
  }
}
