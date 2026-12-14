import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:mediroutine/store/seed_insurance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'policy insertion and notification persist; emptied vault is not reseeded',
    () async {
      final now = DateTime(2026, 11, 2);
      SharedPreferences.setMockInitialValues({
        AppStore.kInsurancePolicies: jsonEncode(seedInsurancePolicies(now)),
      });
      final prefs = await SharedPreferences.getInstance();
      final s = AppStore(prefs, clock: () => now)..load();
      expect(s.insurancePolicies, isEmpty);
      final p = seedInsurancePolicies(now).first..policyNumber = 'OWNER-POLICY';
      final unread = s.unreadNotificationsCount;
      s.addInsurancePolicy(p);
      expect(s.insurancePolicies.first.id, p.id);
      expect(s.unreadNotificationsCount, unread + 1);
      expect(s.notifications.first.title, 'Insurance Policy Added');
      expect(s.notifications.first.message, contains('saved on this device'));
      expect(s.notifications.first.timestamp, now);
      final reopened = AppStore(prefs, clock: () => now)..load();
      expect(reopened.insurancePolicies.first.id, p.id);
      expect(reopened.notifications.first.title, 'Insurance Policy Added');
      for (final policy in [...reopened.insurancePolicies]) {
        reopened.deleteInsurancePolicy(policy.id);
      }
      expect((AppStore(prefs)..load()).insurancePolicies, isEmpty);
    },
  );
}
