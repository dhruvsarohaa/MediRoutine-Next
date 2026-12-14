import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/util/dates.dart';
import 'package:mediroutine/models/app_notification.dart';
import 'package:mediroutine/models/family_member.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/models/scheduled_dose.dart';

void main() {
  final now = DateTime(2026, 10, 27, 14, 7);

  group('addMonths (Calendar .month semantics)', () {
    test('clamps to the end of a shorter month', () {
      expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(addMonths(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
    });
    test('crosses years both ways', () {
      expect(addMonths(DateTime(2026, 10, 27), 14), DateTime(2027, 12, 27));
      expect(addMonths(DateTime(2026, 3, 15), -3), DateTime(2025, 12, 15));
    });
  });

  group('Medicine (Models.swift:103-135)', () {
    Medicine med({
      int stock = 30,
      int threshold = 5,
      required DateTime expiry,
    }) => Medicine(
      name: 'X',
      dosage: '1 mg',
      stockCount: stock,
      refillThreshold: threshold,
      expiryDate: expiry,
    );

    test('isLowStock is stock <= threshold', () {
      expect(med(stock: 5, threshold: 5, expiry: now).isLowStock, isTrue);
      expect(med(stock: 6, threshold: 5, expiry: now).isLowStock, isFalse);
    });

    test('expiry boundaries 0 / 7 / 30 days', () {
      final at = DateTime(2026, 10, 27, 23, 59); // time of day must not matter
      expect(
        med(expiry: DateTime(2026, 10, 27, 0, 1)).expiryStatusString(at),
        'Expired 0 days ago',
      );
      expect(
        med(expiry: DateTime(2026, 10, 20)).expiryStatusString(now),
        'Expired 7 days ago',
      );
      expect(
        med(expiry: DateTime(2026, 10, 28)).expiryStatusString(now),
        'Expires in 1 days!',
      );
      expect(
        med(expiry: DateTime(2026, 11, 3)).expiryStatusString(now),
        'Expires in 7 days!',
      );
      expect(
        med(expiry: DateTime(2026, 11, 4)).expiryStatusString(now),
        'Expires in 8 days',
      );
      expect(
        med(expiry: DateTime(2026, 11, 26)).expiryStatusString(now),
        'Expires in 30 days',
      );
      expect(
        med(expiry: DateTime(2026, 11, 27)).expiryStatusString(now),
        'Exp: Nov 2026',
      );
    });

    test('isExpiringSoon is 1..30 days, isExpired is <= 0', () {
      expect(med(expiry: DateTime(2026, 10, 27)).isExpired(now), isTrue);
      expect(med(expiry: DateTime(2026, 10, 27)).isExpiringSoon(now), isFalse);
      expect(med(expiry: DateTime(2026, 10, 28)).isExpiringSoon(now), isTrue);
      expect(med(expiry: DateTime(2026, 11, 26)).isExpiringSoon(now), isTrue);
      expect(med(expiry: DateTime(2026, 11, 27)).isExpiringSoon(now), isFalse);
    });

    test('doseDescription and JSON round trip', () {
      final m = Medicine(
        name: 'Vitamin D3',
        dosage: '1000 IU',
        form: MedicineForm.capsule,
        expiryDate: now,
      );
      expect(m.doseDescription, '1 capsule • After food');
      final back = Medicine.fromJson(m.toJson());
      expect(back.toJson(), m.toJson());
    });
  });

  group('ScheduledDose (Models.swift:150-162)', () {
    ScheduledDose dose(String desc) => ScheduledDose(
      medicineId: 'm',
      medicineName: 'n',
      doseDescription: desc,
      scheduledTime: DateTime(2026, 1, 1, 8),
    );

    test('quantityPerDose parses the first token, else fallback', () {
      expect(dose('2 tablet • After food').quantityPerDose(), 2);
      expect(dose('tablet • After food').quantityPerDose(fallback: 3), 3);
      expect(dose('').quantityPerDose(), 1);
    });

    test('timeString is hh:mm a', () {
      expect(dose('1').timeString, '08:00 AM');
      final evening = ScheduledDose(
        medicineId: 'm',
        medicineName: 'n',
        doseDescription: '1',
        scheduledTime: DateTime(2026, 1, 1, 21, 30),
      );
      expect(evening.timeString, '09:30 PM');
    });
  });

  test('AppNotification.timeAgoString thresholds', () {
    AppNotification at(int secondsAgo) => AppNotification(
      title: 't',
      message: 'm',
      type: NotificationType.lowStock,
      timestamp: now.subtract(Duration(seconds: secondsAgo)),
    );
    expect(at(59).timeAgoString(now), 'Just now');
    expect(at(1800).timeAgoString(now), '30m ago');
    expect(at(7200).timeAgoString(now), '2h ago');
    expect(at(86400 * 3).timeAgoString(now), '3d ago');
  });

  test('DayDoseStat.adherencePercentage is 100 when total is 0', () {
    expect(
      DayDoseStat(
        dayShort: 'Mon',
        takenCount: 0,
        totalCount: 0,
      ).adherencePercentage,
      100,
    );
    expect(
      DayDoseStat(
        dayShort: 'Mon',
        takenCount: 2,
        totalCount: 3,
      ).adherencePercentage,
      closeTo(66.67, 0.01),
    );
  });
}
