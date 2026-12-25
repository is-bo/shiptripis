/// Leave a review.
///
/// Double-blind: neither side sees the other's review until both have written
/// one or the fourteen-day window closes. The screen states that up front,
/// because a user who thinks they are replying to a review they have already
/// read will write something different from one who knows they are going
/// first.
///
/// The tag vocabulary and the comment limit are **server policy**, delivered in
/// the rating state. Nothing here hard-codes either.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show toBeginningOfSentenceCase;

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart' show initialsFor, routeWords;
import '../common/next_step.dart';
import '../common/person_face.dart';
import '../reviews/review_widgets.dart' show ratingTagLabel;
import 'deal_parts.dart' show asSentence, firstNameOf, otherPerson;

class RateScreen extends ConsumerStatefulWidget {
  const RateScreen({required this.dealId, this.score, super.key});

  final int dealId;

  /// The star already tapped on the page that led here.
  final int? score;

  @override
  ConsumerState<RateScreen> createState() => _RateScreenState();
}

class _RateScreenState extends ConsumerState<RateScreen> {
  final _comment = TextEditingController();
  final _tags = <String>{};

  late int _score = (widget.score ?? 0).clamp(0, 5);
  bool _busy = false;

  /// Set once this screen's own submit was accepted (or answered as already
  /// submitted), so the confirmation appears without waiting for a re-read.
  bool _submitted = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.goHome();
    }
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_score == 0) return;
    setState(() => _busy = true);

    try {
      await ref
          .read(ratingRepositoryProvider)
          .submit(
            dealId: widget.dealId,
            score: _score,
            tags: _tags.toList(growable: false),
            comment: _comment.text.trim(),
          );
      if (!mounted) return;
      refreshVolatileState(ref);
      setState(() => _submitted = true);
    } on ApiException catch (error) {
      if (!mounted) return;
      // `rating_already_submitted` is not really a failure — the rating exists.
      if (error.code.raw == 'rating_already_submitted') {
        refreshVolatileState(ref);
        setState(() => _submitted = true);
        return;
      }
      AppSnack.failure(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final accountId = ref.watch(accountProvider.select((a) => a?.id));
    final deal = ref.watch(dealDetailProvider(widget.dealId));
    final row = ref
        .watch(currentDealsProvider)
        .value
        ?.where((candidate) => candidate.id == widget.dealId)
        .firstOrNull;
    final ratings = deal.value?.ratings;
    final showForm =
        !_submitted &&
        ratings != null &&
        !ratings.submitted &&
        ratings.windowOpen;

    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.ratingScreenTitle,
          showTitle: !showForm,
          showBack: true,
        ),
        body: AsyncView<Deal>(
          value: deal,
          onRetry: () => ref.invalidate(dealDetailProvider(widget.dealId)),
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpace.gutter),
            child: SkeletonDetail(),
          ),
          data: (data) {
            final ratings = data.ratings;
            if (ratings == null) {
              return ListView(
                padding: AppScrollPadding.page(context),
                children: [
                  AppEmptyState(
                    title: l.ratingWindowClosed,
                    body: l.ratingEmptyBody,
                    icon: Icons.star_outline_rounded,
                  ),
                ],
              );
            }

            if (_submitted || ratings.submitted) {
              final revealed = ratings.isRevealed || ratings.bothSidesSubmitted;
              return ListView(
                padding: AppScrollPadding.page(context),
                children: [
                  AppEmptyState(
                    title: l.ratingReviewSubmitted,
                    body: revealed
                        ? l.ratingRevealedNote
                        : l.ratingSubmittedBlindBody,
                    icon: Icons.check_circle_outline_rounded,
                    actionLabel: l.actionDone,
                    onAction: _close,
                  ),
                ],
              );
            }

            if (!ratings.windowOpen) {
              return ListView(
                padding: AppScrollPadding.page(context),
                children: [
                  AppEmptyState(
                    title: l.ratingWindowClosed,
                    body: l.ratingEmptyBody,
                    icon: Icons.star_outline_rounded,
                  ),
                ],
              );
            }

            final counterparty = row?.counterparty ?? data.counterparty;
            final fullName = counterparty?.name.trim() ?? '';
            final firstName = firstNameOf(fullName);
            final heading = firstName.isNotEmpty
                ? l.ratingHowWas(firstName)
                : accountId != null
                ? asSentence(
                    l.ratingHowWas(
                      otherPerson(l, data, isSender: data.isSender(accountId)),
                    ),
                  )
                : l.ratingTitle;
            final routeLine = _parcelAndRoute(context, l, data, row);
            final maxComment = ratings.maxCommentLength ?? 1000;

            return ListView(
              padding: AppScrollPadding.pageWithFooter(
                context,
                top: AppSpace.xs,
              ),
              children: [
                PersonFace(
                  avatar: AppAvatar(
                    initials: initialsFor(fullName),
                    name: fullName,
                    photo: counterparty?.photo,
                    size: 76,
                    isVerified: counterparty?.identityVerified ?? false,
                  ),
                  name: heading,
                  unrated: '',
                  notes: [if (routeLine.isNotEmpty) routeLine],
                ),
                const SizedBox(height: AppSpace.lg),
                _Stars(
                  score: _score,
                  onChanged: (value) => setState(() => _score = value),
                ),
                if (ratings.allowedTags.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.lg),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.sm,
                    children: [
                      for (final tag in ratings.allowedTags)
                        _TagChip(
                          label: toBeginningOfSentenceCase(
                            ratingTagLabel(l, tag),
                          ),
                          selected: _tags.contains(tag),
                          onTap: () => setState(() {
                            if (!_tags.remove(tag)) _tags.add(tag);
                          }),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: AppSpace.lg),
                AppTextField(
                  label: l.ratingCommentLabel,
                  labelInside: true,
                  controller: _comment,
                  maxLines: 5,
                  minLines: 3,
                  maxLength: maxComment,
                ),
                const SizedBox(height: AppSpace.md),
                HintLine(
                  text: firstName.isNotEmpty
                      ? l.ratingBlindNoteNamed(firstName)
                      : l.ratingBlindNote,
                  icon: Icons.visibility_off_outlined,
                ),
              ],
            );
          },
        ),
        footer: showForm
            ? AppButton(
                label: l.ratingSubmit,
                isLoading: _busy,
                onPressed: _score == 0 ? null : _submit,
              )
            : null,
      ),
    );
  }
}

