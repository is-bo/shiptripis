/// ShipTrip design tokens.
///
/// Every colour, radius, space and duration the product uses lives here as a
/// *semantic* token — `surface`, `danger`, `moneyPositive` — never as a raw
/// hex at the call site. Screens read them through [AppTheme.of], which
/// resolves the active [ThemeData], so a widget cannot accidentally hard-code
/// a light-mode colour into a dark-mode build.
///
/// The palette is ivory, navy and white: an ivory page, white cards with a
/// hairline, navy buttons and headings. Yellow is kept for the route and one
/// accent per screen, green for what is done, terracotta for what is late or
/// needs the person, blue for links and what is under way. Every text pair
/// clears WCAG AA, which `shared_theme_test` holds.
library;

// The ramps below are complete scales on purpose: a new semantic token should
// be picked from an existing step rather than by inventing a colour next to
// one. Some steps therefore have no consumer yet, which is the point.
// ignore_for_file: unused_field

import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// Raw ramps. Private on purpose: nothing outside this file may name a hex.
// ---------------------------------------------------------------------------

class _Ramp {
  const _Ramp._();

  // Ink — the text and structure ramp, anchored on the original ShipTrip
  // values rather than re-derived. `ink0`, `ink2` and `ink4` are literally the
  // original `ink`, `inkSoft` and `inkMute`; the steps between them exist so a
  // new token can be picked off the scale instead of invented next to it.
  //
  // The original ink is a warmer, softer navy than a neutral near-black, and
  // because it is the most-used colour in the app, getting it wrong shifts the
  // temperature of every screen at once. It was wrong here, and this is the
  // fix.
  static const ink0 = Color(0xFF0E1F2C);
  static const ink1 = Color(0xFF1B2E3C);
  static const ink2 = Color(0xFF2A3B49);
  static const ink3 = Color(0xFF525E69);
  static const ink4 = Color(0xFF6B7785);
  static const ink5 = Color(0xFFA9B3BD);

  // Wassla identity; emerald below remains reserved for functional states.
  static const navy = Color(0xFF042D49);
  static const midnight = Color(0xFF021E33);
  static const navySoft = Color(0xFFE6EDF2);
  static const ivory = Color(0xFFF8F6F1);

  // Emerald — success and transport states, independent of the brand.
  static const emerald0 = Color(0xFF042F28);
  static const emerald1 = Color(0xFF0A4A40);
  static const emerald2 = Color(0xFF0B5D4B);
  static const emerald3 = Color(0xFF1C7A6B);
  static const emerald4 = Color(0xFF68CDB2);
  static const emerald5 = Color(0xFFBFE0D9);
  static const emerald6 = Color(0xFFE2F1EB);

  // Terracotta. The original used two of these deliberately and so do we:
  // `clay3` is the bright Saharan orange that fills wax seals, stamps and the
  // halo behind the flying parcel, and `clay2` is the deeper one it printed
  // *words* in. That split is not fussiness — `clay3` on ivory is 2.7:1,
  // which is fine for a shape and unreadable as a sentence.
  static const clay0 = Color(0xFF6E2C0E);
  static const clay1 = Color(0xFF9B4318);
  static const clay2 = Color(0xFFC75E26);
  static const clay3 = Color(0xFFE8763A);
  static const clay4 = Color(0xFFF4B48D);
  static const clay5 = Color(0xFFFCEBE0);

  // Amber — waiting / in-progress / protection window.
  static const amber0 = Color(0xFF6B4A05);
  static const amber1 = Color(0xFF9A6D08);
  static const amber2 = Color(0xFFC98F10);
  static const amber3 = Color(0xFFE2AC2E);
  static const amber4 = Color(0xFFF6DFA4);
  static const amber5 = Color(0xFFFDF5E2);

  // Rust — failure / destructive.
  static const rust0 = Color(0xFF5C1A13);
  static const rust1 = Color(0xFF8C2B20);
  static const rust2 = Color(0xFFB23A2E);
  static const rust3 = Color(0xFFD35F52);
  static const rust4 = Color(0xFFF2BDB6);
  static const rust5 = Color(0xFFFCEDEB);

