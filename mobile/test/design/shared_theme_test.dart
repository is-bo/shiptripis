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

/// The bundled fonts are variable: `fontWeight` alone leaves them at their
/// default instance, so a style's `wght` axis must equal its weight.
void _expectWeightAxis(TextStyle style, String name) {
  final axes = style.fontVariations ?? const <FontVariation>[];
  expect(axes.where((v) => v.axis == 'wght').map((v) => v.value), [
    style.fontWeight!.value.toDouble(),
  ], reason: name);
}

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
          (t.headlineSmall!, 24, FontWeight.w700),
          (t.titleLarge!, 20, FontWeight.w600),
          (t.titleMedium!, 16, FontWeight.w600),
          (t.bodyLarge!, 16, FontWeight.w400),
          (t.bodyMedium!, 14, FontWeight.w400),
          (t.bodySmall!, 12, FontWeight.w400),
          (t.labelLarge!, 16, FontWeight.w600),
          (t.labelMedium!, 12, FontWeight.w500),
        ]) {
          final arabic = language == 'ar';
          expect(
            role.fontFamily,
            arabic
                ? 'NotoSansArabic'
                : size >= 20
                ? 'Fraunces'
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
    test('$brightness sets the wght axis with every weight', () {
      for (final language in ['en', 'fr', 'ar']) {
        final t = buildAppTheme(
          brightness: brightness,
          locale: Locale(language),
        ).textTheme;
        final roles = {
          'displayLarge': t.displayLarge!,
          'displayMedium': t.displayMedium!,
          'displaySmall': t.displaySmall!,
          'headlineLarge': t.headlineLarge!,
          'headlineMedium': t.headlineMedium!,
          'headlineSmall': t.headlineSmall!,
          'titleLarge': t.titleLarge!,
          'titleMedium': t.titleMedium!,
          'titleSmall': t.titleSmall!,
          'bodyLarge': t.bodyLarge!,
          'bodyMedium': t.bodyMedium!,
          'bodySmall': t.bodySmall!,
          'labelLarge': t.labelLarge!,
          'labelMedium': t.labelMedium!,
          'labelSmall': t.labelSmall!,
        };
        for (final MapEntry(:key, :value) in roles.entries) {
          _expectWeightAxis(value, '$language $key');
          final axes = value.fontVariations!.map((v) => v.axis).toList();
          expect(
            axes,
            language != 'ar' && value.fontFamily == 'Fraunces'
                ? unorderedEquals(['wght', 'opsz', 'WONK'])
                : ['wght'],
            reason: '$language $key',
          );
        }
        final heavier = t.titleSmall!.weighted(FontWeight.w700);
        expect(heavier.fontWeight, FontWeight.w700);
        _expectWeightAxis(heavier, '$language titleSmall weighted');
        final heading = t.headlineSmall!.weighted(FontWeight.w500);
        _expectWeightAxis(heading, '$language headline weighted');
        expect(
          heading.fontVariations!.map((v) => v.axis),
          unorderedEquals(t.headlineSmall!.fontVariations!.map((v) => v.axis)),
          reason: 'a new weight keeps the optical size and WONK axes',
        );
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

  for (final language in ['en', 'fr', 'ar']) {
    testWidgets('$language type helpers set the wght axis with the weight', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        Theme(
          data: buildAppTheme(
            brightness: Brightness.light,
            locale: Locale(language),
          ),
          child: Builder(
            builder: (inner) {
              context = inner;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      const ink = Color(0xFF000000);
      for (final (name, style, weight) in [
        ('money', AppTypography.money(context), 600),
        ('money w400', AppTypography.money(context, weight: 400), 400),
        ('money w700', AppTypography.money(context, weight: 700), 700),
        ('heroMoney', AppTypography.heroMoney(context), 700),
        ('code', AppTypography.code(color: ink), 600),
        ('code w500', AppTypography.code(color: ink, weight: 500), 500),
        ('stamp', AppTypography.stamp(context, color: ink), 700),
        ('dataLabel', AppTypography.dataLabel(context), 500),
        ('dataLabel w700', AppTypography.dataLabel(context, weight: 700), 700),
        ('timer', AppTypography.timer(context), 600),
      ]) {
        expect(style.fontWeight!.value, weight, reason: name);
        _expectWeightAxis(style, '$language $name');
      }
    });
  }

  test('weights outside typography.dart go through weighted()', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.uri.pathSegments.contains('typography.dart') &&
            file.readAsStringSync().contains('fontWeight:'))
          file.path,
    ];
    expect(offenders, isEmpty, reason: 'use TextStyle.weighted()');
  });
}
