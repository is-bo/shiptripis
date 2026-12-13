import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/theme.dart';
import 'package:shiptrip/design/tokens.dart';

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