  // Lapis — informational, and the "flight" transport mode.
  static const lapis0 = Color(0xFF102A4C);
  static const lapis1 = Color(0xFF1D5086);
  static const lapis2 = Color(0xFF2A62A6);
  static const lapis3 = Color(0xFF5A8FCC);
  static const lapis4 = Color(0xFFB6D0EB);
  static const lapis5 = Color(0xFFEAF2FB);

  /// The ferry's mode colour: distinct from flight (blue) and drive (green)
  /// and from every status tone, so a sea leg reads as its own thing on a
  /// route line. The boat glyph carries the meaning; the colour only helps.
  static const plum2 = Color(0xFF6C4A9E);
  static const plum3 = Color(0xFFBFA6EA);

  // Sun — the signature ShipTrip accent. Reserved for the one marquee action
  // on a screen, the selected navigation destination and the sending side of
  // a delivery. It is the colour people remember the app by, so it is never
  // used as a status.
  static const sun0 = Color(0xFFA87A00);
  static const sun1 = Color(0xFFD89E00);
  static const sun2 = Color(0xFFFFCD28);
  static const sun3 = Color(0xFFFFD766);
  static const sun4 = Color(0xFFFFF0C2);

  // Ivory — the ground. White cards with a hairline sit on it.
  static const ivoryDeep = Color(0xFFECE7DC);
  static const ivoryLine = Color(0xFFE9E3D6);

  static const white = Color(0xFFFFFFFF);
  static const black = Color(0xFF000000);
}

// ---------------------------------------------------------------------------
// Semantic palette
// ---------------------------------------------------------------------------

/// The full semantic colour set for one brightness.
///
/// Screens never construct this — they read [AppTheme.of(context).colors].
@immutable
class AppColorScheme {
  const AppColorScheme({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.surfaceInverse,
    required this.hairline,
    required this.hairlineStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textOnInverse,
    required this.brand,
    required this.brandStrong,
    required this.brandSoft,
    required this.onBrand,
    required this.success,
    required this.successSoft,
    required this.onSuccessSoft,
    required this.attention,
    required this.attentionSoft,
    required this.onAttentionSoft,
    required this.waiting,
    required this.waitingSoft,
    required this.onWaitingSoft,
    required this.danger,
    required this.dangerSoft,
    required this.onDangerSoft,
    required this.info,
    required this.infoSoft,
    required this.onInfoSoft,
    required this.neutralSoft,
    required this.onNeutralSoft,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.focus,
    required this.scrim,
    required this.skeleton,
    required this.skeletonSheen,
    required this.modeFlight,
    required this.modeDrive,
    required this.modeSea,
    required this.sending,
    required this.onSending,
    required this.carrying,
    required this.onCarrying,
    required this.ocean,
    required this.star,
    required this.route,
  });

  final Brightness brightness;

  /// App background behind every scaffold.
  final Color canvas;

  /// Default card / sheet / bar fill.
  final Color surface;

  /// A card that must read as lifted off [surface].
  final Color surfaceRaised;

  /// Grouped/inset regions — form groups, code wells, summary blocks.
  final Color surfaceSunken;

  /// High-contrast fill used for the money summary and other "this is the
  /// authoritative number" surfaces.
  final Color surfaceInverse;

  final Color hairline;
  final Color hairlineStrong;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textOnInverse;

  final Color brand;
  final Color brandStrong;
  final Color brandSoft;
  final Color onBrand;

  /// Brand ink on neutral surfaces. Ivory keeps dark-theme text and thin
  /// indicators legible; filled brand surfaces remain the supplied navy.
  Color get brandInk => brightness == Brightness.dark ? _Ramp.ivory : brand;

  /// The fill of a chosen chip or tile. White words sit on it.
  Color get choice => brightness == Brightness.dark ? ocean : brand;

  /// A switch, on and off. White thumb in both themes.
  Color get successFill => _Ramp.emerald3;
  Color get switchOff =>
      brightness == Brightness.dark ? surfaceRaised : hairlineStrong;

