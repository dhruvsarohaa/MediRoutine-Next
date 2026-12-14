import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/config/app_config.dart';
import '../../core/i18n/ui_text.dart';
import '../../core/platform/reference_launcher.dart';
import '../../core/widgets/reference_widgets.dart';
import '../../core/widgets/sheet_scaffold.dart';
import '../../store/app_store.dart';

final _policy = Uri.parse(AppConfig.privacyPolicyUrl);
final _deletionPage = _policy.replace(path: '/privacy/delete-account');
const _privacyEmail = 'dsaroha334@gmail.com';

Future<void> showPrivacySheet(BuildContext context) =>
    showIosSheet<void>(context, (_) => const PrivacySheet());

class PrivacySheet extends StatefulWidget {
  const PrivacySheet({super.key, this.launcher});

  final Future<bool> Function(Uri)? launcher;

  @override
  State<PrivacySheet> createState() => _PrivacySheetState();
}

class _PrivacySheetState extends State<PrivacySheet> {
  bool _busy = false;
  String? _code;

  Future<void> _requestDeletion() async {
    final api = context.read<ApiClient?>();
    final uid = api?.authUserId?.call();
    if (api == null ||
        uid == null ||
        Uri.tryParse(api.configuredBaseUrl)?.scheme != 'https') {
      await openReferenceUri(context, _deletionPage, launcher: widget.launcher);
      return;
    }

    final store = context.read<AppStore>();
    final family = store.sync.familyCode;
    setState(() => _busy = true);
    String? code;
    try {
      final result = await api.postJson('/privacy/deletion-code', {
        'family': ?family,
        'profile': ?(family == null ? null : store.thisPhoneProfile?.id),
      }, useConfiguredServer: true);
      final value = result['code'];
      if (api.authUserId?.call() == uid &&
          value is String &&
          value.isNotEmpty) {
        code = value;
      }
    } on ApiException {
      // Users can still request deletion without a code.
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _code = code;
    });
    if (code != null) {
      final subject = Uri.encodeComponent('MediRoutine deletion request');
      final body = Uri.encodeComponent('MediRoutine deletion code\n$code');
      final email = Uri(
        scheme: 'mailto',
        path: _privacyEmail,
        query: 'subject=$subject&body=$body',
      );
      try {
        final launcher = widget.launcher;
        if (await (launcher == null ? launchUrl(email) : launcher(email))) {
          return;
        }
      } on Object {
        // The code remains visible so the request can be sent manually.
      }
    }
    if (mounted) {
      await openReferenceUri(context, _deletionPage, launcher: widget.launcher);
    }
  }

  @override
  Widget build(BuildContext context) => ReferenceSheet(
    title: 'Privacy & Medical Data',
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        ListTile(
          key: const Key('read-privacy-policy'),
          leading: const Icon(Icons.policy_outlined),
          title: const UiText('Privacy Policy'),
          trailing: const Icon(Icons.open_in_new),
          onTap: () =>
              openReferenceUri(context, _policy, launcher: widget.launcher),
        ),
        ListTile(
          key: const Key('request-account-deletion'),
          leading: const Icon(Icons.person_remove_outlined),
          title: const UiText('Request account or data deletion'),
          subtitle: const UiText(
            'Send an email request to MediRoutine support.',
          ),
          trailing: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.chevron_right),
          onTap: _busy ? null : _requestDeletion,
        ),
        if (_code case final code?) ...[
          const SizedBox(height: 12),
          const UiText(
            'Keep this code private. Include it when you email MediRoutine support.',
          ),
          const SizedBox(height: 8),
          SelectableText(code, key: const Key('deletion-code')),
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: const UiText('Copy'),
          ),
        ],
      ],
    ),
  );
}
