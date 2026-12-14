import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/i18n/ui_text.dart';
import 'package:provider/provider.dart';

import '../../core/api/api_client.dart';
import '../../core/sync/sync_service.dart';
import '../../core/theme/app_theme.dart';

String? shortFamilyCode(String text) {
  final value = text.trim();
  return RegExp(r'^[0-9]{6}$').hasMatch(value) ? value : null;
}

Future<String?> showFamilyInvite(
  BuildContext context, {
  String? family,
  String? invite,
}) {
  final api = context.read<ApiClient>();
  return showDialog<String>(
    context: context,
    builder: (_) =>
        FamilyInviteDialog(api: api, family: family, invite: invite),
  );
}

class FamilyInviteDialog extends StatefulWidget {
  const FamilyInviteDialog({
    super.key,
    required this.api,
    this.family,
    this.invite,
  }) : assert((family == null) != (invite == null));

  final ApiClient api;
  final String? family;
  final String? invite;

  @override
  State<FamilyInviteDialog> createState() => _FamilyInviteDialogState();
}

class _FamilyInviteDialogState extends State<FamilyInviteDialog> {
  late String? _code = widget.invite;
  String? _check;
  String? _error;
  bool _busy = false;
  bool _approved = false;
  Timer? _poll;

  bool get _sending => widget.family != null;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
    String path,
    Map<String, String> body,
  ) => widget.api.postJson(
    '/family/invite/$path',
    body,
    useConfiguredServer: true,
  );

  Future<void> _start() => _run(() async {
    final result = _sending
        ? await _request('create', {'family': widget.family!})
        : await _request('request', {'code': widget.invite!});
    if (!mounted) return;
    if (_sending) {
      _code = shortFamilyCode(result['code'] as String? ?? '');
      if (_code == null) {
        throw const ApiException('The invite could not be created.');
      }
    } else {
      _readStatus(result);
    }
    if (_approved) return;
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(seconds: 6),
      (_) => unawaited(_refresh()),
    );
  });

  Future<void> _refresh() => _run(() async {
    final result = await _request('status', {'code': _code!});
    if (mounted) _readStatus(result);
  });

  Future<void> _approve() => _run(() async {
    final result = await _request('approve', {
      'code': _code!,
      'check': _check!,
    });
    if (mounted) _readStatus(result);
  });

  void _readStatus(Map<String, dynamic> result) {
    _check = result['check'] as String?;
    _approved = result['state'] == 'approved';
    if (!_approved) return;
    _poll?.cancel();
    if (!_sending) {
      final family = normalizeFamilyCode(result['familyCode'] as String? ?? '');
      if (family == null) {
        throw const ApiException('The invite could not be verified.');
      }
      Navigator.of(context).pop(family);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (error) {
      _error = error.message;
      if (error.statusCode == 404) {
        _poll?.cancel();
        _check = null;
        _code = null;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final code = _code;
    final check = _check;
    return AlertDialog(
      title: const UiText('6-digit family invite'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (code != null && _sending) ...[
            SelectableText(
              code,
              key: const Key('short-family-code'),
              style: mono(30, FontWeight.w800, p.text),
            ),
            const SizedBox(height: 8),
            const UiText(
              'Enter this code on the other phone within 5 minutes.',
            ),
          ],
          if (_approved)
            const UiText('Join approved.')
          else if (check != null) ...[
            const SizedBox(height: 10),
            UiText(
              _sending
                  ? 'Approve only if this check matches the other phone.'
                  : 'Show this check to the person who invited you.',
            ),
            Text(check, style: mono(24, FontWeight.w700, p.text)),
          ] else if (code != null && _error == null)
            const UiText('Waiting for the other phone.'),
          if (_busy && code == null) const LinearProgressIndicator(),
          if (_error != null) ...[
            const SizedBox(height: 8),
            UiText(_error!, style: TextStyle(color: p.accent)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: UiText(_approved ? 'Done' : 'Close'),
        ),
        if (_sending && code != null)
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: const UiText('Copy'),
          ),
        if (_sending && check != null && !_approved)
          TextButton(
            key: const Key('approve-short-family-invite'),
            onPressed: _busy ? null : _approve,
            child: const UiText('Approve join'),
          ),
      ],
    );
  }
}
