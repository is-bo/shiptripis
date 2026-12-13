import 'package:flutter/material.dart';

abstract final class AppFonts {
  static const sans = 'Inter';
  static const fallback = ['NotoSansArabic'];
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

  static TextTheme textTheme({required Color onSurface}) {
    TextStyle role(double size, FontWeight weight, double height) => TextStyle(
      fontFamily: AppFonts.sans,
      fontFamilyFallback: AppFonts.fallback,
      fontSize: size,
      fontWeight: weight,
      height: height,
      color: onSurface,
      letterSpacing: 0,
    );
    final heading = role(page, FontWeight.w700, 1.3);
    final subheading = role(section, FontWeight.w600, 1.35);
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

  static TextStyle heroMoney(BuildContext context, {Color? color}) => Theme.of(
    context,
  ).textTheme.displayMedium!.copyWith(color: color, fontFeatures: _digits);

  static TextStyle money(
    BuildContext context, {
    Color? color,
    double size = body,
    double weight = 600,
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
    double weight = 600,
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

  static TextStyle monoLabel(
    BuildContext context, {
    Color? color,
    double size = caption,
    double weight = 500,
    double tracking = 0,
  }) => eyebrow(context, color: color).copyWith(
    fontFeatures: _digits,
    fontWeight: FontWeight(weight),
    fontSize: size,
    letterSpacing: tracking,
  );
}
