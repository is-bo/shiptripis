/// UX redesign screenshots: 360 px, English and Arabic. Off unless the run
/// passes `--dart-define=UX_SCREENSHOTS=true`.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const uxScreenshots = bool.fromEnvironment('UX_SCREENSHOTS');

/// Real fonts, so the pictures show the app's type instead of test boxes.
void loadUxScreenshotFonts() {
  if (uxScreenshots) loadAppFonts();
}

/// For a test of what fits: the boxes a test draws by default are far wider
/// than the app's letters.
void loadAppFonts() {
  setUpAll(() async {
    for (final (family, file) in [
      ('Fraunces', 'assets/fonts/Fraunces-Variable.ttf'),
      ('DMSans', 'assets/fonts/DMSans-Variable.ttf'),
      ('NotoSansArabic', 'assets/fonts/NotoSansArabic-Variable.ttf'),
      ('ElMessiri', 'assets/fonts/ElMessiri-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(file))).load();
    }
  });
}

Future<void> saveUxScreenshot(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  if (!uxScreenshots) return;
  // Asset images (the Wassla mark) decode off the fake clock; without this
  // the picture is taken before they paint.
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pump();
  await tester.runAsync(() async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('build/screenshots/ux/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
