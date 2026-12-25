/// Handover codes and the timers that gate them.
///
/// ## The rule this file is built around
///
/// A handover code is the only thing standing between a parcel and the wrong
/// pair of hands. Two invariants follow, and both are structural here rather
/// than left to each screen to remember:
///
/// 1. **A code is never persisted and never logged.** [CodeDisplay] takes the
///    plaintext as a parameter, renders it, and holds no state. Nothing in
///    this file writes to storage, and nothing calls `print`/`debugPrint` with
///    a code. The traveller's screens use [CodeEntryField], which only ever
///    holds what the *recipient* dictated to them — it is never populated from
///    an API response.
///
/// 2. **Availability is the server's word, not a local clock.** [CodeCountdown]
///    counts down to a timestamp the API returned. When it reaches zero it
///    does not unlock anything; it asks the caller to re-request the code from
///    the server, which is the only party that can decide the buffer has
///    elapsed. A device clock that is wrong, or a screen left open for an
///    hour, cannot manufacture access.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format/locale_formats.dart';
import '../../l10n/app_localizations.dart';
import '../tokens.dart';
import '../typography.dart';
import 'primitives.dart';

// ---------------------------------------------------------------------------
// Display
// ---------------------------------------------------------------------------

/// Renders a revealed handover code.
///
/// Big tiles, four and four, because this code is read out loud across a
/// doorstep or a phone line and a misread character is a failed handover.
class CodeDisplay extends StatelessWidget {
  const CodeDisplay({
    required this.code,
    required this.label,
    this.formatted,
    this.caption,
    this.accepted = false,
    this.onDark = false,
    this.onCopy,
    super.key,
  });

  /// The plaintext, straight from the API response and never stored. This is
  /// what gets copied and what a screen reader spells out.
  final String code;

  /// The server's own grouping, e.g. `3F7K-QP9M`. Its separators become the
  /// break between the two rows of tiles.
  final String? formatted;

  /// Says whose code it is to a screen reader; the page's title says it on
  /// screen.
  final String label;
  final String? caption;
  final bool accepted;
  final bool onDark;

  /// Optional clipboard action. Off by default: a code on the clipboard
  /// outlives the screen and can be pasted anywhere, so a screen only offers
  /// it where the user genuinely has to move it into another app.
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final shown = (formatted ?? code).replaceAll(RegExp('[ -]'), '');
    final ink = onDark ? AppColorScheme.light.onBrand : c.textPrimary;

    return Column(
      children: [
        Semantics(
          // Read out character by character. "Four seven two nine" is
          // transcribable; "four thousand seven hundred and twenty-nine" is
          // not.
          label: '$label, ${code.split('').join(' ')}',
          excludeSemantics: true,
          child: CodeTiles(
            length: shown.length,
            text: shown,
            accepted: accepted,
            onDark: onDark,
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: AppSpace.lg),
          Text(
            caption!,
            textAlign: TextAlign.center,
            style: text.titleSmall?.copyWith(color: ink),
          ),
        ],
        if (onCopy != null) ...[
          const SizedBox(height: AppSpace.sm),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: ink),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: code));
              onCopy!();
            },
            icon: const Icon(Icons.copy_rounded, size: AppIconSize.medium),
            label: Text(l.actionCopy),
          ),
        ],
      ],
    );
  }
}

/// A code as big tiles. Eight characters are two rows of four, which is how
/// people read them out; a shorter code is one row.
///
/// Not selectable on purpose: a handover code on the clipboard outlives the
/// screen and can be pasted anywhere.
class CodeTiles extends StatelessWidget {
  const CodeTiles({
    required this.length,
    this.text = '',
    this.cursor,
    this.accepted = false,
    this.onDark = false,
    this.invalid = false,
    this.compact = false,
    super.key,
  });

  /// How many tiles to draw; missing characters are empty tiles.
  final int length;
  final String text;

  /// The tile the next character goes to, outlined.
  final int? cursor;

  /// The code went through: every tile turns green.
  final bool accepted;

  /// The tiles sit on the navy page.
  final bool onDark;
  final bool invalid;

  /// Lower tiles, for the little room above an open keyboard.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final light = AppColorScheme.light;
    final perRow = length > 6 ? (length / 2).ceil() : length;

