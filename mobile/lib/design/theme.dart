/// Builds the Material [ThemeData] the app runs on.
///
/// Two things happen here that matter:
///
/// 1. The semantic tokens are mapped onto Material's own `ColorScheme` roles,
///    so stock Material widgets — snackbars, dialogs, switches, chips, date
///    pickers — come out in the product's colours without being restyled one
///    at a time. Anything not restyled below still looks like ShipTrip.
/// 2. [AppTheme] is registered as a theme extension, so the semantic tokens
///    travel with brightness. A widget reading `context.colors.attention`
///    gets the light or dark terracotta automatically.
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';
import 'typography.dart';

ThemeData buildAppTheme({
  required Brightness brightness,
  required Locale locale,
}) {
  final isDark = brightness == Brightness.dark;
  final c = isDark ? AppColorScheme.dark : AppColorScheme.light;
  final ext = isDark ? AppTheme.darkExtension : AppTheme.lightExtension;
  final text = AppTypography.textTheme(onSurface: c.textPrimary);

  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.brandInk,
    onPrimary: isDark ? c.brand : c.onBrand,
    primaryContainer: c.brandSoft,
    onPrimaryContainer: c.brandStrong,
    secondary: c.attention,
    onSecondary: isDark ? const Color(0xFF2A1206) : Colors.white,
    secondaryContainer: c.attentionSoft,
    onSecondaryContainer: c.onAttentionSoft,
    tertiary: c.info,
    onTertiary: isDark ? c.canvas : Colors.white,
    tertiaryContainer: c.infoSoft,
    onTertiaryContainer: c.onInfoSoft,
    error: c.danger,
    onError: isDark ? c.canvas : Colors.white,
    errorContainer: c.dangerSoft,
    onErrorContainer: c.onDangerSoft,
    surface: c.surface,
    onSurface: c.textPrimary,
    surfaceContainerLowest: c.surface,
    surfaceContainerLow: c.canvas,
    surfaceContainer: c.surfaceSunken,
    surfaceContainerHigh: c.surfaceSunken,
    surfaceContainerHighest: c.surfaceSunken,
    onSurfaceVariant: c.textSecondary,
    outline: c.hairlineStrong,
    outlineVariant: c.hairline,
    inverseSurface: c.surfaceInverse,
    onInverseSurface: c.textOnInverse,
    inversePrimary: isDark
        ? AppColorScheme.light.brand
        : AppColorScheme.dark.brand,
    scrim: c.scrim,
    shadow: Colors.black,
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: AppFonts.sans,
    fontFamilyFallback: AppFonts.fallback,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.canvas,
    canvasColor: c.canvas,
    extensions: [ext],
    textTheme: text,
    primaryTextTheme: text,
    splashFactory: InkSparkle.splashFactory,

    // Material's default is a tinted overlay that shifts every card a little
    // toward primary as it elevates. The palette here already separates
    // surfaces deliberately, so the automatic tint only muddies it.
    applyElevationOverlayColor: false,

    appBarTheme: AppBarTheme(
      backgroundColor: c.canvas,
      foregroundColor: c.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.headlineSmall,
      systemOverlayStyle: isDark
          ? SystemUiOverlayStyle.light.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            )
          : SystemUiOverlayStyle.dark.copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
            ),
    ),

    dividerTheme: DividerThemeData(color: c.hairline, thickness: 1, space: 1),

    cardTheme: CardThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: AppSpace.cardMargin,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.card,
        // Paper has an edge. Without the hairline a parchment card on a
        // parchment ground has nothing to separate it but a shadow, and the
        // whole screen goes soft.
        side: BorderSide(color: c.hairline),
      ),
    ),

    // Transient feedback. Floating so it clears the navigation bar; the shell
    // additionally lifts it above the bar via `AppSnack`.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: c.surfaceInverse,
      contentTextStyle: text.bodyMedium?.copyWith(color: c.textOnInverse),
      actionTextColor: isDark ? AppColorScheme.light.brand : c.brandStrong,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.rMd),
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.sm,
      ),
      elevation: 0,
    ),

    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.rXl),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium?.copyWith(color: c.textSecondary),
    ),

    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      showDragHandle: true,
      dragHandleColor: c.hairlineStrong,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      clipBehavior: Clip.antiAlias,
    ),

    // Fields are drawn on the sunken surface with no fill-on-focus flicker;
    // focus is carried by the border and by the focus ring, both of which stay
    // visible for keyboard users.
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      // Paper, not a sunken well. The original ShipTrip field sat *on* the
      // parchment as a lighter card with a hairline; an inset grey trough is
      // the single change that made the forms read as a generic Material app.
      fillColor: c.surfaceRaised,
      hintStyle: text.bodyMedium?.copyWith(color: c.textTertiary),
      labelStyle: text.bodyMedium?.copyWith(color: c.textSecondary),
      floatingLabelStyle: text.labelMedium?.copyWith(color: c.brandInk),
      errorStyle: text.bodySmall?.copyWith(color: c.danger),
      helperStyle: text.bodySmall?.copyWith(color: c.textTertiary),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.lg,
      ),
      border: const OutlineInputBorder(
        borderRadius: AppRadius.rMd,
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: AppRadius.rMd,
        borderSide: BorderSide(color: c.hairline),
      ),
      // Focus is ink rather than emerald: on parchment, a dark rule reads as
      // "this line is live" the way a filled-in form does, and it keeps
      // emerald reserved for meaning rather than for state.
      focusedBorder: OutlineInputBorder(
        borderRadius: AppRadius.rMd,
        borderSide: BorderSide(color: c.textPrimary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: AppRadius.rMd,
        borderSide: BorderSide(color: c.danger),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: AppRadius.rMd,
        borderSide: BorderSide(color: c.danger, width: 2),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: AppRadius.rMd,
        borderSide: BorderSide(color: c.hairline),
      ),
    ),

    // Ink, and a full pill. Both are original ShipTrip: the primary action is
    // a dark lozenge on parchment, which is why the sun accent can mean
    // "this one, above all" on the two screens that use it. An emerald
    // rounded-rectangle primary is a different product.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.surfaceInverse,
        foregroundColor: c.textOnInverse,
        disabledBackgroundColor: c.neutralSoft,
        disabledForegroundColor: c.textTertiary,
        minimumSize: const Size(
          AppSpace.minTapTarget,
          AppSpace.minTapTarget + AppSpace.sm,
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.x3l),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
        textStyle: text.labelLarge,
        elevation: 0,
      ),
    ),

    // The ghost button: same pill, hairline instead of a fill.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textPrimary,
        disabledForegroundColor: c.textTertiary,
        side: BorderSide(color: c.hairlineStrong, width: 1.4),
        minimumSize: const Size(
          AppSpace.minTapTarget,
          AppSpace.minTapTarget + AppSpace.sm,
        ),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.x3l),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
        textStyle: text.labelLarge,
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.textPrimary,
        disabledForegroundColor: c.textTertiary,
        minimumSize: const Size.square(AppSpace.minTapTarget),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.button),
        textStyle: text.labelLarge,
      ),
    ),

    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.textSecondary,
        minimumSize: const Size.square(AppSpace.minTapTarget),
        shape: const CircleBorder(),
      ),
    ),

    iconTheme: IconThemeData(color: c.textSecondary, size: 22),

    // A selected chip is the brand fill with ink text, not the faint tint it
    // used to be: a choice has to read as chosen at a glance. The states are
    // resolved here rather than at each ChoiceChip, so every chip in the app
    // answers the same way.
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return c.neutralSoft;
        return states.contains(WidgetState.selected)
            ? c.brand
            : c.surfaceSunken;
      }),
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color:
              states.contains(WidgetState.selected) &&
                  !states.contains(WidgetState.disabled)
              ? c.brandInk
              : c.hairline,
        ),
      ),
      labelStyle: text.labelMedium!.copyWith(
        color: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return c.textTertiary;
          return states.contains(WidgetState.selected)
              ? c.onBrand
              : c.textPrimary;
        }),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.rPill),
      showCheckmark: false,
    ),

    listTileTheme: ListTileThemeData(
      iconColor: c.textSecondary,
      textColor: c.textPrimary,
      titleTextStyle: text.titleSmall,
      subtitleTextStyle: text.bodySmall?.copyWith(color: c.textSecondary),
      minVerticalPadding: AppSpace.md,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.rMd),
    ),

    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.onBrand : c.surface,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.brand : c.neutralSoft,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.brandInk : c.hairlineStrong,
      ),
    ),

    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.brandInk,
      linearTrackColor: c.neutralSoft,
      circularTrackColor: c.neutralSoft,
      linearMinHeight: 4,
    ),

    tabBarTheme: TabBarThemeData(
      labelColor: c.textPrimary,
      unselectedLabelColor: c.textTertiary,
      labelStyle: text.labelLarge,
      unselectedLabelStyle: text.labelLarge,
      indicatorColor: c.brandInk,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: c.hairline,
      overlayColor: WidgetStatePropertyAll(c.brandSoft.withValues(alpha: 0.5)),
    ),

    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.surfaceInverse,
        borderRadius: AppRadius.rSm,
      ),
      textStyle: text.bodySmall?.copyWith(color: c.textOnInverse),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
    ),

    // A visible focus ring is the difference between "keyboard accessible" and
    // "keyboard accessible on paper".
    focusColor: c.focus.withValues(alpha: 0.14),
    highlightColor: c.brandSoft.withValues(alpha: 0.4),

    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        // Cupertino on iOS keeps the left-edge back gesture alive, which is
        // muscle memory an Android-flavoured transition would silently break.
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      },
    ),
  );
}
