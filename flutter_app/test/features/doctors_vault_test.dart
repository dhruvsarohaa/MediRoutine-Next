import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/features/doctors/book_doctor_sheet.dart';
import 'package:mediroutine/features/doctors/clinic_booking_sheet.dart';
import 'package:mediroutine/features/doctors/doctor_directory_api.dart';
import 'package:mediroutine/features/doctors/doctors_screen.dart';
import 'package:mediroutine/core/widgets/sheet_scaffold.dart';
import 'package:mediroutine/features/vault/vault_screen.dart';
import 'package:mediroutine/features/vault/vault_sheets.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/app_notification.dart';
import 'package:mediroutine/models/clinic_booking.dart';
import 'package:mediroutine/models/medical_document.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:mediroutine/store/seed_documents.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_sync.dart';
import 'voice_agent_test.dart' show answer, calls;

void main() {
  late AppStore store;

  Future<void> pumpApp(
    WidgetTester tester, {
    int tab = 2,
    bool fixture = false,
    ApiClient? api,
    void Function(AppStore)? prepare,
  }) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    if (fixture) store.medicalDocuments = seedMedicalDocuments(store.now);
    prepare?.call(store);
    final launch = LaunchOptions(noSplash: true, tab: tab);
    launch.applyTo(store);
    tester.view.physicalSize = const Size(390 * 3, 2800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediRoutineApp(
        store: store,
        api: api ?? ApiClient(baseUrl: 'http://localhost:8000'),
        launch: launch,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(Key(key));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  group('Doctors', () {
    testWidgets(
      'opens Find Doctors with live search and no sample doctor cards',
      (tester) async {
        await pumpApp(tester);
        expect(find.text('Doctor Consultations'), findsOneWidget);
        expect(find.text('Find nearby doctors and clinics'), findsOneWidget);
        expect(find.text('Bookings (0)'), findsOneWidget);
        expect(find.text('Vault (0)'), findsOneWidget);
        expect(find.text('Dr. Rajesh K. Sharma'), findsNothing);
        expect(find.byKey(const Key('doctors-use-location')), findsOneWidget);
        expect(find.byKey(const Key('doctors-area')), findsOneWidget);
      },
    );

    testWidgets(
      'Bookings hides demo passes and saves only a confirmed clinic time',
      (tester) async {
        const dialer = MethodChannel('mediroutine/clinic_dialer');
        String? dialed;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(dialer, (call) async {
          expect(call.method, 'dial');
          dialed = call.arguments as String;
          return true;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(dialer, null));
        await pumpApp(tester);
        await tapKey(tester, 'doctors-tab-bookings');
        expect(find.text('No clinic appointments'), findsOneWidget);
        expect(find.text('TOKEN-#CARD-04'), findsNothing);
        final profile = DoctorProfile.fromJson({
          'placeId': 'osm_test',
          'name': 'Test Doctor',
          'source': 'openstreetmap',
          'appointmentContacts': [
            {
              'id': 'invalid',
              'clinicName': 'Other site',
              'address': '',
              'phone': '*123#',
              'source': 'Fixture',
            },
            {
              'id': 'testclinic',
              'clinicName': 'Test Clinic',
              'address': 'Test address',
              'phone': '+911205550100',
              'source': 'Fixture',
            },
          ],
        });
        expect(profile.appointmentContacts, hasLength(1));
        showIosSheet<bool>(
          tester.element(find.byType(DoctorsScreen)),
          (_) => ClinicBookingSheet(profile: profile),
        );
        await tester.pumpAndSettle();
        await tapKey(tester, 'clinic-booking-dial');
        expect(dialed, '+911205550100');
        expect(store.clinicBookings, isEmpty);
        await tapKey(tester, 'clinic-booking-date');
        await tester.tap(find.text('28').last);
        await tester.tap(find.text('OK').last);
        await tester.pumpAndSettle();
        await tapKey(tester, 'clinic-booking-time');
        await tester.tap(find.text('OK').last);
        await tester.pumpAndSettle();
        final save = find.byKey(const Key('clinic-booking-save'));
        expect(tester.widget<FilledButton>(save).onPressed, isNull);
        await tapKey(tester, 'clinic-booking-confirmed');
        await tapKey(tester, 'clinic-booking-save');
        expect(store.clinicBookings.single.startsAt.day, 28);
        expect(store.clinicBookings.single.clinicName, 'Test Clinic');
        expect(find.text('Bookings (1)'), findsOneWidget);
        expect(find.text('Test Clinic'), findsOneWidget);
        expect(find.text('Saved on this phone'), findsOneWidget);
      },
      variant: const TargetPlatformVariant({TargetPlatform.android}),
    );

    testWidgets('Vault pill switches to tab 3', (tester) async {
      await pumpApp(tester);
      await tapKey(tester, 'doctors-tab-vault');
      expect(store.selectedTab, 3);
    });

    testWidgets(
      'Booking filter distinguishes two patients with the same name',
      (tester) async {
        late String firstLabel;
        late String secondLabel;
        await pumpApp(
          tester,
          prepare: (store) {
            final first = store.familyMembers.first;
            final second = store.familyMembers[1]..name = first.name;
            firstLabel = store.memberPickerLabel(first);
            secondLabel = store.memberPickerLabel(second);
            expect(firstLabel, isNot(secondLabel));
            for (final (index, patient) in [first, second].indexed) {
              store.saveClinicBooking(
                ClinicBooking.confirmed(
                  placeId: 'osm_test',
                  contactId: 'testclinic',
                  patientId: patient.id,
                  startsAt: DateTime(2026, 10, 28, 11 + index),
                  doctorName: 'Clinic test doctor',
                  clinicName: '',
                ),
                shareWithFamily: null,
              );
            }
          },
        );
        await tapKey(tester, 'doctors-tab-bookings');
        expect(find.text('Clinic test doctor'), findsNWidgets(2));
        await tapKey(tester, 'clinic-bookings-filter');
        await tester.tap(find.text(secondLabel).last);
        await tester.pumpAndSettle();
        expect(find.text('Clinic test doctor'), findsOneWidget);
        expect(find.text(firstLabel), findsNothing);
        expect(find.text(secondLabel), findsNWidgets(2));
      },
    );

    testWidgets(
      'booking: slot moves open -> booked, appointment + notification added',
      (tester) async {
        await pumpApp(tester);
        final cardiology = store.doctors.first;
        expect(cardiology.availableSlots, ['09:30 AM', '11:00 AM', '05:00 PM']);
        showBookDoctorSheet(
          tester.element(find.byType(DoctorsScreen)),
          cardiology,
        );
        await tester.pumpAndSettle();
        expect(find.byType(BookDoctorSheet), findsOneWidget);
        expect(find.text('Confirm Booking (₹1,200)'), findsOneWidget);

        await tapKey(tester, 'slot-05:00 PM');
        await tapKey(tester, 'book-confirm');
        expect(find.text('Appointment Confirmed!'), findsOneWidget);
        expect(find.textContaining('confirmed for 05:00 PM'), findsOneWidget);
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        expect(find.byType(BookDoctorSheet), findsNothing);
        expect(cardiology.availableSlots, ['09:30 AM', '11:00 AM']);
        expect(cardiology.filledSlots.last, '05:00 PM');
        expect(store.appointments, hasLength(2));
        final a = store.appointments.first;
        expect(a.timeSlot, '05:00 PM');
        expect(
          a.tokenNumber,
          matches(RegExp(r'^TOKEN-#CARD-(1[2-9]|[2-3]\d|4[0-8])$')),
        );
        expect(
          a.appointmentDate,
          DateTime(2026, 10, 27, 14, 7),
          reason: 'Swift stores today, not the picked date',
        );
        expect(a.isVirtual, isFalse);
        expect(
          a.doctor.availableSlots,
          contains('05:00 PM'),
          reason: 'appointment keeps the doctor as he was (struct copy)',
        );
        expect(
          store.notifications.first.title,
          'Appointment Booked: Dr. Rajesh K. Sharma',
        );
        expect(
          store.notifications.first.type,
          NotificationType.doctorAppointment,
        );
        expect(store.unreadNotificationsCount, 4);
      },
    );

    testWidgets(
      'booked and OT slots are not selectable; default slot is 11:00 AM',
      (tester) async {
        await pumpApp(tester);
        showBookDoctorSheet(
          tester.element(find.byType(DoctorsScreen)),
          store.doctors[1],
        );
        await tester.pumpAndSettle(); // Dr. Priya Nair: 12:00, 04:30 open
        expect(find.byKey(const Key('slot-12:00 PM')), findsOneWidget);
        expect(
          find.byKey(const Key('slot-10:15 AM')),
          findsNothing,
          reason: 'booked slot is not a button',
        );
        expect(find.text('Booked'), findsNWidgets(3));
        expect(find.text('In OT / Rounds'), findsOneWidget);
        expect(find.text('Lunch Break'), findsOneWidget);
        await tapKey(
          tester,
          'book-confirm',
        ); // default "11:00 AM", exactly like Swift
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(store.appointments.first.timeSlot, '11:00 AM');
      },
    );

    testWidgets('empty reason becomes "Specialist Consultation"', (
      tester,
    ) async {
      await pumpApp(tester);
      store.bookAppointment(
        doctor: store.doctors.first,
        slot: '09:30 AM',
        reason: '',
      );
      expect(
        store.appointments.first.reasonForVisit,
        'Specialist Consultation',
      );
    });
  });

  group('Vault', () {
    test(
      'upgrading removes exact demo records but preserves saved ones',
      () async {
        final sample = seedMedicalDocuments(DateTime(2026, 12, 6));
        final genuine = {
          ...sample.first.toJson(),
          'id': 'user-report',
          'summary': 'User-entered details',
        };
        SharedPreferences.setMockInitialValues({
          AppStore.kMedicalDocuments: jsonEncode([
            ...sample.map((doc) => doc.toJson()),
            genuine,
          ]),
        });
        final prefs = await SharedPreferences.getInstance();
        final upgraded = AppStore(prefs)..load();
        expect(upgraded.medicalDocuments.map((doc) => doc.id), ['user-report']);
        final reloaded = AppStore(prefs)..load();
        expect(reloaded.medicalDocuments.map((doc) => doc.id), ['user-report']);
      },
    );

    testWidgets('filters saved records by category, title, and tag', (
      tester,
    ) async {
      await pumpApp(tester, tab: 3, fixture: true);
      expect(find.text('Medical History Vault'), findsOneWidget);
      expect(find.text('Vault (4)'), findsOneWidget);
      expect(find.text('All Records (4)'), findsOneWidget);
      expect(find.text('Comprehensive Lipid Profile & HbA1c'), findsOneWidget);
      expect(find.text('23 Oct 2026'), findsOneWidget);
      expect(find.text('HbA1c:'), findsOneWidget);

      await tapKey(tester, 'cat-diagnosticScan');
      expect(find.text('2D Echocardiogram & Color Doppler'), findsOneWidget);
      expect(find.text('Chest X-Ray PA View'), findsOneWidget);
      expect(find.text('Hospital Discharge Summary'), findsNothing);

      await tapKey(tester, 'cat-all');
      await tester.enterText(find.byKey(const Key('vault-search')), 'doppler');
      await tester.pumpAndSettle();
      expect(find.text('2D Echocardiogram & Color Doppler'), findsOneWidget);
      expect(find.text('Chest X-Ray PA View'), findsNothing);

      await tester.enterText(
        find.byKey(const Key('vault-search')),
        'nabl',
      ); // matches a tag too
      await tester.pumpAndSettle();
      expect(find.text('Comprehensive Lipid Profile & HbA1c'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('vault-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No medical records found'), findsOneWidget);
    });

    testWidgets('detail sheet shows summary, biomarkers and report text', (
      tester,
    ) async {
      await pumpApp(tester, tab: 3, fixture: true);
      await tester.tap(find.text('Chest X-Ray PA View'));
      await tester.pumpAndSettle();
      expect(find.text('Record Details'), findsOneWidget);
      expect(find.text('SCANS & IMAGING'), findsOneWidget);
      expect(find.text('CLINICAL SUMMARY'), findsOneWidget);
      expect(find.text('TELEMETRY BIOMARKERS'), findsOneWidget);
      expect(find.text('Saved report text'), findsOneWidget);
      expect(
        find.textContaining(
          'No active cardiopulmonary lesion detected.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('📎 Apollo_Chest_XRay_PA.dcm (8.5 MB)'), findsOneWidget);
    });

    testWidgets('detail share sends the Swift share text', (tester) async {
      await pumpApp(tester, tab: 3, fixture: true);
      String? shared;
      shareText = (t) async => shared = t;
      await tester.tap(find.text('Hospital Discharge Summary'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('record-share')));
      await tester.pump();
      expect(
        shared,
        startsWith(
          'MediRoutine Medical Report: Hospital Discharge Summary\nDoctor: Max Super Speciality Hospital\nDate: 27 Feb 2026\nFindings: Acute viral gastroenteritis.',
        ),
      );
    });

    testWidgets(
      'Add Medical Record: disabled until a title; defaults; tag split; inserted first',
      (tester) async {
        await pumpApp(tester, tab: 3);
        await tapKey(tester, 'vault-add');
        final save = find.byKey(const Key('rec-save'));
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(
          store.medicalDocuments,
          isEmpty,
          reason: 'save disabled with an empty title',
        );

        await tester.enterText(
          find.byKey(const Key('rec-title')),
          'Thyroid Panel',
        );
        await tester.enterText(
          find.byKey(const Key('rec-tags')),
          'Blood, Routine ,',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();

        expect(store.medicalDocuments, hasLength(1));
        final d = store.medicalDocuments.first;
        expect(
          (d.title, d.category, d.doctorOrLabName, d.summary, d.patientName),
          (
            'Thyroid Panel',
            DocumentCategory.labReport,
            'Self Logged',
            '',
            'Ayush',
          ),
        );
        expect(d.tags, ['Blood', 'Routine']);
        expect(find.text('Thyroid Panel'), findsOneWidget);
        expect(find.text('Vault (1)'), findsOneWidget);
      },
    );

    testWidgets('Import File adds a softened imported record', (tester) async {
      SharedPreferences.setMockInitialValues({});
      store = AppStore(
        await SharedPreferences.getInstance(),
        clock: () => DateTime(2026, 10, 27, 14, 7),
      )..load();
      tester.view.physicalSize = const Size(390 * 3, 2800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final file = Uint8List(432000);
      final saved = <String, Uint8List>{};
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppStore>.value(
            value: store,
            child: VaultScreen(
              pickFile: () async => (name: 'chest_xray_scan.pdf', bytes: file),
              writeFile: (id, bytes) async => saved[id] = bytes,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vault-import')));
      await tester.pumpAndSettle();
      final d = store.medicalDocuments.first;
      expect(d.hasAttachment, isTrue);
      expect(saved[d.id], same(file));
      expect(d.title, 'Chest Xray Scan');
      expect(d.category, DocumentCategory.diagnosticScan);
      expect(d.fileName, 'chest_xray_scan.pdf');
      expect(d.fileSizeString, '432 KB');
      expect(d.doctorOrLabName, 'Imported Document');
      expect(d.tags, ['Imported', 'PDF']);
      expect(
        d.summary,
        "Digital medical document 'chest_xray_scan.pdf' was added to your vault on this device.",
      );
      expect(d.keyMetrics, {'Status': 'Archived', 'Source': 'Device files'});
      expect(d.rawClinicalReportText, isNot(contains('SHA-256')));
      expect(d.rawClinicalReportText, isNot(contains('ISO 15189')));
    });

    testWidgets('cancelled import adds nothing', (tester) async {
      SharedPreferences.setMockInitialValues({});
      store = AppStore(await SharedPreferences.getInstance())..load();
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppStore>.value(
            value: store,
            child: VaultScreen(pickFile: () async => null),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vault-import')));
      await tester.pumpAndSettle();
      expect(store.medicalDocuments, isEmpty);
    });

    testWidgets(
      'a voice-started file picker saves only under its selected patient',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        store = AppStore(await SharedPreferences.getInstance())..load();
        store.addFamilyMember(
          name: 'Asha',
          relation: 'Mother',
          age: 55,
          condition: '',
          phone: '',
        );
        final sister = store.addFamilyMember(
          name: 'Asha',
          relation: 'Sister',
          age: 30,
          condition: '',
          phone: '',
        );
        var pickCount = 0;
        String? savedId;
        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider<AppStore>.value(
              value: store,
              child: VaultScreen(
                initialPatient: sister.id,
                importOnOpen: true,
                pickFile: () async {
                  pickCount++;
                  return (
                    name: 'lab_report.pdf',
                    bytes: Uint8List.fromList([1, 2, 3]),
                  );
                },
                writeFile: (id, bytes) async {
                  savedId = id;
                  expect(bytes, [1, 2, 3]);
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(pickCount, 1);
        expect(store.medicalDocuments.single.patientId, sister.id);
        expect(store.medicalDocuments.single.id, savedId);
      },
    );

    testWidgets(
      'voice opens the synced record for the exact same-name profile',
      (tester) async {
        const tts = MethodChannel('flutter_tts');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          tts,
          (call) async => call.method == 'getLanguages' ? <String>[] : 1,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(tts, null));
        final shared = <MedicalDocument>[];
        var familyLoads = 0;
        final api = ApiClient(
          baseUrl: 'https://vault.test',
          client: MockClient((request) async {
            expect(request.url.path, '/vault/family/list');
            familyLoads++;
            return http.Response(
              jsonEncode({
                'records': [
                  for (final doc in shared)
                    {'document': doc.toJson(), 'canUnshare': false},
                ],
              }),
              200,
            );
          }),
        );
        await pumpApp(
          tester,
          tab: 0,
          api: api,
          prepare: (s) {
            for (final relation in ['Mother', 'Sister']) {
              final person = s.addFamilyMember(
                name: 'Asha',
                relation: relation,
                age: 30,
                condition: '',
                phone: '',
              );
              shared.add(
                MedicalDocument(
                  title: 'CBC Report',
                  category: DocumentCategory.labReport,
                  doctorOrLabName: '$relation Test Lab',
                  summary: '$relation fixture report',
                  patientName: person.name,
                  patientId: person.id,
                ),
              );
            }
          },
        );
        await store.attachSync(FakeSyncService(FakeCloud()));
        await store.createFamily();
        await tapKey(tester, 'home-ask-voice');
        await tester.enterText(find.byType(TextField), 'Open records for Asha');
        await tester.pump();
        await tapKey(tester, 'voice-send');
        expect(find.text('Choose the exact patient profile.'), findsOneWidget);
        expect(familyLoads, 0);
        await tester.enterText(
          find.byType(TextField),
          'Open the CBC report for my sister Asha',
        );
        await tester.pump();
        await tapKey(tester, 'voice-send');
        expect(find.byType(RecordDetailSheet), findsOneWidget);
        final detail = tester.widget<RecordDetailSheet>(
          find.byType(RecordDetailSheet),
        );
        expect(detail.document.patientId, shared.last.patientId);
        expect(detail.document.doctorOrLabName, 'Sister Test Lab');
        expect(familyLoads, 1);
      },
    );

    testWidgets(
      'Ask Voice generates a QR for every saved record on the current profile',
      (tester) async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('flutter_tts'),
              (call) async => call.method == 'getLanguages' ? <String>[] : 1,
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel('flutter_tts'),
                null,
              ),
        );
        const code = 'abcdefghijklmnopqrstuvwxyz012345';
        final uploaded = <String>[];
        final revoked = <String>[];
        var turn = 0;
        final api = ApiClient(
          baseUrl: 'https://vault.test',
          client: MockClient((request) async {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final response = switch (request.url.path) {
              '/ai/agent' when turn++ == 0 => calls([('create_vault_qr', {})]),
              '/ai/agent' => answer('Preparing your medical-history QR.'),
              '/vault/share/begin' => {'code': code},
              '/vault/share/upload' => {},
              '/vault/share/publish' => {'count': 2, 'expiresAt': 1796564400},
              '/vault/share/revoke' => {'revoked': true},
              _ => throw StateError(request.url.path),
            };
            if (request.url.path == '/vault/share/upload') {
              uploaded.add(body['document']['title'] as String);
            }
            if (request.url.path == '/vault/share/revoke') {
              revoked.add(body['code'] as String);
            }
            return http.Response(jsonEncode(response), 200);
          }),
        );
        await pumpApp(
          tester,
          tab: 0,
          api: api,
          prepare: (s) {
            for (final (title, patient, id) in [
              ('Personal report', s.userName, s.personalVaultPatientId),
              ('Personal prescription', s.userName, s.personalVaultPatientId),
              (
                'Other person’s record',
                s.familyMembers.last.name,
                s.familyMembers.last.id,
              ),
            ]) {
              s.addMedicalDocument(
                MedicalDocument(
                  title: title,
                  category: DocumentCategory.labReport,
                  doctorOrLabName: 'Fixture',
                  patientName: patient,
                  patientId: id,
                  summary: 'Synthetic test record',
                ),
              );
            }
          },
        );
        await tapKey(tester, 'home-ask-voice');
        await tester.enterText(
          find.byType(TextField),
          'Make a QR for my medical history to share with ${store.familyMembers.last.name}',
        );
        await tester.pump();
        await tapKey(tester, 'voice-send');
        expect(find.text('Choose the exact patient profile.'), findsOneWidget);
        expect(uploaded, isEmpty);
        await tester.enterText(
          find.byType(TextField),
          'Make a QR with all my medical history so I can share it',
        );
        await tester.pump();
        await tapKey(tester, 'voice-send');
        expect(find.byType(QrImageView), findsOneWidget);
        expect(
          uploaded,
          unorderedEquals(['Personal report', 'Personal prescription']),
        );
        final previousShare = shareText;
        addTearDown(() => shareText = previousShare);
        String? link;
        shareText = (value) async => link = value;
        await tapKey(tester, 'beam-share-link');
        expect(link, 'https://vault.test/vault/beam#$code');
        await tester.tap(find.text('Close').last);
        await tester.pumpAndSettle();
        await store.vaultShares.remember((
          code: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ012345',
          origin: 'https://vault.test',
          owner: null,
          patient: store.familyMembers.last.id,
          family: null,
          expires: store.now.add(const Duration(minutes: 15)),
        ), store.now);
        await tapKey(tester, 'home-ask-voice');
        await tester.enterText(
          find.byType(TextField),
          'Revoke the QR for my medical history',
        );
        await tester.pump();
        await tapKey(tester, 'voice-send');
        expect(revoked, isEmpty);
        await tapKey(tester, 'agent-confirm-yes');
        expect(revoked, [code]);
        final reloaded = AppStore(
          await SharedPreferences.getInstance(),
          clock: () => store.now,
        );
        final shares = await reloaded.vaultShares.forAccount(
          origin: 'https://vault.test',
          owner: null,
          now: store.now,
        );
        expect(shares.single.patient, store.familyMembers.last.id);
      },
    );

    testWidgets(
      'Medical History Beam uploads the saved record and displays a real QR',
      (tester) async {
        const code = 'abcdefghijklmnopqrstuvwxyz012345';
        final requests = <String, Map<String, dynamic>>{};
        final api = ApiClient(
          baseUrl: 'https://vault.test',
          client: MockClient((request) async {
            final path = request.url.path;
            expect(request.url.host, 'vault.test');
            requests[path] = jsonDecode(request.body) as Map<String, dynamic>;
            final response = switch (path) {
              '/vault/share/begin' => {'code': code},
              '/vault/share/publish' => {'count': 1, 'expiresAt': 1796564400},
              _ => {'saved': true},
            };
            return http.Response(jsonEncode(response), 200);
          }),
        )..baseUrl = 'https://family-config.test';
        await pumpApp(
          tester,
          tab: 3,
          api: api,
          prepare: (s) => s.addMedicalDocument(
            MedicalDocument(
              title: 'Saved report',
              category: DocumentCategory.labReport,
              doctorOrLabName: 'Lab',
              summary: 'Test fixture',
              patientName: s.userName,
              patientId: s.personalVaultPatientId,
            ),
          ),
        );
        await tapKey(tester, 'vault-transfer');
        expect(find.text('Medical History Beam'), findsOneWidget);
        expect(find.text('1 record'), findsOneWidget);
        expect(find.byType(QrImageView), findsNothing);
        await tapKey(tester, 'beam-generate');
        expect(find.byType(QrImageView), findsOneWidget);
        String? shared;
        final previousShare = shareText;
        addTearDown(() => shareText = previousShare);
        shareText = (text) async => shared = text;
        await tapKey(tester, 'beam-share-link');
        expect(shared, 'https://vault.test/vault/beam#$code');
        expect(
          requests['/vault/share/upload']!['document']['title'],
          'Saved report',
        );
        await tapKey(tester, 'beam-revoke');
        expect(find.byType(QrImageView), findsNothing);
        expect(requests['/vault/share/revoke']!['code'], code);
      },
    );
  });

  test('summary text: softened claims, vitals, vault and contacts (DataStore.swift:532-591)', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppStore(
      await SharedPreferences.getInstance(),
      clock: () => DateTime(2026, 10, 27, 14, 7),
    )..load(includeDemoData: true);
    s.medicalDocuments = seedMedicalDocuments(s.now);
    final text = s.generateDoctorShiftSummary();
    expect(
      text,
      contains(RegExp(r'Generated: Oct 27, 2026 2:07\s+PM')),
    ); // intl puts a narrow no-break space before PM
    expect(text, contains('• Name: Ayush'));
    expect(text, contains('• Known Drug Allergies: None recorded'));
    expect(
      text,
      contains(
        '• Paracetamol 500 mg (Tablet)\n  Directions: Take 1 tablet after food for body ache | Timing: After food\n  Batch: PCM-9421 | Expires in 7 days!',
      ),
    );
    expect(text, contains('• Heart Rate: 72 bpm (Normal)'));
    expect(text, contains('• Blood Pressure: 118/76 mmHg (Normal)'));
    expect(text, contains('• Temperature: 36.6 °C (Normal)'));
    expect(text, contains('• Blood Sugar: 92 mg/dL (Normal)'));
    expect(
      text,
      contains(
        '• [Lab Reports] Comprehensive Lipid Profile & HbA1c (23 Oct 2026) - Dr. Lal PathLabs (NABL ISO 15189)',
      ),
    );
    expect(
      text,
      contains('• Dr. Rajesh Sharma (Family Physician): +91 98111 22334'),
    );
    for (final removed in [
      'Encrypted & Patient-Authorized',
      'Hypertension',
      'Verified by MediRoutine Biotech',
      'VERIFIED MEDICAL VAULT',
    ]) {
      expect(text, isNot(contains(removed)), reason: removed);
    }
  });
}
