import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/config/app_config.dart';
import 'package:mediroutine/core/api/ai_api.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/config/launch_options.dart';
import 'package:mediroutine/features/scanner/scanner_logic.dart';
import 'package:mediroutine/features/scanner/scanner_models.dart';
import 'package:mediroutine/features/scanner/scanner_sheet.dart';
import 'package:mediroutine/main.dart';
import 'package:mediroutine/models/medical_document.dart';
import 'package:mediroutine/models/medicine.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// 1x1 PNG
final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xFF, 0xFF, 0x3F,
  0x00, 0x05, 0xFE, 0x02, 0xFE, 0xA7, 0x35, 0x81, 0x84, 0x00, 0x00, 0x00,
  0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  return AppStore(
    await SharedPreferences.getInstance(),
    clock: () => DateTime(2026, 10, 27, 14, 7),
  )..load(includeDemoData: true);
}

Map<String, dynamic> medJson(String name, {Map<String, dynamic>? over}) => {
  'name': name,
  'dosage': '500 mg',
  'form': 'tablet',
  'timing': 'After food',
  'frequency_text': '1-0-1',
  'slots': ['morning', 'night'],
  'as_needed': false,
  'duration': '30 days',
  'notes': '',
  'confidence': 0.97,
  'needs_check': false,
  'check_reason': '',
  ...?over,
};

Map<String, dynamic> scanJson(
  List<Map<String, dynamic>> meds, {
  Map<String, dynamic>? over,
}) => {
  'is_prescription': true,
  'legibility': 'clear',
  'doctor_name': 'Dr. A. Rao',
  'clinic': 'Sunrise Clinic',
  'date': '03/11/2026',
  'patient_name': 'Ayush',
  'diagnosis': 'Type 2 DM',
  'vitals': 'BP 142/90',
  'advice': 'reduce salt',
  'transcript': 'line one\nline two',
  'medicines': meds,
  'warnings': <String>[],
  'method': 'two readers + reconciliation',
  ...?over,
};

PrescriptionScan scan([
  List<Map<String, dynamic>>? meds,
  Map<String, dynamic>? over,
]) => PrescriptionScan.fromJson(
  scanJson(
    meds ??
        [
          medJson('Metformin'),
          medJson(
            'Telmisartan',
            over: {
              'dosage': '40 mg',
              'frequency_text': 'OD',
              'slots': ['morning'],
              'needs_check': true,
              'confidence': 0.6,
              'check_reason': 'Groq read the strength as 80 mg.',
            },
          ),
          medJson(
            'Dolo 650',
            over: {
              'dosage': '650 mg',
              'frequency_text': 'SOS',
              'slots': <String>[],
              'as_needed': true,
            },
          ),
        ],
    over: over,
  ),
);

