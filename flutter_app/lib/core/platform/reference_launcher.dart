import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// External source links/dialer only; no API or eligibility verification occurs.
Future<void> openReferenceUri(
  BuildContext context,
  Uri uri, {
  Future<bool> Function(Uri)? launcher,
}) async {
  bool opened = false;
  try {
    opened = await (launcher ?? launchUrl)(uri);
  } catch (_) {
    /* show an explicit failure */
  }
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Unable to open ${uri.scheme == 'tel' ? 'dialer: ${uri.path}' : uri.toString()}',
        ),
      ),
    );
  }
}