  /// The card a sum of money sits on.
  Color get moneyCard =>
      brightness == Brightness.dark ? const Color(0xFF17405F) : brand;

  /// The quiet grounds behind a person's initials.
  List<Color> get people => brightness == Brightness.dark
      ? const [
          Color(0xFF5A4420),
          Color(0xFF1F4A40),
          Color(0xFF413761),
          Color(0xFF5E3423),
        ]
      : const [
          Color(0xFFF6E3C5),
          Color(0xFFD6E8E2),
          Color(0xFFE3DDF0),
          Color(0xFFF7D9CC),
        ];

  /// Terminal-good states: delivered, paid, approved, completed.
  final Color success;
  final Color successSoft;
  final Color onSuccessSoft;

  /// The user must do something: payment required, KYC action, proof rejected.
  final Color attention;
  final Color attentionSoft;
  final Color onAttentionSoft;

  /// Time is passing and nobody is blocked: processing, protection window,
  /// awaiting the counterparty.
  final Color waiting;
  final Color waitingSoft;
  final Color onWaitingSoft;

  /// Failed, cancelled, refunded-against, destructive.
  final Color danger;
  final Color dangerSoft;
  final Color onDangerSoft;

  final Color info;
  final Color infoSoft;
  final Color onInfoSoft;

  /// Inert chips: history, draft, expired.
  final Color neutralSoft;
  final Color onNeutralSoft;

  /// The ShipTrip sun. One marquee action per screen, and the selected
  /// navigation destination. Never a status colour — [waiting] is amber and
  /// they must stay tellable apart.
  final Color accent;
  final Color accentSoft;

  /// Text and icons drawn on [accent]. Ink, not white: sun is far too light
  /// to carry white type at any size.
  final Color onAccent;

  final Color focus;
  final Color scrim;
  final Color skeleton;
  final Color skeletonSheen;

  final Color modeFlight;
  final Color modeDrive;
  final Color modeSea;

  /// The viewer's side of a delivery, so a parcel you send and one you carry
  /// never look alike: the Home tile, the card rail and the side tag. Shapes
  /// and fills only; words on them use [onSending] / [onCarrying].
  final Color sending;
  final Color onSending;
  final Color carrying;
  final Color onCarrying;

  /// The traveling tile and other large blue fills. White words sit on it.
  final Color ocean;

  /// A rating star, readable beside text.
  final Color star;

  /// The traveled part of a route line drawn on the page or a card.
  final Color route;

  static const light = AppColorScheme(
    brightness: Brightness.light,
    canvas: _Ramp.ivory,
    surface: _Ramp.white,
    surfaceRaised: _Ramp.white,
    surfaceSunken: _Ramp.ivoryDeep,
    surfaceInverse: _Ramp.navy,
    hairline: _Ramp.ivoryLine,
    hairlineStrong: Color(0xFFC2C8CC),
    textPrimary: _Ramp.ink0,
    textSecondary: Color(0xFF4B5B68),
    // The lightest ink that still clears 4.5:1 on ivory.
    textTertiary: _Ramp.ink3,
    textOnInverse: _Ramp.white,
    brand: _Ramp.navy,
    brandStrong: _Ramp.midnight,
    brandSoft: _Ramp.navySoft,
    onBrand: _Ramp.white,
    success: _Ramp.emerald2,
    successSoft: _Ramp.emerald6,
    onSuccessSoft: _Ramp.emerald2,
    attention: _Ramp.clay1,
    attentionSoft: _Ramp.clay5,
    onAttentionSoft: _Ramp.clay1,
    waiting: _Ramp.lapis2,
    waitingSoft: _Ramp.lapis5,
    onWaitingSoft: _Ramp.lapis2,
    danger: Color(0xFFB3261E),
    dangerSoft: _Ramp.rust5,
    onDangerSoft: _Ramp.rust0,
    info: _Ramp.lapis2,
    infoSoft: _Ramp.lapis5,
    onInfoSoft: _Ramp.lapis2,
    neutralSoft: _Ramp.ivoryDeep,
    onNeutralSoft: Color(0xFF4B5B68),
    accent: _Ramp.sun2,
    accentSoft: _Ramp.sun4,
    onAccent: _Ramp.ink0,
    focus: _Ramp.lapis2,
    scrim: Color(0x800B1A24),
    skeleton: _Ramp.ivoryDeep,
    skeletonSheen: _Ramp.ivory,
    modeFlight: _Ramp.lapis2,
    modeDrive: _Ramp.emerald3,
    modeSea: _Ramp.plum2,
    sending: _Ramp.sun2,
    onSending: _Ramp.ink0,
    carrying: _Ramp.navy,
    onCarrying: _Ramp.white,
    ocean: _Ramp.lapis1,
    star: Color(0xFFA86400),
    route: Color(0xFFF2B600),
  );

