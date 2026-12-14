import 'package:intl/intl.dart';

import '../core/util/dates.dart';
import 'medicine.dart';

/// `enum DocumentCategory` (Models.swift:290-306). Icons come with the Vault screen (S6).
enum DocumentCategory {
  prescription('Prescriptions'),
  labReport('Lab Reports'),
  diagnosticScan('Scans & Imaging'),
  dischargeSummary('Discharge Summaries'),
  vaccineCertificate('Vaccines');

  const DocumentCategory(this.value);

  final String value;

  static DocumentCategory fromValue(Object? v) =>
      DocumentCategory.values.firstWhere(
        (e) => e.value == v,
        orElse: () => DocumentCategory.prescription,
      );
}

/// `struct MedicalDocument` (Models.swift:308-328).
class MedicalDocument {
  MedicalDocument({
    String? id,
    required this.title,
    required this.category,
    required this.doctorOrLabName,
    DateTime? date,
    required this.summary,
    this.patientName = 'Ayush',
    this.patientId,
    List<String>? tags,
    this.isFlaggedForDoctorShift = true,
    Map<String, String>? keyMetrics,
    this.rawClinicalReportText = '',
    this.fileName,
    this.fileSizeString = '',
    this.hasAttachment = false,
  }) : id = id ?? newId(),
       date = date ?? DateTime.now(),
       tags = tags ?? [],
       keyMetrics = keyMetrics ?? {};

  final String id;
  String title;
  DocumentCategory category;
  String doctorOrLabName;
  DateTime date;
  String summary;
  String patientName;
  String? patientId;
  List<String> tags;
  bool isFlaggedForDoctorShift;

  /// Insertion order is kept (Swift dictionaries are unordered; the Vault UI decides order in S6).
  Map<String, String> keyMetrics;
  String rawClinicalReportText;
  String? fileName;
  String fileSizeString;
  bool hasAttachment;

  String get formattedDate => DateFormat('dd MMM yyyy').format(date);

  bool matchesVaultQuery(String query) {
    final text = query.toLowerCase();
    return text.isEmpty ||
        title.toLowerCase().contains(text) ||
        doctorOrLabName.toLowerCase().contains(text) ||
        tags.any((tag) => tag.toLowerCase().contains(text));
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category.value,
    'doctorOrLabName': doctorOrLabName,
    'date': date.toIso8601String(),
    'summary': summary,
    'patientName': patientName,
    if (patientId != null) 'patientId': patientId,
    'tags': tags,
    'isFlaggedForDoctorShift': isFlaggedForDoctorShift,
    'keyMetrics': keyMetrics,
    'rawClinicalReportText': rawClinicalReportText,
    'fileName': fileName,
    'fileSizeString': fileSizeString,
    if (hasAttachment) 'hasAttachment': true,
  };

  factory MedicalDocument.fromJson(Map<String, dynamic> j) => MedicalDocument(
    id: j['id'] as String,
    title: j['title'] as String,
    category: DocumentCategory.fromValue(j['category']),
    doctorOrLabName: j['doctorOrLabName'] as String,
    date: parseDate(j['date']),
    summary: j['summary'] as String,
    patientName: j['patientName'] as String,
    patientId: j['patientId'] as String?,
    tags: (j['tags'] as List).cast<String>(),
    isFlaggedForDoctorShift: j['isFlaggedForDoctorShift'] as bool,
    keyMetrics: (j['keyMetrics'] as Map).cast<String, String>(),
    rawClinicalReportText: j['rawClinicalReportText'] as String,
    fileName: j['fileName'] as String?,
    fileSizeString: j['fileSizeString'] as String,
    hasAttachment: j['hasAttachment'] == true,
  );
}
