/// The small pieces every review surface shares: the score over a list, stars,
/// tag chips, and the tappable rating that opens the Reviews screen.
library;

import 'package:flutter/material.dart';

import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/find_travelers.dart';
import '../common/formatters.dart';
import '../../l10n/app_localizations.dart';

/// The score over a list of reviews, and how many it is based on.
class ReviewsScore extends StatelessWidget {
  const ReviewsScore({required this.average, required this.count, super.key});

  final double average;
  final int count;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final value = formatRating(context, average);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Semantics(
        container: true,
        label: '${l.publicRatingA11y(value)}, ${l.reviewsCount(count)}',
        excludeSemantics: true,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpace.sm,
          children: [
            Icon(Icons.star_rounded, size: AppIconSize.large, color: c.star),
            Text(value, style: AppTypography.figure(context)),
            Text(
              l.reviewsCount(count),
              style: text.bodyLarge?.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Five stars for a score. Read as one label, never as five icons.
class ReviewStars extends StatelessWidget {
  const ReviewStars({required this.score, super.key});

  final int score;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      label: '$score / 5',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpace.xs),
              child: Icon(
                i <= score ? Icons.star_rounded : Icons.star_outline_rounded,
                size: AppIconSize.medium,
                color: i <= score ? c.star : c.hairlineStrong,
              ),
            ),
        ],
      ),
    );
  }
}

/// A review tag in the person's language. The vocabulary is server policy, so
/// a tag this app does not know yet is shown as the server wrote it.
String ratingTagLabel(L l, String tag) => switch (tag) {
  'communication' => l.ratingTagCommunication,
  'punctual' => l.ratingTagPunctual,
  'careful_handling' => l.ratingTagCarefulHandling,
  'clear_instructions' => l.ratingTagClearInstructions,
  'friendly' => l.ratingTagFriendly,
  'late' => l.ratingTagLate,
  'poor_communication' => l.ratingTagPoorCommunication,
  'damaged' => l.ratingTagDamaged,
  _ => tag.replaceAll('_', ' '),
};

/// The tags of a review.
class ReviewTags extends StatelessWidget {
  const ReviewTags({required this.tags, super.key});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.sm,
      children: [
        for (final tag in tags)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.xs,
            ),
            decoration: BoxDecoration(
              color: c.neutralSoft,
              borderRadius: AppRadius.rPill,
            ),
            child: Text(
              ratingTagLabel(L.of(context), tag),
              style: text.labelSmall?.copyWith(color: c.onNeutralSoft),
            ),
          ),
      ],
    );
  }
}

/// "★ 4.8 · 24 reviews ›": the rating the card showed, as the way into the
/// reviews behind it. Only a rated person has reviews to open, so an unrated
/// one gets no link (the card's own "New" says it).
class ReviewsLink extends StatelessWidget {
  const ReviewsLink({required this.rating, required this.onTap, super.key});

  final TravelerRating rating;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final value = formatRating(context, rating.average!);

    return Semantics(
      button: true,
      label: l.reviewsRatingA11y(value, rating.count),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.rSm,
        child: ConstrainedBox(
          constraints: AppSpace.tapConstraints,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.star_rounded, size: AppIconSize.medium, color: c.star),
              const SizedBox(width: AppSpace.xs),
              Flexible(
                child: Text(
                  '$value · ${l.reviewsCount(rating.count)}',
                  style: text.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: c.brandInk,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(
                // Directional: Flutter mirrors it under RTL, where it points
                // to the end of the row.
                Icons.chevron_right_rounded,
                size: AppIconSize.medium,
                color: c.brandInk,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
