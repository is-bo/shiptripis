import 'package:flutter/material.dart';

abstract final class AppFonts {
  static const display = 'Fraunces';
  static const sans = 'DMSans';
  static const arabic = 'NotoSansArabic';
  static const arabicDisplay = 'ElMessiri';
  static const fallback = [arabic];
}

abstract final class AppTypography {
  static const _digits = [
    FontFeature.tabularFigures(),
    FontFeature.slashedZero(),
  ];

  /// The one number a page asks for: "5 kg".
  static const quantity = 56.0;

  /// The one sentence of a page that ends something: "It arrived".
  static const moment = 38.0;

  /// The title a page opens with.
  static const title = 30.0;
  static const page = 24.0;
  static const section = 20.0;
  static const button = 17.0;
  static const body = 16.0;
  static const secondary = 14.5;
  static const small = 14.0;
  static const label = 13.0;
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
      height: height,
      color: onSurface,
      letterSpacing: 0,
    );
    TextStyle headingRole(double size, FontWeight weight, double height) {
      final base = role(size, weight, height);
      if (arabic) {
        return base.copyWith(
          fontFamily: AppFonts.arabicDisplay,
          fontFamilyFallback: const [AppFonts.arabic, AppFonts.sans],
        );
      }
      return base.copyWith(
        fontFamily: AppFonts.display,
        fontFamilyFallback: const [AppFonts.sans, AppFonts.arabic],
        fontVariations: [
          FontVariation.opticalSize(size),
          const FontVariation('WONK', 1),
        ],
        letterSpacing: -size * 0.018,
      );
    }

    // Arabic letters stand taller than their size says, so they get more line.
    final tight = arabic ? 1.38 : 1.15;
    final big = headingRole(moment, FontWeight.w600, tight);
    final opening = headingRole(title, FontWeight.w600, tight);
    final heading = headingRole(page, FontWeight.w600, arabic ? 1.38 : 1.25);
    final subheading = headingRole(
      section,
      FontWeight.w600,
      arabic ? 1.4 : 1.3,
    );
    final strong = role(body, FontWeight.w600, 1.35);
    final quiet = role(small, FontWeight.w400, 1.4);
    return TextTheme(
      displayLarge: big,
      displayMedium: big,
      displaySmall: big,
      headlineLarge: opening,
      headlineMedium: opening,
      headlineSmall: heading,
      titleLarge: subheading,
      titleMedium: strong,
      titleSmall: strong,
      bodyLarge: role(body, FontWeight.w400, 1.45),
      bodyMedium: role(secondary, FontWeight.w400, 1.45),
      bodySmall: quiet,
      labelLarge: strong,
      labelMedium: role(label, FontWeight.w600, 1.3),
      labelSmall: role(caption, FontWeight.w400, 1.4),
    );
  }

  static TextStyle heroMoney(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.displaySmall!.copyWith(
        color: color,
        fontFamily: AppFonts.display,
        fontFamilyFallback: const [AppFonts.sans, AppFonts.arabic],
        fontFeatures: _digits,
      );

  /// A clock time or another figure a card is about.
  static TextStyle figure(BuildContext context, {Color? color}) =>
      money(context, color: color, size: page, weight: 700);

  static TextStyle money(
    BuildContext context, {
    Color? color,
    double size = body,
    int weight = 600,
  }) => Theme.of(context).textTheme.titleMedium!.copyWith(
    color: color,
    fontSize: size,
    fontWeight: FontWeight(weight),
    fontFeatures: _digits,
  );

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
    fontFeatures: _digits,
    height: 1.3,
  );

  static TextStyle eyebrow(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.labelMedium!.copyWith(color: color);

  static TextStyle stamp(BuildContext context, {required Color color}) =>
      eyebrow(context, color: color).copyWith(fontWeight: FontWeight.w700);

  static TextStyle dataLabel(
    BuildContext context, {
    Color? color,
    int weight = 500,
  }) => eyebrow(
    context,
    color: color,
  ).copyWith(fontFeatures: _digits, fontWeight: FontWeight(weight));
}
