import 'package:flutter/material.dart';

abstract final class AppFonts {
  static const display = 'Fraunces';
  static const sans = 'DMSans';
  static const arabic = 'NotoSansArabic';
  static const fallback = [arabic];
}

abstract final class AppTypography {
  static const _digits = [
    FontFeature.tabularFigures(),
    FontFeature.slashedZero(),
  ];
  static const page = 24.0;
  static const section = 20.0;
  static const body = 16.0;
  static const secondary = 14.0;
  static const caption = 12.0;

  static TextTheme textTheme({
    required Locale locale,
    required Color onSurface,
  }) {
    final arabic = locale.languageCode == 'ar';
    TextStyle role(double size, FontWeight weight, double height) => TextStyle(
      fontFamily: arabic ? AppFonts.arabic : AppFonts.sans,
      fontFamilyFallback: arabic ? const [AppFonts.sans] : AppFonts.fallback,
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation.weight(weight.value.toDouble())],
      height: height,
      color: onSurface,
      letterSpacing: 0,
    );
    TextStyle headingRole(double size, FontWeight weight, double height) {
      final base = role(size, weight, height);
      if (arabic) return base;
      return base.copyWith(
        fontFamily: AppFonts.display,
        fontFamilyFallback: const [AppFonts.sans, AppFonts.arabic],
        fontVariations: [
          ...base.fontVariations!,
          FontVariation.opticalSize(size),
          const FontVariation('WONK', 1),
        ],
        letterSpacing: -size * 0.018,
      );
    }

    final heading = headingRole(page, FontWeight.w700, 1.3);
    final subheading = headingRole(section, FontWeight.w600, 1.35);
    final title = role(body, FontWeight.w600, 1.4);
    final small = role(caption, FontWeight.w400, 1.5);
    return TextTheme(
      displayLarge: heading,
      displayMedium: heading,
      displaySmall: heading,
      headlineLarge: heading,
      headlineMedium: heading,
      headlineSmall: heading,
      titleLarge: subheading,
      titleMedium: title,
      titleSmall: title,
      bodyLarge: role(body, FontWeight.w400, 1.5),
      bodyMedium: role(secondary, FontWeight.w400, 1.5),
      bodySmall: small,
      labelLarge: title,
      labelMedium: role(caption, FontWeight.w500, 1.4),
      labelSmall: small,
    );
  }

  static TextStyle heroMoney(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.titleMedium!
          .copyWith(color: color, fontSize: page, fontFeatures: _digits)
          .weighted(FontWeight.w700);

  static TextStyle money(
    BuildContext context, {
    Color? color,
    double size = body,
    int weight = 600,
  }) => Theme.of(context).textTheme.titleMedium!
      .copyWith(color: color, fontSize: size, fontFeatures: _digits)
      .weighted(FontWeight(weight));

  static TextStyle timer(
    BuildContext context, {
    Color? color,
    double size = body,
  }) => money(context, color: color, size: size);

  static TextStyle code({
    required Color color,
    double size = page,
    int weight = 600,
  }) => TextStyle(
    fontFamily: AppFonts.sans,
    fontFamilyFallback: AppFonts.fallback,
    color: color,
    fontSize: size,
    fontWeight: FontWeight(weight),
    fontVariations: [FontVariation.weight(weight.toDouble())],
    fontFeatures: _digits,
    height: 1.3,
  );

  static TextStyle eyebrow(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.labelMedium!.copyWith(color: color);

  static TextStyle stamp(BuildContext context, {required Color color}) =>
      eyebrow(context, color: color).weighted(FontWeight.w700);

  static TextStyle dataLabel(
    BuildContext context, {
    Color? color,
    int weight = 500,
  }) => eyebrow(
    context,
    color: color,
  ).copyWith(fontFeatures: _digits).weighted(FontWeight(weight));
}

extension AppTextWeight on TextStyle {
  /// Changes the weight of a theme style. The bundled fonts are variable, and
  /// Flutter does not move their `wght` axis from [fontWeight], so the axis is
  /// set with it.
  TextStyle weighted(FontWeight weight) => copyWith(
    fontWeight: weight,
    fontVariations: [
      ...?fontVariations?.where((v) => v.axis != 'wght'),
      FontVariation.weight(weight.value.toDouble()),
    ],
  );
}
