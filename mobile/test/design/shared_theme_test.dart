import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/theme.dart';
import 'package:shiptrip/design/tokens.dart';
import 'package:shiptrip/design/typography.dart';

import '../support/harness.dart';

void main() {
  testWidgets('large choices wrap and retain 48 dp targets in a narrow form', (
    tester,
  ) async {
    await pumpApp(
      tester,
      Scaffold(
        body: IntrinsicHeight(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppSegmentedChoice<int>(
                options: const [
                  AppChoice(value: 0, label: 'Actives'),
                  AppChoice(value: 1, label: 'Votre attention'),
                  AppChoice(value: 2, label: 'Historique'),
                ],
                selected: 0,
                onSelect: (_) {},
              ),
              AppButton(label: 'Continuer', onPressed: () {}),
            ],
          ),
        ),
      ),
      locale: const Locale('fr'),
      device: const DeviceProfile(
        name: 'large',
        size: Size(360, 800),
        textScale: 1.6,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Historique')).dy,
      greaterThan(tester.getBottomLeft(find.text('Votre attention')).dy),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  });

  // The bundled fonts are variable. The engine sets their weight axis from
  // fontWeight unless a style pins it, and a pinned axis would ignore the
  // phone's Bold Text setting, so no style may pin it.
  test('no style pins the variable weight axis', () {
    for (final brightness in Brightness.values) {
      for (final language in ['en', 'fr', 'ar']) {
        final t = buildAppTheme(
          brightness: brightness,
          locale: Locale(language),
        ).textTheme;
        for (final role in [
          t.displayLarge!,
          t.headlineSmall!,
          t.titleLarge!,
          t.titleMedium!,
          t.bodyLarge!,
          t.bodyMedium!,
          t.bodySmall!,
          t.labelLarge!,
          t.labelMedium!,
          t.labelSmall!,
        ]) {
          final axes = [for (final v in role.fontVariations ?? []) v.axis];
          expect(role.fontWeight, isNotNull);
          expect(
            axes,
            role.fontFamily == AppFonts.display ? ['opsz', 'WONK'] : isEmpty,
          );
        }
      }
    }
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      expect(
        source.contains('FontVariation.weight'),
        isFalse,
        reason: entity.path,
      );
      expect(
        source.contains(RegExp(r'''['"]wght['"]''')),
        isFalse,
        reason: entity.path,
      );
    }
  });

  for (final language in ['en', 'ar']) {
    testWidgets('Bold Text makes theme and helper text bold ($language)', (
      tester,
    ) async {
      late List<TextStyle> styles;
      await pumpApp(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(boldText: true),
            child: Builder(
              builder: (context) {
                styles = [
                  Theme.of(context).textTheme.bodyLarge!,
                  Theme.of(context).textTheme.headlineSmall!,
                  AppTypography.money(context),
                  AppTypography.code(color: Colors.black),
                ];
                return Column(
                  children: [
                    for (final (i, style) in styles.indexed)
                      Text('$i', style: style),
                  ],
                );
              },
            ),
          ),
        ),
        locale: Locale(language),
      );
      for (final i in Iterable<int>.generate(styles.length)) {
        final drawn = tester
            .widget<RichText>(
              find.descendant(
                of: find.text('$i'),
                matching: find.byType(RichText),
              ),
            )
            .text
            .style!;
        expect(drawn.fontWeight, FontWeight.bold, reason: '$i');
        expect(
          [for (final v in drawn.fontVariations ?? []) v.axis],
          isNot(contains('wght')),
          reason: '$i',
        );
      }
    });
  }

  for (final brightness in Brightness.values) {
    final theme = buildAppTheme(
      brightness: brightness,
      locale: const Locale('ar'),
    );
    test('$brightness uses the bundled type scale and Arabic fallback', () {
      for (final language in ['en', 'fr', 'ar']) {
        final t = buildAppTheme(
          brightness: brightness,
          locale: Locale(language),
        ).textTheme;
        for (final (role, size, weight) in [
          (t.displayLarge!, 38, FontWeight.w600),
          (t.headlineLarge!, 30, FontWeight.w600),
          (t.headlineSmall!, 24, FontWeight.w600),
          (t.titleLarge!, 20, FontWeight.w600),
          (t.titleMedium!, 16, FontWeight.w600),
          (t.bodyLarge!, 16, FontWeight.w400),
          (t.bodyMedium!, 14.5, FontWeight.w400),
          (t.bodySmall!, 14, FontWeight.w400),
          (t.labelLarge!, 16, FontWeight.w600),
          (t.labelMedium!, 13, FontWeight.w600),
        ]) {
          final arabic = language == 'ar';
          expect(
            role.fontFamily,
            size >= 20
                ? (arabic ? 'ElMessiri' : 'Fraunces')
                : arabic
                ? 'NotoSansArabic'
                : 'DMSans',
          );
          expect(
            role.fontFamilyFallback,
            contains(arabic ? 'DMSans' : 'NotoSansArabic'),
          );
          expect(role.fontSize, size);
          expect(role.fontWeight, weight);
        }
      }
    });
    test('$brightness text and status pairs meet AA for normal text', () {
      final c = brightness == Brightness.dark
          ? AppColorScheme.dark
          : AppColorScheme.light;
      final scheme = theme.colorScheme;
      for (final (ink, background) in [
        for (final surface in [
          c.canvas,
          c.surface,
          c.surfaceRaised,
          c.surfaceSunken,
        ])
          for (final color in [
            c.textPrimary,
            c.textSecondary,
            c.textTertiary,
            c.brandInk,
            c.success,
            c.attention,
            c.danger,
            c.waiting,
            c.info,
          ])
            (color, surface),
        (c.onAccent, c.accent),
        (c.onBrand, c.brand),
        (c.textOnInverse, c.surfaceInverse),
        (c.onSuccessSoft, c.successSoft),
        (c.onDangerSoft, c.dangerSoft),
        (c.onAttentionSoft, c.attentionSoft),
        (c.onWaitingSoft, c.waitingSoft),
        (c.onInfoSoft, c.infoSoft),
        (c.onNeutralSoft, c.neutralSoft),
        (scheme.onPrimary, scheme.primary),
        (scheme.onSecondary, scheme.secondary),
        (scheme.onTertiary, scheme.tertiary),
        (scheme.onError, scheme.error),
      ]) {
        final a = ink.computeLuminance(), b = background.computeLuminance();
        expect(
          (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05),
          greaterThanOrEqualTo(4.5),
          reason: '$ink on $background',
        );
      }
    });
  }
}
