/// A person at the top of a page: the picture, the name, the stars, and one or
/// two quiet lines about them.
library;

import 'package:flutter/material.dart';

import '../../design/tokens.dart';
import '../../domain/find_travelers.dart';
import 'formatters.dart';
import '../../l10n/app_localizations.dart';

class PersonFace extends StatelessWidget {
  const PersonFace({
    required this.avatar,
    required this.name,
    required this.unrated,
    this.rating,
    this.deliveries,
    this.notes = const [],
    super.key,
  });

  /// The size every page draws [avatar] at.
  static const double avatarSize = 88;

  final Widget avatar;
  final String name;

  /// Said in place of a score nobody has given yet.
  final String unrated;

  /// Null while the server has not answered: nothing is said, never a zero.
  final TravelerRating? rating;
  final int? deliveries;
  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final quiet = text.bodyLarge?.copyWith(color: c.textSecondary);
    final rating = this.rating;
    final deliveries = this.deliveries;

    return Column(
      children: [
        avatar,
        const SizedBox(height: AppSpace.md),
        Text(
          name,
          style: text.headlineSmall,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: AppSpace.xs),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpace.sm,
          children: [
            if (rating != null)
              if (rating.hasScore)
                Semantics(
                  label: l.publicRatingA11y(
                    formatRating(context, rating.average!),
                  ),
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.star_rounded,
                        size: AppIconSize.medium,
                        color: c.star,
                      ),
                      const SizedBox(width: AppSpace.xs),
                      Text(
                        formatRating(context, rating.average!),
                        style: text.titleSmall,
                      ),
                    ],
                  ),
                )
              else
                Text(unrated, style: quiet),
            if (rating != null && deliveries != null)
              ExcludeSemantics(child: Text('·', style: quiet)),
            if (deliveries != null)
              Text(l.findTravelersDeliveries(deliveries), style: quiet),
          ],
        ),
        for (final note in notes)
          Text(note, style: quiet, textAlign: TextAlign.center),
      ],
    );
  }
}
