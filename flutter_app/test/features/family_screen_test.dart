import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mediroutine/features/family/family_screen.dart';
import 'package:mediroutine/store/app_store.dart';

void main() {
  late AppStore store;
  final launched = <Uri>[];
  Future<void> setup(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    store = AppStore(await SharedPreferences.getInstance())
      ..load(includeDemoData: true);
    launched.clear();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: MaterialApp(
          home: Scaffold(
            body: FamilyScreen(
              launcher: (uri) async {
                launched.add(uri);
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('profile photo stays with the selected same-name member', (
    tester,
  ) async {
    await setup(tester);
    store.completeOnboarding(name: 'Asha', age: 46, phone: '2025550101');
    final sibling = store.addFamilyMember(
      name: 'Asha',
      relation: 'Sister',
      age: 48,
      condition: '',
      phone: '2025550125',
    );
    final photo = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aWmQAAAAASUVORK5CYII=',
    );
    store.setFamilyProfilePhoto(sibling.id, photo);
    await tester.pumpAndSettle();
    expect(store.thisPhoneProfile?.photo, isNull);
    final restored = AppStore(await SharedPreferences.getInstance())..load();
    expect(
      restored.familyMembers.firstWhere((m) => m.id == sibling.id).photo,
      photo,
    );
    await tester.scrollUntilVisible(find.text('Asha (Sister)'), 220);
    await tester.ensureVisible(find.text('Asha (Sister)'));
    await tester.tap(find.text('Asha (Sister)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('view-profile-photo-${sibling.id}')));
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('Unable to open photo'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove photo'));
    await tester.pumpAndSettle();
    expect(sibling.photo, isNull);
    expect(find.text('Add photo'), findsOneWidget);
  });

  testWidgets('add, edit and delete a family member', (tester) async {
    await setup(tester);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Full Name'),
      'Test Member',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.familyMembers.last.name, 'Test Member');
    await tester.scrollUntilVisible(find.text('Test Member (Mother)'), 300);
    await tester.tap(find.text('Test Member (Mother)'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -250));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Profile'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Full Name'),
      'Edited',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.familyMembers.last.name, 'Edited');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Edited (Mother)'), 300);
    await tester.longPress(find.text('Edited (Mother)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(store.familyMembers.any((m) => m.name == 'Edited'), isFalse);
  });
  testWidgets('same-name cards open their own details', (tester) async {
    await setup(tester);
    store.completeOnboarding(name: 'Asha', age: 46, phone: '2025550101');
    final other = store.addFamilyMember(
      name: 'Asha',
      relation: 'Sister',
      age: 29,
      condition: 'General',
      phone: '2025550102',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Asha (You)'));
    await tester.pumpAndSettle();
    expect(find.text('2025550101'), findsOneWidget);
    expect(find.text('2025550102'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final otherCard = find.byKey(ValueKey('family-profile-${other.id}'));
    await tester.scrollUntilVisible(otherCard, 250);
    await tester.tap(find.text('Asha (Sister)'));
    await tester.pumpAndSettle();
    expect(find.text('2025550102'), findsOneWidget);
    expect(find.text('2025550101'), findsNothing);
  });

  testWidgets('profile launches call and SMS using the member number', (
    tester,
  ) async {
    await setup(tester);
    final m = store.familyMembers.first;
    await tester.tap(find.text(m.displayNameWithRelation));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();
    expect(launched.map((u) => u.scheme), ['tel', 'sms']);
    expect(launched.first.path, m.phoneNumber.replaceAll(' ', ''));
  });
  testWidgets('header opens real setup with create and join roles', (
    tester,
  ) async {
    await setup(tester);
    await tester.tap(find.byKey(const Key('family-setup')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('family-create')), findsOneWidget);
    await tester.tap(find.byKey(const Key('choose-join')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('family-code-input')), findsOneWidget);
  });
  testWidgets('invalid member inputs show errors and keep the sheet open', (
    tester,
  ) async {
    await setup(tester);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('member-age')), 'abc');
    await tester.enterText(find.byKey(const Key('member-phone')), 'bad');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(find.text('Enter an age from 0 to 120'), findsOneWidget);
    expect(find.text('Enter a valid phone number'), findsOneWidget);
    expect(find.text('Add Family Member'), findsOneWidget);
  });
  testWidgets('family summary avoids asserting live health synchronization', (
    tester,
  ) async {
    await setup(tester);
    await tester.scrollUntilVisible(find.text('Saved on this device'), 300);
    expect(find.text('Saved on this device'), findsOneWidget);
  });

  void expectPlainInputs(WidgetTester tester) {
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.decoration!.border, InputBorder.none);
      expect(field.decoration!.enabledBorder, InputBorder.none);
      expect(field.decoration!.focusedBorder, InputBorder.none);
      expect(field.decoration!.labelText, isNull);
      expect(field.decoration!.isDense, isTrue);
      expect(field.decoration!.contentPadding, EdgeInsets.zero);
    }
    expect(find.byType(DropdownButton<String>), findsNothing);
  }

  testWidgets('Add and Edit use borderless fields and popup pickers', (
    tester,
  ) async {
    await setup(tester);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expectPlainInputs(tester);
    await tester.tap(find.text('Mother'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Father').last);
    await tester.pumpAndSettle();
    expect(find.text('Father'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(store.familyMembers.first.displayNameWithRelation),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Edit Profile'), 200);
    await tester.tap(find.text('Edit Profile'));
    await tester.pumpAndSettle();
    expectPlainInputs(tester);
  });
}