  static const dark = AppColorScheme(
    brightness: Brightness.dark,
    canvas: Color(0xFF091620),
    surface: Color(0xFF142734),
    surfaceRaised: Color(0xFF27414F),
    surfaceSunken: Color(0xFF0F1F2B),
    surfaceInverse: Color(0xFFF2EEE6),
    hairline: Color(0xFF23394A),
    hairlineStrong: Color(0xFF3D5A70),
    textPrimary: Color(0xFFF2EEE6),
    textSecondary: Color(0xFFA9B7C2),
    // Named rather than taken off the ink ramp: the ramp is anchored for a
    // light ground, and its mute step is far too dark to read on this one.
    textTertiary: Color(0xFF9FACB6),
    textOnInverse: _Ramp.ink0,
    brand: _Ramp.navy,
    brandStrong: _Ramp.ivory,
    // A step above the card, not below it: soft brand fills (secondary
    // buttons, chips, own chat bubbles) must lift off a dark surface.
    brandSoft: Color(0xFF1C3850),
    onBrand: _Ramp.white,
    success: _Ramp.emerald4,
    successSoft: Color(0xFF12382F),
    onSuccessSoft: _Ramp.emerald4,
    attention: Color(0xFFF5A06E),
    attentionSoft: Color(0xFF42230F),
    onAttentionSoft: Color(0xFFF5A06E),
    waiting: Color(0xFF8FBDF0),
    waitingSoft: Color(0xFF17324A),
    onWaitingSoft: Color(0xFF8FBDF0),
    danger: Color(0xFFFF9B90),
    dangerSoft: Color(0xFF361310),
    onDangerSoft: _Ramp.rust4,
    info: Color(0xFF8FBDF0),
    infoSoft: Color(0xFF17324A),
    onInfoSoft: Color(0xFF8FBDF0),
    neutralSoft: Color(0xFF1B2C38),
    onNeutralSoft: Color(0xFFC2CDD5),
    // Sun survives the dark theme unchanged: it is the brand mark, and
    // desaturating it here would make the two themes feel like two apps.
    accent: _Ramp.sun2,
    accentSoft: Color(0xFF3A2C05),
    onAccent: _Ramp.ink0,
    focus: _Ramp.lapis3,
    scrim: Color(0xB3000000),
    skeleton: Color(0xFF1A2A36),
    skeletonSheen: Color(0xFF233746),
    modeFlight: _Ramp.lapis3,
    modeDrive: _Ramp.emerald4,
    modeSea: _Ramp.plum3,
    sending: _Ramp.sun2,
    onSending: _Ramp.ink0,
    // Navy disappears on this ground; lapis keeps the same side readable.
    carrying: _Ramp.lapis1,
    onCarrying: _Ramp.white,
    ocean: Color(0xFF1B4B75),
    star: _Ramp.sun2,
    route: _Ramp.sun2,
  );

