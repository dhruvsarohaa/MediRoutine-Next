import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/features/profile/privacy_sheet.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> showSheet(
    WidgetTester tester,
    ApiClient api,
    Future<bool> Function(Uri) launcher,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance())..load();
    addTearDown(store.dispose);
    addTearDown(api.close);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppStore>.value(value: store),
          Provider<ApiClient>.value(value: api),
        ],
        child: MaterialApp(
          home: Scaffold(body: PrivacySheet(launcher: launcher)),
        ),
      ),
    );
  }

  testWidgets('policy and public deletion links do not create an account', (
    tester,
  ) async {
    final launched = <Uri>[];
    final api = ApiClient(
      baseUrl: 'https://configured.example',
      client: MockClient((_) => throw StateError('no backend calls expected')),
      authToken: () => throw StateError('must not create an account'),
    );
    await showSheet(tester, api, (uri) async {
      launched.add(uri);
      return true;
    });
    await tester.tap(find.byKey(const Key('read-privacy-policy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('request-account-deletion')));
    await tester.pumpAndSettle();
    expect(launched.map((uri) => uri.toString()), [
      'https://mediroutine-next.dhruvsaroha.space/privacy',
      'https://mediroutine-next.dhruvsaroha.space/privacy/delete-account',
    ]);
  });

  testWidgets(
    'a signed-in request gets a code from the configured backend and opens an email draft',
    (tester) async {
      final launched = <Uri>[];
      final api =
          ApiClient(
              baseUrl: 'https://configured.example',
              authToken: () async => 'synthetic-token',
              client: MockClient((request) async {
                expect(
                  request.url.toString(),
                  'https://configured.example/privacy/deletion-code',
                );
                expect(
                  request.headers['authorization'],
                  'Bearer synthetic-token',
                );
                expect(request.body, '{}');
                return http.Response('{"code":"qa-deletion-code"}', 200);
              }),
            )
            ..baseUrl = 'https://family.example'
            ..authUserId = () => 'synthetic-user';
      await showSheet(tester, api, (uri) async {
        launched.add(uri);
        return true;
      });
      await tester.tap(find.byKey(const Key('request-account-deletion')));
      await tester.pumpAndSettle();
      expect(launched.single.scheme, 'mailto');
      expect(launched.single.path, 'dsaroha334@gmail.com');
      expect(
        launched.single.queryParameters['body'],
        contains('qa-deletion-code'),
      );
      expect(find.byKey(const Key('deletion-code')), findsOneWidget);
    },
  );
}
