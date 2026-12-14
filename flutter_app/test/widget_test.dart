import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/features/health/health_check_screen.dart';

void main() {
  Widget screen(MockClientHandler handler) => MaterialApp(
    home: HealthCheckScreen(
      api: ApiClient(
        baseUrl: 'http://localhost:8000',
        client: MockClient(handler),
      ),
    ),
  );

  testWidgets('shows Backend OK when /health succeeds', (tester) async {
    await tester.pumpWidget(
      screen(
        (_) async => http.Response(
          '{"status":"ok","graph_db":"kuzu","llm_model":"gemini-3.8-flash"}',
          200,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Backend OK'), findsOneWidget);
    expect(find.text('graph_db: kuzu'), findsOneWidget);
    expect(find.text('GET http://localhost:8000/health'), findsOneWidget);
  });

  testWidgets('shows the error and retries', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      screen((_) async {
        calls++;
        if (calls == 1) throw http.ClientException('Connection refused');
        return http.Response(
          '{"status":"ok","graph_db":"kuzu","llm_model":"m"}',
          200,
        );
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('Backend unreachable'), findsOneWidget);
    expect(find.textContaining('Connection refused'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('Backend OK'), findsOneWidget);
  });
}
