import 'app_store.dart';

/// Cheap "did anything this screen shows change?" fingerprints.
///
/// `AppStore` mutates its lists in place and calls `notifyListeners()`, so `context.select` on the
/// list itself would never see a change. A screen instead subscribes to one of these integers
/// (`context.select<AppStore, int>((s) => s.homeSignature)`) and reads the data with
/// `context.read`. The screen rebuilds only when its own signature changes, not when an unrelated part
/// of the store changes (a vital, a reminder status, a voice answer...). Each signature must include
/// **every store value that screen reads while building**; `test/store/signatures_test.dart` changes
/// each of them and checks the signature moves.
extension AppStoreSignatures on AppStore {
  /// Doses and medicines (the Schedule data every dose row shows).
  int get scheduleSignature => Object.hashAll([
    for (final d in scheduledDoseSlots)
      Object.hash(
        d.id,
        d.medicineId,
        d.medicineName,
        d.doseDescription,
        d.scheduledTime.millisecondsSinceEpoch,
        d.isTaken,
        d.takenAt?.millisecondsSinceEpoch,
        d.recurrence,
        d.assignedMemberName,
        d.assignedMemberId,
      ),
    for (final m in medicines)
      Object.hash(
        m.id,
        m.name,
        m.dosage,
        m.form,
        m.quantityPerDose,
        m.timing,
        m.assignedMemberName,
        m.assignedMemberId,
        m.stockCount,
        m.refillThreshold,
        m.colorHex,
        m.expiryDate.millisecondsSinceEpoch,
        m.batchNumber,
      ),
  ]);

  /// The current day and hour: greetings and "expires in N days" follow the clock.
  int get _clockSignature =>
      Object.hash(now.year, now.month, now.day, now.hour);

  int get _familyNamesSignature => Object.hashAll([
    for (final f in familyMembers)
      Object.hash(f.id, f.name, f.relation, f.age, f.phoneNumber),
  ]);

  /// Everything `HomeScreen` reads while building.
  int get homeSignature => Object.hash(
    scheduleSignature,
    currentLanguage,
    userName,
    thisPhoneProfile?.id,
    _familyNamesSignature,
    unreadNotificationsCount,
    medicalDocuments.length,
    familyMembers.length,
    insurancePolicies.length,
    _clockSignature,
  );

  /// Everything `ScheduleScreen` reads while building.
  int get scheduleScreenSignature => Object.hash(
    scheduleSignature,
    currentLanguage,
    _familyNamesSignature,
    Object.hashAll(familyMembers.map(memberPickerLabel)),
    Object.hashAll(familyMembers.map((member) => member.photo)),
    _clockSignature,
  );

  /// Everything `VaultScreen` reads while building (the documents).
  int get vaultSignature => Object.hashAll([
    for (final d in medicalDocuments)
      Object.hash(
        d.id,
        d.title,
        d.category,
        d.doctorOrLabName,
        d.date.millisecondsSinceEpoch,
        d.summary,
        d.patientName,
        d.patientId,
        Object.hashAll(d.tags),
        Object.hashAll(
          d.keyMetrics.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        d.isFlaggedForDoctorShift,
        d.rawClinicalReportText,
        d.fileName,
        d.fileSizeString,
        d.hasAttachment,
      ),
  ]);
}