    Widget tile(int i) {
      final here = i == cursor;
      final fill = accepted
          ? light.successFill
          : onDark
          ? light.surface
          : c.surface;
      final ink = accepted
          ? light.surface
          : onDark
          ? light.brand
          : c.textPrimary;
      return Container(
        width: 62,
        height: compact ? 60 : 72,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: AppRadius.rMd,
          border: Border.all(
            color: invalid
                ? c.danger
                : here
                ? c.textPrimary
                : accepted || onDark
                ? fill
                : c.hairlineStrong,
            width: here ? 2.4 : 1.2,
          ),
        ),
        child: Text(
          i < text.length ? text[i] : '',
          textScaler: TextScaler.noScaling,
          style: AppTypography.code(color: ink, size: 34, weight: 700),
        ),
      );
    }

    // A code is a machine token. It does not mirror in Arabic. It shrinks to
    // fit rather than breaking: a code split anywhere else is read out wrong.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          spacing: AppSpace.md,
          children: [
            for (var row = 0; row * perRow < length; row++)
              Row(
                spacing: AppSpace.sm,
                children: [
                  for (
                    var i = row * perRow;
                    i < length && i < (row + 1) * perRow;
                    i++
                  )
                    tile(i),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The locked state of a code that the server has not released yet.
///
/// Shows *why* it is locked and *when* it opens, both from server data. The
/// "why" is not decoration: a sender staring at a hidden code with no
/// explanation assumes the app is broken rather than that the delay is
/// protecting them.
class LockedCodePanel extends StatelessWidget {
  const LockedCodePanel({
    required this.title,
    required this.body,
    this.availableAt,
    this.onAvailable,
    this.explainerTitle,
    this.explainerBody,
    super.key,
  });

  final String title;
  final String body;

  /// Server-issued instant at which the code becomes retrievable. Null when
  /// the server has not armed it yet — the panel then shows no countdown
  /// rather than inventing one.
  final DateTime? availableAt;

  /// Fired once when the countdown crosses zero, so the caller can re-ask the
  /// server. It is the server's answer, not this callback, that unlocks
  /// anything.
  final VoidCallback? onAvailable;

  final String? explainerTitle;
  final String? explainerBody;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AppInsetGroup(
      background: c.surfaceSunken,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.lock_clock_rounded,
                size: AppIconSize.medium,
                color: c.waiting,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: Text(title, style: text.titleSmall)),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text(body, style: text.bodyMedium?.copyWith(color: c.textSecondary)),
          if (availableAt != null) ...[
            const SizedBox(height: AppSpace.lg),
            CodeCountdown(target: availableAt!, onElapsed: onAvailable),
          ],
          if (explainerTitle != null && explainerBody != null) ...[
            const SizedBox(height: AppSpace.lg),
            _WhyDisclosure(title: explainerTitle!, body: explainerBody!),
          ],
        ],
      ),
    );
  }
}

/// A collapsed "why is this locked?" explanation.
class _WhyDisclosure extends StatefulWidget {
  const _WhyDisclosure({required this.title, required this.body});

  final String title;
  final String body;

  @override
  State<_WhyDisclosure> createState() => _WhyDisclosureState();
}