  AppColorScheme lerpTo(AppColorScheme other, double t) {
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColorScheme(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: c(canvas, other.canvas),
      surface: c(surface, other.surface),
      surfaceRaised: c(surfaceRaised, other.surfaceRaised),
      surfaceSunken: c(surfaceSunken, other.surfaceSunken),
      surfaceInverse: c(surfaceInverse, other.surfaceInverse),
      hairline: c(hairline, other.hairline),
      hairlineStrong: c(hairlineStrong, other.hairlineStrong),
      textPrimary: c(textPrimary, other.textPrimary),
      textSecondary: c(textSecondary, other.textSecondary),
      textTertiary: c(textTertiary, other.textTertiary),
      textOnInverse: c(textOnInverse, other.textOnInverse),
      brand: c(brand, other.brand),
      brandStrong: c(brandStrong, other.brandStrong),
      brandSoft: c(brandSoft, other.brandSoft),
      onBrand: c(onBrand, other.onBrand),
      success: c(success, other.success),
      successSoft: c(successSoft, other.successSoft),
      onSuccessSoft: c(onSuccessSoft, other.onSuccessSoft),
      attention: c(attention, other.attention),
      attentionSoft: c(attentionSoft, other.attentionSoft),
      onAttentionSoft: c(onAttentionSoft, other.onAttentionSoft),
      waiting: c(waiting, other.waiting),
      waitingSoft: c(waitingSoft, other.waitingSoft),
      onWaitingSoft: c(onWaitingSoft, other.onWaitingSoft),
      danger: c(danger, other.danger),
      dangerSoft: c(dangerSoft, other.dangerSoft),
      onDangerSoft: c(onDangerSoft, other.onDangerSoft),
      info: c(info, other.info),
      infoSoft: c(infoSoft, other.infoSoft),
      onInfoSoft: c(onInfoSoft, other.onInfoSoft),
      neutralSoft: c(neutralSoft, other.neutralSoft),
      onNeutralSoft: c(onNeutralSoft, other.onNeutralSoft),
      accent: c(accent, other.accent),
      accentSoft: c(accentSoft, other.accentSoft),
      onAccent: c(onAccent, other.onAccent),
      focus: c(focus, other.focus),
      scrim: c(scrim, other.scrim),
      skeleton: c(skeleton, other.skeleton),
      skeletonSheen: c(skeletonSheen, other.skeletonSheen),
      modeFlight: c(modeFlight, other.modeFlight),
      modeDrive: c(modeDrive, other.modeDrive),
      modeSea: c(modeSea, other.modeSea),
      sending: c(sending, other.sending),
      onSending: c(onSending, other.onSending),
      carrying: c(carrying, other.carrying),
      onCarrying: c(onCarrying, other.onCarrying),
      ocean: c(ocean, other.ocean),
      star: c(star, other.star),
      route: c(route, other.route),
    );
  }
}

// ---------------------------------------------------------------------------
// Space, radius, elevation, motion
// ---------------------------------------------------------------------------

/// 4pt spacing scale. Names are sizes, not positions, so they survive layout
/// changes: `AppSpace.md` stays correct when a row becomes a column.
abstract final class AppSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xxl = 24.0;
  static const x3l = 32.0;

  /// Horizontal page gutter. One value, used by every screen, so nothing
  /// drifts a few pixels out of alignment with the screen next to it.
  static const gutter = 20.0;
  static const cardPadding = EdgeInsets.all(lg);
  static const cardMargin = EdgeInsets.zero;
  static const iconGap = sm;

  static const minTapTarget = 48.0;
  static const tapConstraints = BoxConstraints(
    minWidth: minTapTarget,
    minHeight: minTapTarget,
  );
  static const buttonSize = Size(minTapTarget, minTapTarget + sm);
}

abstract final class AppIconSize {
  static const small = 16.0;
  static const medium = 20.0;
  static const large = 24.0;
}

abstract final class AppRadius {
  static const card = rLg;
  static const button = rPill;
  static const xs = 6.0;
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const xl = 28.0;
  static const pill = 999.0;

  static const rXs = BorderRadius.all(Radius.circular(xs));
  static const rSm = BorderRadius.all(Radius.circular(sm));
  static const rMd = BorderRadius.all(Radius.circular(md));
  static const rLg = BorderRadius.all(Radius.circular(lg));
  static const rXl = BorderRadius.all(Radius.circular(xl));
  static const rPill = BorderRadius.all(Radius.circular(pill));
}

