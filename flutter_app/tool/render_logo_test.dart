// Renders the code-drawn logo (lib/core/widgets/app_logo.dart) to PNG files:
//   flutter test tool/render_logo_test.dart
// Writes the Android launcher icons (legacy + adaptive foreground), web icons and
// assets/brand/ previews. Run again after changing the logo.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/widgets/app_logo.dart';

Future<void> _loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

Future<void> _render(
  WidgetTester tester,
  Widget child,
  Size logical,
  int pixels,
  String path, {
  Color? background,
}) async {
  final key = GlobalKey();
  tester.view.physicalSize = logical;
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Nunito'),
      home: Scaffold(
        backgroundColor: background ?? Colors.transparent,
        body: Center(
          child: RepaintBoundary(key: key, child: child),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(
      pixelRatio: pixels / boundary.size.width,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File(path)..createSync(recursive: true);
    file.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('render logo files', (tester) async {
    await _loadFonts();
    addTearDown(tester.view.reset);
    const res = 'android/app/src/main/res';
    // Legacy launcher icon (tile included), per density.
    for (final (dir, px) in [
      ('mdpi', 48),
      ('hdpi', 72),
      ('xhdpi', 96),
      ('xxhdpi', 144),
      ('xxxhdpi', 192),
    ]) {
      await _render(
        tester,
        const AppLogo(size: 512),
        const Size(512, 512),
        px,
        '$res/mipmap-$dir/ic_launcher.png',
      );
      // Adaptive icon foreground: 108dp canvas, art in the safe zone, no tile.
      await _render(
        tester,
        const AppLogo(size: 512, tile: false),
        const Size(512, 512),
        (px * 108 / 48).round(),
        '$res/drawable-$dir/ic_launcher_foreground.png',
      );
    }
    // Web icons and favicon.
    for (final (name, px) in [
      ('web/icons/Icon-192.png', 192),
      ('web/icons/Icon-512.png', 512),
      ('web/favicon.png', 32),
    ]) {
      await _render(tester, const AppLogo(size: 512), const Size(512, 512), px, name);
    }
    for (final (name, px) in [
      ('web/icons/Icon-maskable-192.png', 192),
      ('web/icons/Icon-maskable-512.png', 512),
    ]) {
      await _render(
        tester,
        const AppLogo(size: 512, tile: false),
        const Size(512, 512),
        px,
        name,
        background: const Color(0xFFF1F2F8),
      );
    }
    // Brand previews: the icon alone and the full logo with the wordmark.
    await _render(
      tester,
      const AppLogo(size: 512),
      const Size(512, 512),
      1024,
      'assets/brand/logo_icon_1024.png',
    );
    await _render(
      tester,
      const Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppLogo(size: 300),
            SizedBox(height: 24),
            AppWordmark(size: 44),
          ],
        ),
      ),
      const Size(500, 560),
      1000,
      'assets/brand/logo_full.png',
      background: const Color(0xFFF1F2F8),
    );
  });
}
