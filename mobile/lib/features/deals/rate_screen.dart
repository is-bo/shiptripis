/// Leave a review.
///
/// Double-blind: neither side sees the other's review until both have written
/// one or the fourteen-day window closes. The screen states that up front,
/// because a user who thinks they are replying to a review they have already
/// read will write something different from one who knows they are going
/// first.
///
/// The tag vocabulary and the comment limit are **server policy**, delivered in
/// the rating state. Nothing here hard-codes either. Leaving a review is never
/// forced: "Maybe later" leaves without sending anything.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/deal.dart';
import '../../l10n/app_localizations.dart';
import '../common/next_step.dart';
import '../common/traveler_candidate_card.dart';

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
        topBar: AppTopBar(title: l.ratingScreenTitle, showBack: true),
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
              return AppEmptyState(
                title: l.ratingWindowClosed,
                body: l.ratingEmptyBody,
                icon: Icons.star_outline_rounded,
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
              return AppEmptyState(
                title: l.ratingWindowClosed,
                body: l.ratingEmptyBody,
                icon: Icons.star_outline_rounded,
              );
            }

            final maxComment = ratings.maxCommentLength ?? 1000;

            return ListView(
              padding: AppScrollPadding.pageWithFooter(context),
              children: [
                _ReviewContext(deal: data, row: row),
                const SizedBox(height: AppSpace.xxl),
                Text(
                  l.ratingTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpace.md),
                _Stars(
                  score: _score,
                  onChanged: (value) => setState(() => _score = value),
                ),
                const SizedBox(height: AppSpace.md),
                HintLine(
                  text: l.ratingBlindNote,
                  icon: Icons.visibility_off_outlined,
                ),

                if (ratings.allowedTags.isNotEmpty) ...[
                  const SizedBox(height: AppSpace.xxl),
                  SectionHeader(title: l.ratingTagsLabel),
                  Wrap(
                    spacing: AppSpace.sm,
                    runSpacing: AppSpace.sm,
                    children: [
                      // Server-supplied vocabulary, rendered as sent. A local
                      // translation table would silently drift from policy.
                      for (final tag in ratings.allowedTags)
                        _TagChip(
                          label: tag.replaceAll('_', ' '),
                          selected: _tags.contains(tag),
                          onTap: () => setState(() {
                            if (!_tags.remove(tag)) _tags.add(tag);
                          }),
                        ),
                    ],
                  ),
                ],

                const SizedBox(height: AppSpace.xxl),
                AppTextField(
                  label: l.ratingCommentLabel,
                  controller: _comment,
                  maxLines: 5,
                  minLines: 3,
                  maxLength: maxComment,
                ),
              ],
            );
          },
        ),
        footer: showForm
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppButton(
                    label: l.ratingSubmit,
                    isLoading: _busy,
                    onPressed: _score == 0 ? null : _submit,
                  ),
                  const SizedBox(height: AppSpace.xs),
                  AppButton(
                    label: l.ratingMaybeLater,
                    variant: AppButtonVariant.tertiary,
                    onPressed: _busy ? null : _close,
                  ),
                ],
              )
            : null,
      ),
    );
  }
}

/// Who and what is being reviewed: the counterparty's name and avatar, the
/// parcel and its route, from the server's own projections.
class _ReviewContext extends StatelessWidget {
  const _ReviewContext({required this.deal, this.row});

  final Deal deal;

  /// The current-deals row, which carries the counterparty and parcel
  /// projections the detail read omits.
  final Deal? row;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final counterparty = row?.counterparty ?? deal.counterparty;
    final counterpartyName = counterparty?.name.trim() ?? '';
    final parcelName = row == null
        ? l.parcelFallbackName
        : dealParcelName(l, row!);

    String? from = row?.pickupCity?.trim();
    String? to = row?.deliveryCity?.trim();
    if ((from == null || from.isEmpty) || (to == null || to.isEmpty)) {
      final legs = deal.route?.legs ?? const [];
      if (legs.isNotEmpty) {
        final origin = legs.first.origin;
        final destination = legs.last.destination;
        from = origin == null
            ? null
            : (origin.displayLabel.trim().isNotEmpty
                  ? origin.displayLabel.trim()
                  : origin.name.trim());
        to = destination == null
            ? null
            : (destination.displayLabel.trim().isNotEmpty
                  ? destination.displayLabel.trim()
                  : destination.name.trim());
      }
    }
    final hasRoute =
        from != null && from.isNotEmpty && to != null && to.isNotEmpty;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (counterparty != null && counterpartyName.isNotEmpty) ...[
            Row(
              children: [
                AppAvatar(
                  initials: travelerInitial(counterpartyName),
                  name: counterpartyName,
                  photo: counterparty.photo,
                  size: 44,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Text(
                    counterpartyName,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
          ],
          Text(
            parcelName,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (hasRoute) ...[
            const SizedBox(height: AppSpace.xs),
            InlineRoute(
              stops: [
                InlineRouteStop(label: from),
                InlineRouteStop(label: to),
              ],
              style: text.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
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
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.sm),
                  child: Icon(
                    i <= score
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 36,
                    color: i <= score ? c.attention : c.hairlineStrong,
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
        child: Material(
          color: selected ? c.brandSoft : c.surfaceSunken,
          borderRadius: AppRadius.rPill,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadius.rPill,
            child: ConstrainedBox(
              constraints: AppSpace.tapConstraints,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: selected ? c.brandStrong : c.textSecondary,
                    ),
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