/// Shadows are brightness-dependent: a dark theme separates surfaces with
/// lightness, not with black shadow, so the dark set is deliberately flatter.
@immutable
class AppElevation {
  const AppElevation({required this.card});

  final List<BoxShadow> card;

  static const light = AppElevation(
    card: [
      BoxShadow(color: Color(0x14042D49), blurRadius: 14, offset: Offset(0, 4)),
      BoxShadow(color: Color(0x0A042D49), blurRadius: 2, offset: Offset(0, 1)),
    ],
  );

  static const dark = AppElevation(
    card: [
      BoxShadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 3)),
    ],
  );
}

/// Motion. Durations are short by default because this app is used one-handed
/// on a phone while standing at a door handing over a parcel.
abstract final class AppMotion {
  static const instant = Duration(milliseconds: 90);
  static const fast = Duration(milliseconds: 160);
  static const normal = Duration(milliseconds: 260);
  static const slow = Duration(milliseconds: 420);

  /// A moment settling in: a tick, a code reveal. Longer than anything functional on purpose:
  /// these are the moments the app is allowed to be enjoyed rather than used.
  static const expressive = Duration(milliseconds: 620);

  /// The plane going, once, to where the trip stands.
  static const journey = Duration(milliseconds: 1200);

  /// Expressive ease-out. Everything that enters uses this.
  static const enter = Cubic(0.16, 1, 0.3, 1);

  /// Symmetric ease for things that move in place.
  static const standard = Curves.easeInOutCubic;

  /// Honour the platform "reduce motion" setting. Callers pass their intended
  /// duration and get [Duration.zero] back when animation is disabled, which
  /// keeps every animated widget correct without a per-widget branch.
  static Duration respecting(BuildContext context, Duration d) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : d;
}

// ---------------------------------------------------------------------------
// ThemeExtension wiring
// ---------------------------------------------------------------------------

/// Carries the semantic tokens through [ThemeData] so `AppTheme.of(context)`
/// always returns the set matching the brightness actually being rendered.
@immutable
class AppTheme extends ThemeExtension<AppTheme> {
  const AppTheme({required this.colors, required this.elevation});

  final AppColorScheme colors;
  final AppElevation elevation;

  static const lightExtension = AppTheme(
    colors: AppColorScheme.light,
    elevation: AppElevation.light,
  );
  static const darkExtension = AppTheme(
    colors: AppColorScheme.dark,
    elevation: AppElevation.dark,
  );

  /// Falls back to the light set rather than throwing: a widget rendered in a
  /// bare `MaterialApp` inside a test should still lay out.
  static AppTheme of(BuildContext context) =>
      Theme.of(context).extension<AppTheme>() ?? lightExtension;

  @override
  AppTheme copyWith({AppColorScheme? colors, AppElevation? elevation}) =>
      AppTheme(
        colors: colors ?? this.colors,
        elevation: elevation ?? this.elevation,
      );

  @override
  AppTheme lerp(covariant ThemeExtension<AppTheme>? other, double t) {
    if (other is! AppTheme) return this;
    return AppTheme(
      colors: colors.lerpTo(other.colors, t),
      // Shadow lists are swapped rather than interpolated; blending two
      // different-length lists produces artefacts and nobody perceives a
      // 260ms shadow cross-fade anyway.
      elevation: t < 0.5 ? elevation : other.elevation,
    );
  }
}

/// Shorthand so screens read `context.colors.brand` instead of
/// `AppTheme.of(context).colors.brand` twenty times per build method.
extension AppThemeContext on BuildContext {
  AppColorScheme get colors => AppTheme.of(this).colors;
  AppElevation get elevation => AppTheme.of(this).elevation;

  /// True when the active locale renders right-to-left. Used by the few
  /// widgets that must mirror something Flutter cannot mirror for them, such
  /// as a hand-painted route timeline.
  bool get isRtl => Directionality.of(this) == TextDirection.rtl;
}
