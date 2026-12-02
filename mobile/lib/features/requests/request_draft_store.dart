/// What the posting form keeps when the sender leaves it unfinished.
///
/// The form is a screen, so its state dies with the route. A sender who backs
/// out to check a weight or a date would otherwise come back to an empty
/// form. One draft is kept per sign-in: the snapshot is written once in the
/// screen's `dispose` and read once when the form opens again.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/canonical_place.dart';
import '../../domain/delivery_request.dart';
import '../../domain/location.dart';

/// Every input of the posting form, as it stood when the sender left.
///
/// Immutable on purpose: this is a snapshot, not a view of live controllers.
class RequestFormDraft {
  const RequestFormDraft({
    required this.pickup,
    required this.delivery,
    required this.pickupPreferred,
    required this.deliveryPreferred,
    required this.category,
    required this.title,
    required this.description,
    required this.weight,
    required this.length,
    required this.width,
    required this.height,
    required this.declaredValue,
    required this.handlingNotes,
    required this.reward,
    required this.fragile,
    required this.readyStart,
    required this.readyEnd,
    required this.deadline,
    required this.ackDescription,
    required this.ackLegal,
    required this.ackProhibited,
    required this.ackValue,
    required this.ackCustoms,
    required this.step,
    required this.photoFilePath,
    required this.photoMime,
    required this.photoIdempotencyKey,
    required this.photoMediaId,
  });

  final CanonicalPlace? pickup;
  final CanonicalPlace? delivery;
  final AppLocation? pickupPreferred;
  final AppLocation? deliveryPreferred;
  final ItemCategory? category;

  final String title;
  final String description;
  final String weight;
  final String length;
  final String width;
  final String height;
  final String declaredValue;
  final String handlingNotes;
  final String reward;

  final bool fragile;
  final DateTime? readyStart;
  final DateTime? readyEnd;
  final DateTime? deadline;
  final bool ackDescription;
  final bool ackLegal;
  final bool ackProhibited;
  final bool ackValue;
  final bool ackCustoms;
  final int step;

  /// The photo as picked. [photoMediaId] is set only when the upload
  /// finished; a file without one is an upload that was still in flight (or
  /// had failed), and Retry sends it again under [photoIdempotencyKey].
  final String? photoFilePath;
  final String? photoMime;
  final String? photoIdempotencyKey;
  final int? photoMediaId;
}

/// The one unfinished draft kept for this sign-in.
///
/// A plain object behind [requestDraftStoreProvider]: the screen that writes
/// it is gone by the time it writes, and the next open reads it before the
/// first frame.
class RequestDraftStore {
  int? userId;
  RequestFormDraft? draft;

  void save({required int? userId, required RequestFormDraft draft}) {
    this.userId = userId;
    this.draft = draft;
  }

  void clear() {
    userId = null;
    draft = null;
  }
}

final requestDraftStoreProvider = Provider<RequestDraftStore>(
  (ref) => RequestDraftStore(),
);
