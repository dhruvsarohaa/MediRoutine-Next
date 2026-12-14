import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';

/// Phase 3 skeleton screen: proves this platform can reach the backend's `GET /health`.
class HealthCheckScreen extends StatefulWidget {
  const HealthCheckScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<HealthCheckScreen> createState() => _HealthCheckScreenState();
}

class _HealthCheckScreenState extends State<HealthCheckScreen> {
  late Future<HealthStatus> _health;

  @override
  void initState() {
    super.initState();
    _health = widget.api.health();
  }

  void _retry() {
    setState(() {
      _health = widget.api.health();
    });
  }

  String get _platform => kIsWeb ? 'web' : defaultTargetPlatform.name;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const UiText('MediRoutine · Backend check')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: FutureBuilder<HealthStatus>(
            future: _health,
            builder: (context, snapshot) {
              final Widget result;
              if (snapshot.connectionState != ConnectionState.done) {
                result = const CircularProgressIndicator(
                  key: Key('health-loading'),
                );
              } else if (snapshot.hasError) {
                result = _ResultCard(
                  key: const Key('health-error'),
                  ok: false,
                  title: 'Backend unreachable',
                  lines: ['${snapshot.error}'],
                );
              } else {
                final health = snapshot.requireData;
                result = _ResultCard(
                  key: const Key('health-ok'),
                  ok: health.isOk,
                  title: health.isOk
                      ? 'Backend OK'
                      : 'Backend status: ${health.status}',
                  lines: [
                    'graph_db: ${health.graphDb}',
                    'llm_model: ${health.llmModel}',
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  UiText('Platform: $_platform'),
                  SelectableText('GET ${widget.api.baseUrl}/health'),
                  const SizedBox(height: 24),
                  result,
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: snapshot.connectionState == ConnectionState.done
                        ? _retry
                        : null,
                    icon: const Icon(Icons.refresh),
                    label: const UiText('Retry'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    super.key,
    required this.ok,
    required this.title,
    required this.lines,
  });

  final bool ok;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final color = ok ? Colors.green : Theme.of(context).colorScheme.error;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(ok ? Icons.check_circle : Icons.error, color: color, size: 40),
            const SizedBox(height: 8),
            UiText(title, style: Theme.of(context).textTheme.titleMedium),
            for (final line in lines)
              SelectableText(line, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
