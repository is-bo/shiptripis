/// Gate screenshots for the fixed-price screens (FP): 360 px, English and
/// Arabic. Off unless the run passes `--dart-define=FP_SCREENSHOTS=true`.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const fpScreenshots = bool.fromEnvironment('FP_SCREENSHOTS');

/// Real fonts, so the pictures show the app's type instead of test boxes.
void loadFpScreenshotFonts() {
  if (!fpScreenshots) return;
  setUpAll(() async {
    for (final (family, file) in [
      ('Fraunces', 'assets/fonts/Fraunces-Variable.ttf'),
      ('DMSans', 'assets/fonts/DMSans-Variable.ttf'),
      ('NotoSansArabic', 'assets/fonts/NotoSansArabic-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });
}

Future<void> saveFpScreenshot(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  if (!fpScreenshots) return;
  await tester.runAsync(() async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('../docs/screenshots/fp/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