void main() {
  group('models', () {
    test('needs-check medicines start unticked, others ticked', () {
      final s = scan();
      expect(s.medicines.map((m) => m.selected), [true, false, true]);
      expect(s.medicines[1].needsCheck, isTrue);
    });

    test('doseHours follow the slot order and hours', () {
      final m = ScannedMedicine.fromJson(
        medJson(
          'A',
          over: {
            'slots': ['night', 'morning', 'afternoon', 'evening'],
          },
        ),
      );
      expect(m.doseHours, [8, 13, 18, 21]);
      expect(
        ScannedMedicine.fromJson(
          medJson(
            'B',
            over: {
              'slots': ['bogus'],
            },
          ),
        ).doseHours,
        isEmpty,
      );
    });

    test(
      'unknown forms fall back to tablet and keep the information in the notes',
      () {
        final m = ScannedMedicine.fromJson(
          medJson(
            'Betnovate',
            over: {'form': 'ointment', 'notes': 'apply thinly'},
          ),
        );
        expect(m.form, MedicineForm.tablet);
        expect(m.notes, 'Form: ointment. apply thinly');
        final o = ScannedMedicine.fromJson(
          medJson('X', over: {'form': 'other'}),
        );
        expect(o.notes, isEmpty);
      },
    );

    test('missing fields do not crash; empty names become [illegible]', () {
      final m = ScannedMedicine.fromJson({'name': ' '});
      expect(m.name, '[illegible]');
      expect(m.timing, MealTiming.anytime);
      expect(m.confidence, 0.5);
      final s = PrescriptionScan.fromJson({
        'medicines': [],
        'is_prescription': false,
      });
      expect(s.isPrescription, isFalse);
      expect(s.medicines, isEmpty);
    });

    test('syrup, injection, drops, inhaler and capsule forms map', () {
      for (final f in ['syrup', 'injection', 'drops', 'inhaler', 'capsule']) {
        expect(
          ScannedMedicine.fromJson(medJson('A', over: {'form': f})).form.value,
          f,
        );
      }
    });
  });

  group('scanner logic', () {
    test('slotsFromFrequency matches the backend rules', () {
      final cases = <String, (List<String>, bool)?>{
        'OD': (['morning'], false),
        'od x 30d': (['morning'], false),
        'BD': (['morning', 'night'], false),
        'BID': (['morning', 'night'], false),
        'TDS': (['morning', 'afternoon', 'night'], false),
        'QID': (['morning', 'afternoon', 'evening', 'night'], false),
        'HS': (['night'], false),
        '1-0-1': (['morning', 'night'], false),
        '1-0-1 pc x 30d': (['morning', 'night'], false),
        '0-0-1': (['night'], false),
        '1-1-1': (['morning', 'afternoon', 'night'], false),
        '1-0-0-1': (['morning', 'night'], false),
        '1-1-1-1': (['morning', 'afternoon', 'evening', 'night'], false),
        '½-0-½': (['morning', 'night'], false),
        'SOS': (<String>[], true),
        '1-1-1 (SOS / When Needed)': (<String>[], true),
        'twice daily': (['morning', 'night'], false),
        '': null,
        'as directed by doctor': null,
      };
      cases.forEach((text, expected) {
        final r = slotsFromFrequency(text);
        if (expected == null) {
          expect(r, isNull, reason: text);
        } else {
          expect(r!.slots, expected.$1, reason: text);
          expect(r.asNeeded, expected.$2, reason: text);
        }
      });
    });

    test('sniffImageMime', () {
      expect(sniffImageMime(_png), 'image/png');
      expect(
        sniffImageMime(
          Uint8List.fromList([
            0xFF,
            0xD8,
            0xFF,
            0xE0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
          ]),
        ),
        'image/jpeg',
      );
      final webp = Uint8List.fromList([
        ...'RIFF'.codeUnits,
        0, 0, 0, 0, //
        ...'WEBP'.codeUnits,
      ]);
      expect(sniffImageMime(webp), 'image/webp');
      expect(sniffImageMime(Uint8List(0)), 'image/jpeg');
    });

    test('legibility wording', () {
      expect(legibilityLabel('clear'), 'Picture is clear');
      expect(legibilityLabel('poor'), contains('Hard to read'));
      expect(legibilityLabel('partly_unclear'), contains('Partly unclear'));
    });
  });

  group('AiApi.readPrescription', () {
    test(
      'posts the picture as base64 with its type and mode and parses the reply',
      () async {
        late http.Request seen;
        final client = MockClient((request) async {
          seen = request;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(
                scanJson(
                  [medJson('Metformin')],
                  over: {'patient_name': 'अयुष'},
                ),
              ),
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        });
        final api = AiApi(ApiClient(baseUrl: 'http://h:8000', client: client));
        final r = await api.readPrescription(
          _png,
          mimeType: 'image/png',
          mode: 'medicine_box',
        );
        expect(seen.url.toString(), 'http://h:8000/ai/prescription');
        final body = jsonDecode(seen.body) as Map;
        expect(base64Decode(body['image_base64'] as String), _png);
        expect(body['mime_type'], 'image/png');
        expect(body['mode'], 'medicine_box');
        expect(r.patientName, 'अयुष');
        expect(r.medicines.single.name, 'Metformin');
      },
    );

    test('server errors surface their message', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'detail': 'The reader is unavailable right now. busy'}),
          502,
        ),
      );
      final api = AiApi(ApiClient(baseUrl: 'http://h', client: client));
      expect(
        () => api.readPrescription(_png, mimeType: 'image/png'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('busy'),
          ),
        ),
      );
    });
  });

  group('importScannedPrescription', () {
    test('one dose per slot at its hour; no slots means stock only; vault entry with the transcript', () async {
      final s = await _store();
      final sc = scan();
      final meds = s.medicines.length;
      final doses = s.todaySchedule.length;
      final docs = s.medicalDocuments.length;
      final count = s.importScannedPrescription(sc, [
        sc.medicines[0],
        sc.medicines[2],
      ]);
      expect(count, 2);
      expect(s.medicines.length, meds + 2);
      expect(
        s.todaySchedule.length,
        doses + 2,
      ); // Metformin 2 slots; Dolo SOS none
      final hours =
          s.todaySchedule
              .where((d) => d.medicineId == s.medicines[meds].id)
              .map((d) => d.scheduledTime.hour)
              .toList()
            ..sort();
      expect(hours, [8, 21]);
      expect(
        s.todaySchedule.where((d) => d.medicineName.startsWith('Dolo')),
        isEmpty,
      );
      expect(s.medicines[meds].assignedMemberName, s.userName);
      expect(s.medicines[meds].notes, '1-0-1 • 30 days');
      expect(s.medicalDocuments.length, docs + 1);
      final doc = s.medicalDocuments.first;
      expect(doc.category, DocumentCategory.prescription);
      expect(doc.title, 'Prescription - Type 2 DM');
      expect(doc.doctorOrLabName, 'Dr. A. Rao');
      expect(doc.tags.first, 'Scanned');
      expect(doc.rawClinicalReportText, 'line one\nline two');
    });

    test('an unknown frequency is never given an invented time', () async {
      final s = await _store();
      final sc = scan([
        medJson(
          'Mystery',
          over: {'frequency_text': 'as directed', 'slots': <String>[]},
        ),
      ]);
      final doses = s.todaySchedule.length;
      s.importScannedPrescription(sc, sc.medicines);
      expect(s.todaySchedule.length, doses);
      expect(s.medicines.last.name, 'Mystery');
    });

    test('import is persisted', () async {
      final s = await _store();
      final sc = scan();
      s.importScannedPrescription(sc, [sc.medicines[0]]);
      final back = AppStore(
        await SharedPreferences.getInstance(),
        clock: () => DateTime(2026, 10, 27, 14, 7),
      )..load();
      expect(back.medicines.length, s.medicines.length);
      expect(back.medicalDocuments.first.tags.first, 'Scanned');
    });
  });

  group('scanner sheet', () {
    late AppStore store;
    var picks = <bool>[];
    var reads = <(String, String)>[];
    Completer<PrescriptionScan>? hold;
    Object? readError;
    PrescriptionScan Function() result = scan;

    Future<void> pump(
      WidgetTester tester, {
      Uint8List? picture,
      bool pickThrows = false,
      bool? openCamera,
      String? Function(AppStore)? selectPatient,
    }) async {
      store = await _store();
      final patient = selectPatient?.call(store);
      picks = [];
      reads = [];
      hold = null;
      readError = null;
      result = scan;
      tester.view.physicalSize = const Size(390 * 3, 3600 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppStore>.value(value: store),
            Provider<ApiClient>.value(value: ApiClient(baseUrl: 'http://fake')),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: GestureDetector(
                  key: const Key('open'),
                  onTap: () => showPrescriptionScanner(
                    context,
                    openCamera: openCamera,
                    patient: patient,
                    saveOriginal: (_, bytes) async => expect(bytes, picture),
                    pickImage: ({required bool camera}) async {
                      picks.add(camera);
                      if (pickThrows) throw StateError('no camera');
                      return picture;
                    },
                    readImage: (img, mime, mode) async {
                      reads.add((mime, mode));
                      if (hold != null) return hold!.future;
                      if (readError != null) throw readError!;
                      return result();
                    },
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
    }

    Future<void> scanOnce(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('scanner-photos')));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'a voice-started camera scan still requires review and saves to the chosen patient',
      (tester) async {
        String? patientId;
        await pump(
          tester,
          picture: _png,
          openCamera: true,
          selectPatient: (s) {
            s.addFamilyMember(
              name: 'Asha',
              relation: 'Mother',
              age: 55,
              condition: '',
              phone: '',
            );
            return patientId = s
                .addFamilyMember(
                  name: 'Asha',
                  relation: 'Sister',
                  age: 30,
                  condition: '',
                  phone: '',
                )
                .id;
          },
        );
        expect(picks, [true]);
        expect(reads.single, ('image/png', 'prescription'));
        expect(store.medicalDocuments, isEmpty);
        final import = find.byKey(const Key('scanner-import'));
        await tester.ensureVisible(import);
        await tester.tap(import);
        await tester.pumpAndSettle();
        expect(find.textContaining('Asha'), findsAtLeastNWidgets(1));
        expect(store.medicalDocuments, isEmpty);
        await tester.tap(find.byKey(const Key('scanner-import-confirm')));
        await tester.pumpAndSettle();
        expect(store.medicalDocuments.single.patientId, patientId);
        expect(
          store.medicines.where(
            (medicine) => medicine.assignedMemberId == patientId,
          ),
          hasLength(2),
        );
      },
    );

    testWidgets(
      'idle: instructions and privacy note, no demo or sample content',
      (tester) async {
        await pump(tester, picture: _png);
        expect(find.text('Prescription Scanner'), findsOneWidget);
        expect(find.byKey(const Key('scanner-placeholder')), findsOneWidget);
        expect(find.text('Take a photo of your prescription'), findsOneWidget);
        expect(
          find.textContaining(
            AppConfig.backendNext
                ? 'sent through your MediRoutine server to Anthropic Claude'
                : 'sent through your MediRoutine server to Google Gemini and Groq',
          ),
          findsOneWidget,
        );
        for (final t in ['DEMO', 'Demo', 'SAMPLE', 'Sample', 'sample']) {
          expect(find.textContaining(t), findsNothing, reason: t);
        }
        expect(find.text('Scan via Camera'), findsOneWidget);
        expect(find.text('From Photos'), findsOneWidget);
      },
    );

    testWidgets(
      'reading state shows the picture and progress, then the result',
      (tester) async {
        await pump(tester, picture: _png);
        hold = Completer();
        await tester.tap(find.byKey(const Key('scanner-photos')));
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const Key('scanner-reading')), findsOneWidget);
        expect(find.byKey(const Key('scanner-picture')), findsOneWidget);
        expect(
          find.textContaining(
            AppConfig.backendNext
                ? 'Claude is reading the image'
                : 'Two AI readers',
          ),
          findsOneWidget,
        );
        if (AppConfig.backendNext) {
          expect(find.textContaining('Two AI readers'), findsNothing);
        }
        expect(reads.single, ('image/png', 'prescription'));
        hold!.complete(scan());
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('scanner-reading')), findsNothing);
        expect(find.text('Type 2 DM'), findsOneWidget);
        expect(find.text('Picture is clear'), findsOneWidget);
        expect(find.textContaining('Doctor: Dr. A. Rao'), findsOneWidget);
        expect(find.textContaining('Patient: Ayush'), findsOneWidget);
        expect(find.byKey(const Key('scanner-ai-warning')), findsOneWidget);
        expect(find.text('MEDICINES FOUND (3)'), findsOneWidget);
      },
    );

    testWidgets(
      'flagged medicines show why, start unticked and can be ticked',
      (tester) async {
        await pump(tester, picture: _png);
        await scanOnce(tester);
        expect(find.text('CHECK'), findsOneWidget);
        expect(find.text('READ OK'), findsNWidgets(2));
        expect(find.byKey(const Key('scanner-reason-1')), findsOneWidget);
        expect(
          find.textContaining('Groq read the strength as 80 mg'),
          findsOneWidget,
        );
        expect(find.text('Read confidence: 60%'), findsOneWidget);
        expect(find.text('Import 2 selected to My Schedule'), findsOneWidget);
        await tester.ensureVisible(find.byKey(const Key('scanner-check-1')));
        await tester.tap(find.byKey(const Key('scanner-check-1')));
        await tester.pump();
        expect(find.text('Import 3 selected to My Schedule'), findsOneWidget);
      },
    );

    testWidgets('editing corrects the medicine, clears the flag and ticks it', (
      tester,
    ) async {
      await pump(tester, picture: _png);
      await scanOnce(tester);
      await tester.ensureVisible(find.byKey(const Key('scanner-edit-1')));
      await tester.tap(find.byKey(const Key('scanner-edit-1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('scanner-edit-name')),
        'Telmisartan',
      );
      await tester.enterText(
        find.byKey(const Key('scanner-edit-dose')),
        '80 mg',
      );
      await tester.enterText(find.byKey(const Key('scanner-edit-freq')), 'BD');
      await tester.tap(find.byKey(const Key('scanner-edit-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('80 mg • BD'), findsOneWidget);
      expect(find.byKey(const Key('scanner-reason-1')), findsNothing);
      expect(find.text('CHECK'), findsNothing);
      expect(find.text('Import 3 selected to My Schedule'), findsOneWidget);
      expect(
        find.text('morning, night'),
        findsNWidgets(2),
      ); // slots recomputed from "BD"
    });

    testWidgets('cancelling an edit changes nothing', (tester) async {
      await pump(tester, picture: _png);
      await scanOnce(tester);
      await tester.ensureVisible(find.byKey(const Key('scanner-edit-1')));
      await tester.tap(find.byKey(const Key('scanner-edit-1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('scanner-edit-name')),
        'Changed',
      );
      await tester.tap(find.byKey(const Key('scanner-edit-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('Changed'), findsNothing);
      expect(find.text('CHECK'), findsOneWidget);
    });

    testWidgets('import asks first; cancel imports nothing', (tester) async {
      await pump(tester, picture: _png);
      await scanOnce(tester);
      final meds = store.medicines.length;
      await tester.ensureVisible(find.byKey(const Key('scanner-import')));
      await tester.tap(find.byKey(const Key('scanner-import')));
      await tester.pumpAndSettle();
      expect(find.text('Import 2 medicines?'), findsOneWidget);
      expect(find.textContaining('AI can misread handwriting'), findsWidgets);
      await tester.tap(find.byKey(const Key('scanner-import-cancel')));
      await tester.pumpAndSettle();
      expect(store.medicines.length, meds);
    });

    testWidgets(
      'confirming imports the scheduled medicines and opens Schedule',
      (tester) async {
        await pump(tester, picture: _png);
        await scanOnce(tester);
        final meds = store.medicines.length;
        store.selectedTab = 2;
        await tester.ensureVisible(find.byKey(const Key('scanner-import')));
        await tester.tap(find.byKey(const Key('scanner-import')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('scanner-import-confirm')));
        await tester.pumpAndSettle();
        expect(store.medicines.length, meds + 2);
        expect(
          store.medicines.map((m) => m.name),
          isNot(contains('Telmisartan')),
        ); // flagged, left unticked
        expect(find.textContaining('Added 2 medicines'), findsOneWidget);
        await tester.tap(find.byKey(const Key('scanner-imported-ok')));
        await tester.pumpAndSettle();
        expect(find.text('Prescription Scanner'), findsNothing);
        expect(store.selectedTab, 1);
        expect(
          store.todaySchedule.any(
            (dose) => dose.medicineName.contains('Metformin'),
          ),
          isTrue,
        );
      },
    );

    test('confidence at 80 percent requires review even if the provider omitted the flag', () {
      final atThreshold = ScannedMedicine.fromJson(
        medJson('QA at limit', over: {'confidence': 0.80}),
      );
      final aboveThreshold = ScannedMedicine.fromJson(
        medJson('QA above limit', over: {'confidence': 0.81}),
      );
      expect(atThreshold.confidence, 0.80);
      expect(atThreshold.needsCheck, isTrue);
      expect(atThreshold.selected, isFalse);
      expect(aboveThreshold.selected, isTrue);
    });

    testWidgets(
      'explicit reminder time schedules an otherwise unparsed medicine',
      (tester) async {
        await pump(tester, picture: _png);
        result = () => scan([
          medJson(
            'QA medicine',
            over: {
              'frequency_text': 'One tablet at night',
              'slots': <String>[],
              'needs_check': true,
            },
          ),
        ]);
        await scanOnce(tester);

        final edit = find.byKey(const Key('scanner-edit-0'));
        await tester.ensureVisible(edit);
        await tester.tap(edit);
        await tester.pumpAndSettle();
        final night = find.byKey(const Key('scanner-edit-slot-night'));
        await tester.ensureVisible(night);
        await tester.tap(night);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('scanner-edit-save')));
        await tester.pumpAndSettle();

        final import = find.byKey(const Key('scanner-import'));
        await tester.ensureVisible(import);
        await tester.tap(import);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('scanner-import-confirm')));
        await tester.pumpAndSettle();

        final dose = store.todaySchedule.singleWhere(
          (dose) => dose.medicineName.contains('QA medicine'),
        );
        expect(dose.scheduledTime.hour, 21);
        expect(find.textContaining('1 scheduled'), findsOneWidget);
      },
    );

    testWidgets('a different patient name is called out before import', (
      tester,
    ) async {
      await pump(tester, picture: _png);
      result = () => scan(null, {'patient_name': 'Rohan Sharma'});
      await scanOnce(tester);
      await tester.ensureVisible(find.byKey(const Key('scanner-import')));
      await tester.tap(find.byKey(const Key('scanner-import')));
      await tester.pumpAndSettle();
      expect(find.textContaining('names "Rohan Sharma"'), findsOneWidget);
      expect(
        find.textContaining('added for ${store.userName}'),
        findsOneWidget,
      );
    });

    testWidgets('nothing ticked: the import button is disabled', (
      tester,
    ) async {
      await pump(tester, picture: _png);
      result = () => scan([
        medJson('A', over: {'needs_check': true}),
      ]);
      await scanOnce(tester);
      expect(find.text('Tick a medicine to import'), findsOneWidget);
      final meds = store.medicines.length;
      await tester.ensureVisible(find.byKey(const Key('scanner-import')));
      await tester.tap(
        find.byKey(const Key('scanner-import')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('scanner-confirm-text')), findsNothing);
      expect(store.medicines.length, meds);
    });

    testWidgets('the transcript can be opened', (tester) async {
      await pump(tester, picture: _png);
      await scanOnce(tester);
      expect(find.byKey(const Key('scanner-transcript')), findsNothing);
      await tester.ensureVisible(
        find.byKey(const Key('scanner-transcript-toggle')),
      );
      await tester.tap(find.byKey(const Key('scanner-transcript-toggle')));
      await tester.pump();
      expect(find.text('line one\nline two'), findsOneWidget);
    });

    testWidgets('reader warnings are shown', (tester) async {
      await pump(tester, picture: _png);
      result = () => scan(null, {
        'warnings': ['Gemini also read a medicine that is not in the list.'],
      });
      await scanOnce(tester);
      expect(
        find.textContaining('Gemini also read a medicine'),
        findsOneWidget,
      );
    });

    testWidgets(
      'a picture with no medicines gives a clear message and can be retried',
      (tester) async {
        await pump(tester, picture: _png);
        result = () => scan([], {'is_prescription': false});
        await scanOnce(tester);
        expect(find.byKey(const Key('scanner-error')), findsOneWidget);
        expect(
          find.textContaining('No medicines could be found'),
          findsOneWidget,
        );
        result = scan;
        await tester.tap(find.byKey(const Key('scanner-retry')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('scanner-error')), findsNothing);
        expect(find.text('MEDICINES FOUND (3)'), findsOneWidget);
        expect(reads, hasLength(2));
      },
    );

    testWidgets('a server error is shown with its message', (tester) async {
      await pump(tester, picture: _png);
      readError = ApiException(
        'The reader is unavailable right now. busy',
        statusCode: 502,
      );
      await scanOnce(tester);
      expect(
        find.textContaining('The reader is unavailable right now. busy'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('scanner-retry')), findsOneWidget);
    });

    testWidgets('medicine box mode asks the reader for a medicine box', (
      tester,
    ) async {
      await pump(tester, picture: _png);
      await tester.tap(find.byKey(const Key('scanner-mode-1')));
      await tester.pump();
      expect(
        find.text('Take a photo of the medicine box or strip'),
        findsOneWidget,
      );
      await scanOnce(tester);
      expect(reads.single.$2, 'medicine_box');
    });

    testWidgets('cancelling the picker reads nothing', (tester) async {
      await pump(tester); // picture null = cancelled
      await tester.tap(find.byKey(const Key('scanner-camera')));
      await tester.pumpAndSettle();
      expect(picks, [true]);
      expect(reads, isEmpty);
      expect(find.byKey(const Key('scanner-error')), findsNothing);
    });

    testWidgets('a camera failure shows a message', (tester) async {
      await pump(tester, pickThrows: true);
      await tester.tap(find.byKey(const Key('scanner-camera')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not open the camera'), findsOneWidget);
    });

    testWidgets('the x clears the picture and result', (tester) async {
      await pump(tester, picture: _png);
      await scanOnce(tester);
      await tester.tap(find.byKey(const Key('scanner-new')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('scanner-placeholder')), findsOneWidget);
      expect(find.text('MEDICINES FOUND (3)'), findsNothing);
    });

    testWidgets(
      'leaving while reading does not crash when the answer arrives later',
      (tester) async {
        await pump(tester, picture: _png);
        hold = Completer();
        await tester.tap(find.byKey(const Key('scanner-photos')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('scanner-done')));
        await tester.pumpAndSettle();
        hold!.complete(scan());
        await tester.pumpAndSettle();
        expect(find.text('Prescription Scanner'), findsNothing);
      },
    );

    testWidgets('the centre dock button opens the scanner', (tester) async {
      store = await _store();
      tester.view.physicalSize = const Size(390 * 3, 2800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediRoutineApp(
          store: store,
          api: ApiClient(baseUrl: 'http://fake'),
          launch: const LaunchOptions(noSplash: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dock-scan')));
      await tester.pumpAndSettle();
      expect(find.text('Prescription Scanner'), findsOneWidget);
    });
  });
}