class _WhyDisclosureState extends State<_WhyDisclosure> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          hint: _open ? l.a11yCollapseSection : l.a11yExpandSection,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Container(
              constraints: AppSpace.tapConstraints,
              padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.title,
                      style: text.labelLarge?.copyWith(color: c.brandInk),
                    ),
                  ),
                  Icon(
                    _open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: AppIconSize.medium,
                    color: c.brandInk,
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: AppMotion.respecting(context, AppMotion.fast),
          alignment: Alignment.topCenter,
          child: _open
              ? Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Text(
                    widget.body,
                    style: text.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Countdown
// ---------------------------------------------------------------------------

/// Counts down to a server-issued instant.
///
/// The tick interval adapts through [CountdownParts.tickInterval] — seconds
/// only in the final hour, minutes above that, daily beyond a day. A 48-hour
/// protection window does not need a timer waking the device every second, and
/// a 30-minute buffer with a minute-granularity clock feels broken.
class CodeCountdown extends StatefulWidget {
  const CodeCountdown({
    required this.target,
    this.onElapsed,
    this.label,
    this.compact = false,
    super.key,
  });

  final DateTime target;
  final VoidCallback? onElapsed;
  final String? label;
  final bool compact;

  @override
  State<CodeCountdown> createState() => _CodeCountdownState();
}

class _CodeCountdownState extends State<CodeCountdown> {
  Timer? _timer;
  late CountdownParts _parts;
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _parts = CountdownParts.until(widget.target);
    _schedule();
  }

  @override
  void didUpdateWidget(CodeCountdown old) {
    super.didUpdateWidget(old);
    if (old.target != widget.target) {
      _notified = false;
      _parts = CountdownParts.until(widget.target);
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    if (_parts.hasElapsed) {
      _fireElapsed();
      return;
    }
    _timer = Timer(_parts.tickInterval, _tick);
  }

  void _tick() {
    if (!mounted) return;
    setState(() => _parts = CountdownParts.until(widget.target));
    _schedule();
  }

  void _fireElapsed() {
    if (_notified) return;
    _notified = true;
    // Out of the build/layout phase: the caller almost always reacts by
    // refetching, which mutates a provider.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onElapsed?.call();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final rendered = formatCountdown(context, _parts);

    return Semantics(
      liveRegion: true,
      label: widget.label == null ? rendered : '${widget.label} $rendered',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: widget.compact ? 15 : 18,
            color: c.textSecondary,
          ),
          const SizedBox(width: AppSpace.sm),
          if (widget.label != null) ...[
            Flexible(
              child: Text(
                widget.label!,
                style: text.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
          ],
          // Tabular figures: the digits must not jitter as they change.
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              rendered,
              style: AppTypography.timer(
                context,
                color: c.textPrimary,
                size: widget.compact
                    ? AppTypography.secondary
                    : AppTypography.body,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// `1d 04h`, `04:12`, `12:03` — chosen by magnitude, never zero-padded past
/// what the magnitude needs.
String formatCountdown(BuildContext context, CountdownParts parts) {
  if (parts.hasElapsed) return '00:00';
  String two(int v) => v.toString().padLeft(2, '0');
  if (parts.days > 0) return '${parts.days}d ${two(parts.hours)}h';
  if (parts.hours > 0) return '${two(parts.hours)}:${two(parts.minutes)}';
  return '${two(parts.minutes)}:${two(parts.seconds)}';
}

// ---------------------------------------------------------------------------
// Entry
// ---------------------------------------------------------------------------

/// The field a traveller types a handover code into.
///
/// It looks like the tiles the other person reads from, and it is one text
/// field underneath: separate boxes fight paste, break under RTL and are
/// hostile to a screen reader. The field is forced to LTR so the code stays in
/// dictation order in Arabic.
///
/// Two alphabets, one field. The email and password-reset codes are six
/// digits and get a numeric keypad, which is why [allowLetters] defaults to
/// false — handing those a full keyboard would be a regression. Handover
/// codes are eight alphanumeric characters (`3F7KQP9M`), so they opt in and
/// are upper-cased as the user types, because the code was dictated aloud and
/// nobody says "lowercase f".
class CodeEntryField extends StatefulWidget {
  const CodeEntryField({
    required this.controller,
    required this.label,
    required this.length,
    this.errorText,
    this.attemptsRemaining,
    this.allowLetters = false,
    this.enabled = true,
    this.onSubmitted,
    this.autofocus = true,
    this.compact = false,
    super.key,
  });

  final TextEditingController controller;
  final String label;

  /// Expected character count, from the server's own contract.
  final int length;

  final String? errorText;

  /// Server-reported remaining attempts. Shown only once the server has
  /// started counting — a fresh field should not open with a threat.
  final int? attemptsRemaining;

  /// Accept A–Z alongside 0–9 and open a text keyboard. Handover codes only.
  final bool allowLetters;

  final bool enabled;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;

  /// See [CodeTiles.compact].
  final bool compact;

  @override
  State<CodeEntryField> createState() => _CodeEntryFieldState();
}

class _CodeEntryFieldState extends State<CodeEntryField> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_keepCaretLast);
  }

  @override
  void didUpdateWidget(CodeEntryField old) {
    super.didUpdateWidget(old);
    if (old.controller == widget.controller) return;
    old.controller.removeListener(_keepCaretLast);
    widget.controller.addListener(_keepCaretLast);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_keepCaretLast);
    super.dispose();
  }

  /// The caret is invisible, so a tap on the tiles must never move it: typing
  /// goes on at the next empty tile and delete takes the last one.
  void _keepCaretLast() {
    final last = TextSelection.collapsed(offset: widget.controller.text.length);
    if (widget.controller.selection != last) widget.controller.selection = last;
  }

  @override
  Widget build(BuildContext context) {
    final CodeEntryField(
      :controller,
      :label,
      :length,
      :errorText,
      :attemptsRemaining,
      :allowLetters,
      :enabled,
      :onSubmitted,
      :autofocus,
      :compact,
    ) = widget;
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: text.labelLarge?.copyWith(color: c.textSecondary)),
        const SizedBox(height: AppSpace.md),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ExcludeSemantics(
                child: ValueListenableBuilder(
                  valueListenable: controller,
                  builder: (context, value, _) => CodeTiles(
                    length: length,
                    text: value.text,
                    cursor: enabled ? value.text.length : null,
                    invalid: errorText != null,
                    compact: compact,
                  ),
                ),
              ),
              Positioned.fill(
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  autofocus: autofocus,
                  // `visiblePassword` rather than `text`: it is the
                  // ASCII-capable keyboard on both platforms, so an
                  // Arabic-locale user is not handed a keyboard that cannot
                  // type the code they were given.
                  keyboardType: allowLetters
                      ? TextInputType.visiblePassword
                      : const TextInputType.numberWithOptions(signed: false),
                  textCapitalization: allowLetters
                      ? TextCapitalization.characters
                      : TextCapitalization.none,
                  textInputAction: TextInputAction.done,
                  onSubmitted: onSubmitted,
                  textAlign: TextAlign.center,
                  maxLength: length,
                  // No autofill, no suggestions, no autocorrect. A handover
                  // code is not something the OS should learn or offer to
                  // complete.
                  autofillHints: const [],
                  enableSuggestions: false,
                  autocorrect: false,
                  // The server normalises case, spaces and dashes, so the
                  // field accepts whatever the user heard and only strips
                  // what could never be part of a code.
                  inputFormatters: [
                    if (allowLetters) ...[
                      FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')),
                      _upperCase,
                    ] else
                      FilteringTextInputFormatter.digitsOnly,
                    _pastedCode(length),
                    LengthLimitingTextInputFormatter(length),
                  ],
                  // The tiles show what is typed; the field only takes it.
                  showCursor: false,
                  style: AppTypography.code(color: Colors.transparent),
                  decoration: InputDecoration(
                    counterText: '',
                    semanticCounterText: '',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(
                      vertical: length > 6 ? 54 : 18,
                    ),
                  ),
                  // The caret is in the middle of the tiles: scrolling to it
                  // must bring both rows into view.
                  scrollPadding: const EdgeInsets.all(56),
                ),
              ),
            ],
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: AppSpace.md),
          Semantics(
            liveRegion: true,
            child: HintLine(
              text: errorText,
              icon: Icons.error_outline_rounded,
              color: c.danger,
            ),
          ),
        ],
        if (attemptsRemaining != null) ...[
          const SizedBox(height: AppSpace.sm),
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: AppIconSize.small,
                  color: attemptsRemaining <= 1 ? c.danger : c.textTertiary,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    l.codeAttemptsRemaining(attemptsRemaining),
                    style: text.bodySmall?.copyWith(
                      color: attemptsRemaining <= 1 ? c.danger : c.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Upper-cases as the user types. Length is unchanged, so the caret and any
/// selection survive untouched.
final TextInputFormatter _upperCase = TextInputFormatter.withFunction(
  (_, next) => next.copyWith(text: next.text.toUpperCase()),
);

/// A whole code pasted over a wrong one replaces it; added at the end it would
/// be cut off as too long.
TextInputFormatter _pastedCode(int length) =>
    TextInputFormatter.withFunction((old, next) {
      if (!next.text.startsWith(old.text)) return next;
      final pasted = next.text.substring(old.text.length);
      return pasted.length < length ? next : TextEditingValue(text: pasted);
    });
