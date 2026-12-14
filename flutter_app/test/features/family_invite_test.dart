import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/features/family/family_invite_dialog.dart';

Future<void> openInvite(
  WidgetTester tester,
  ApiClient api, {
  String? family,
  String? invite,
  void Function(String?)? onJoined,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final result = await showDialog<String>(
              context: context,
              builder: (_) =>
                  FamilyInviteDialog(api: api, family: family, invite: invite),
            );
            onJoined?.call(result);
          },
          child: const Text('Open invite'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open invite'));
  await tester.pumpAndSettle();
}

ApiClient inviteApi(http.Response Function(http.Request) respond) => ApiClient(
  baseUrl: 'https://configured.invalid',
  client: MockClient((request) async {
    expect(request.url.host, 'configured.invalid');
    return respond(request);
  }),
)..baseUrl = 'https://family-override.invalid';

http.Response payload(Map<String, String> data) =>
    http.Response(jsonEncode(data), 200);

void main() {
  test('six digits preserve leading zeros and reject extra characters', () {
    expect(shortFamilyCode(' 001234 '), '001234');
    expect(shortFamilyCode('00-1234'), isNull);
    expect(shortFamilyCode('1234567'), isNull);
    expect(shortFamilyCode('12AB34'), isNull);
  });

  testWidgets('sender sees the invite and can approve the matching check', (
    tester,
  ) async {
    final api = inviteApi((request) {
      switch (request.url.path) {
        case '/family/invite/create':
          expect(jsonDecode(request.body), {'family': 'ABCD2345'});
          return payload({'code': '001234'});
        case '/family/invite/status':
          expect(jsonDecode(request.body), {'code': '001234'});
          return payload({'state': 'requested', 'check': 'ABCDEF'});
        case '/family/invite/approve':
          expect(jsonDecode(request.body), {
            'code': '001234',
            'check': 'ABCDEF',
          });
          return payload({'state': 'approved'});
        default:
          throw StateError('Unexpected invite request');
      }
    });
    await openInvite(tester, api, family: 'ABCD2345');
    final code = tester.widget<SelectableText>(
      find.byKey(const Key('short-family-code')),
    );
    expect(code.data, '001234');
    final approve = find.byKey(const Key('approve-short-family-invite'));
    expect(approve, findsNothing);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('ABCDEF'), findsOneWidget);
    await tester.tap(approve);
    await tester.pumpAndSettle();
    expect(find.text('Join approved.'), findsOneWidget);
  });

  testWidgets('receiver gets the original family only after approval', (
    tester,
  ) async {
    final api = inviteApi((request) {
      expect(jsonDecode(request.body), {'code': '001234'});
      switch (request.url.path) {
        case '/family/invite/request':
          return payload({'state': 'requested', 'check': 'ABCDEF'});
        case '/family/invite/status':
          return payload({'state': 'approved', 'familyCode': 'ABCD2345'});
        default:
          throw StateError('Unexpected invite request');
      }
    });
    String? joined;
    await openInvite(
      tester,
      api,
      invite: '001234',
      onJoined: (family) => joined = family,
    );
    expect(find.text('ABCDEF'), findsOneWidget);
    expect(joined, isNull);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(joined, 'ABCD2345');
  });
}