String _parcelAndRoute(BuildContext context, L l, Deal deal, Deal? row) {
  final parcelName = row == null
      ? (deal.parcel?.title.trim().isNotEmpty ?? false)
            ? deal.parcel!.title.trim()
            : l.parcelFallbackName
      : dealParcelName(l, row);

  String? from = row?.pickupCity?.trim() ?? deal.pickupCity?.trim();
  String? to = row?.deliveryCity?.trim() ?? deal.deliveryCity?.trim();
  if ((from == null || from.isEmpty) || (to == null || to.isEmpty)) {
    final legs = deal.route?.legs ?? const [];
    if (legs.isNotEmpty) {
      final origin = legs.first.origin;
      final destination = legs.last.destination;
      from = origin == null
          ? null
          : (origin.parentName?.trim().isNotEmpty ?? false)
          ? origin.parentName!.trim()
          : (origin.displayLabel.trim().isNotEmpty
                ? origin.displayLabel.trim()
                : origin.name.trim());
      to = destination == null
          ? null
          : (destination.parentName?.trim().isNotEmpty ?? false)
          ? destination.parentName!.trim()
          : (destination.displayLabel.trim().isNotEmpty
                ? destination.displayLabel.trim()
                : destination.name.trim());
    }
  }
  final hasRoute =
      from != null && from.isNotEmpty && to != null && to.isNotEmpty;
  if (!hasRoute) return parcelName;
  final locale = Localizations.localeOf(context);
  final route = routeWords(locale, from, to);
  // Isolate each side in Arabic so Latin parcel/city names cannot pull the
  // arrow into the middle of the line.
  return locale.languageCode == 'ar'
      ? '\u2068$parcelName\u2069 · \u2067$route\u2069'
      : '$parcelName · $route';
}

class _Stars extends StatelessWidget {
  const _Stars({required this.score, required this.onChanged});

  final int score;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;

    return Semantics(
      slider: true,
      value: l.ratingScoreLabel(score),
      increasedValue: score < 5 ? l.ratingScoreLabel(score + 1) : null,
      decreasedValue: score > 1 ? l.ratingScoreLabel(score - 1) : null,
      // A slider is operated with increase/decrease, not a tap. Without these
      // the control announces a score a screen reader can never change.
      onIncrease: score < 5 ? () => onChanged(score + 1) : null,
      onDecrease: score > 1 ? () => onChanged(score - 1) : null,
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 1; i <= 5; i++)
              // A star is a small glyph; the tap target around it is not.
              InkWell(
                onTap: () => onChanged(i),
                borderRadius: AppRadius.rPill,
                child: ConstrainedBox(
                  constraints: AppSpace.tapConstraints,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpace.xs),
                    child: Icon(
                      i <= score
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 42,
                      color: i <= score ? c.star : c.hairlineStrong,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;

    return Semantics(
      button: true,
      selected: selected,
      hint: selected ? l.a11ySelected : l.a11yNotSelected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.rPill,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpace.minTapTarget),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.lg,
                  vertical: AppSpace.sm,
                ),
                decoration: BoxDecoration(
                  color: selected ? c.choice : c.surface,
                  borderRadius: AppRadius.rPill,
                  border: selected ? null : Border.all(color: c.hairlineStrong),
                ),
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: selected ? c.onBrand : c.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
