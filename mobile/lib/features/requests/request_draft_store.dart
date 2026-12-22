/// One encrypted posting draft per account, scoped to its current sign-in.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session/session.dart';
import '../../core/session/token_store.dart';
import '../../core/time/clock.dart';
import '../../domain/canonical_place.dart';
import 'product_editor.dart';

/// Every input of the posting form, as it stood when the sender left.
///
/// Immutable on purpose: this is a snapshot, not a view of live controllers.
class RequestFormDraft {
  const RequestFormDraft({
    required this.generation,
    required this.pickup,
    required this.delivery,
    required this.products,
    required this.title,
    required this.length,
    required this.width,
    required this.height,
    required this.handlingNotes,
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

  final String generation;
  final CanonicalPlace? pickup;
  final CanonicalPlace? delivery;

  /// The declared product lines, raw strings included, so a half-typed line
  /// comes back exactly as it was left.
  final List<ProductDraft> products;

  final String title;

  /// The single parcel dimension set, kept as typed.
  final String length;
  final String width;
  final String height;
  final String handlingNotes;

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

  // Only catalogue places. No coordinates, preferred points or photo bytes.
  static Map<String, dynamic>? _place(CanonicalPlace? place) => place == null
      ? null
      : {
          'id': place.id,
          'country_code': place.countryCode,
          'place_type': place.type.name,
          'name': place.name,
          'display_label': place.displayLabel,
          'parent_name': place.parentName,
          'parent_admin_level': place.parentAdminLevel,
          'iata_code': place.iataCode,
          'matching_locality_id': place.matchingLocalityId,
          'matching_locality_name': place.matchingLocalityName,
          'time_zone': place.timeZone,
          'available_for_matching': place.availableForMatching,
        };

  Map<String, dynamic> toJson() => {
    'generation': generation,
    'pickup': _place(pickup),
    'delivery': _place(delivery),
    'products': [for (final line in products) line.toJson()],
    'title': title,
    'length': length,
    'width': width,
    'height': height,
    'handlingNotes': handlingNotes,
    'fragile': fragile,
    'ackDescription': ackDescription,
    'ackLegal': ackLegal,
    'ackProhibited': ackProhibited,
    'ackValue': ackValue,
    'ackCustoms': ackCustoms,
    'readyStart': readyStart?.toUtc().toIso8601String(),
    'readyEnd': readyEnd?.toUtc().toIso8601String(),
    'deadline': deadline?.toUtc().toIso8601String(),
    'photoFilePath': photoFilePath,
    'photoMime': photoMime,
    'photoIdempotencyKey': photoIdempotencyKey,
    'step': step,
    'photoMediaId': photoMediaId,
  };

  factory RequestFormDraft.fromJson(Map<String, dynamic> json) {
    CanonicalPlace? place(String key) {
      final raw = json[key];
      if (raw == null) return null;
      final place = CanonicalPlace.fromJson(raw as Map<String, dynamic>);
      if (place.id <= 0 || place.displayLabel.isEmpty) {
        throw const FormatException('place');
      }
      return place;
    }

    DateTime? date(String key) =>
        json[key] == null ? null : DateTime.parse(json[key] as String);

    final generation = json['generation'] as String;
    if (generation.length != 36) throw const FormatException('generation');
    if (json['photoFilePath'] != null &&
        json['photoMediaId'] == null &&
        (json['photoIdempotencyKey'] as String? ?? '').isEmpty) {
      throw const FormatException('photo key');
    }
    final rawProducts = json['products'];
    if (rawProducts is! List ||
        rawProducts.isEmpty ||
        rawProducts.length > 20 ||
        rawProducts.any((line) => line is! Map)) {
      throw const FormatException('products');
    }
    final products = [
      for (final line in rawProducts)
        ProductDraft.fromJson(Map<String, dynamic>.from(line as Map)),
    ];
    return RequestFormDraft(
      generation: generation,
      pickup: place('pickup'),
      delivery: place('delivery'),
      products: List.unmodifiable(products),
      title: json['title'] as String,
      length: json['length'] as String,
      width: json['width'] as String,
      height: json['height'] as String,
      handlingNotes: json['handlingNotes'] as String,
      fragile: json['fragile'] as bool,
      ackDescription: json['ackDescription'] as bool,
      ackLegal: json['ackLegal'] as bool,
      ackProhibited: json['ackProhibited'] as bool,
      ackValue: json['ackValue'] as bool,
      ackCustoms: json['ackCustoms'] as bool,
      readyStart: date('readyStart'),
      readyEnd: date('readyEnd'),
      deadline: date('deadline'),
      photoFilePath: json['photoFilePath'] as String?,
      photoMime: json['photoMime'] as String?,
      photoIdempotencyKey: json['photoIdempotencyKey'] as String?,
      step: json['step'] as int,
      photoMediaId: json['photoMediaId'] as int?,
    );
  }
}

class RequestDraftStore {
  RequestDraftStore(this._tokens, this._session, this._now);

  final TokenStore _tokens;
  final AccountSession? _session;
  final DateTime Function() _now;
  String _generation = randomUuid();
  bool _ended = false;

  String begin([String? restored]) => _generation = restored ?? randomUuid();

  bool owns(String generation) => !_ended && generation == _generation;

  Future<void> save(RequestFormDraft draft) async {
    final session = _session;
    if (session == null || !owns(draft.generation)) return;
    await _tokens.writeRequestDraft(
      session.accountId,
      jsonEncode({
        'accountId': session.accountId,
        'sid': session.sid,
        'savedAt': _now().toUtc().toIso8601String(),
        ...draft.toJson(),
      }),
    );
  }

  Future<RequestFormDraft?> load(int accountId) async {
    final session = _session;
    if (_ended || session == null || session.accountId != accountId) {
      return null;
    }
    final generation = _generation;
    final raw = await _tokens.readRequestDraft(accountId);
    if (raw == null || !owns(generation)) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final age = _now().difference(DateTime.parse(json['savedAt'] as String));
      if (json['sid'] == session.sid &&
          json['accountId'] == accountId &&
          !age.isNegative &&
          age < const Duration(hours: 24)) {
        return RequestFormDraft.fromJson(json);
      }
    } on Object {
      // A damaged record must never supply part of a new posting.
    }
    await _tokens.writeRequestDraft(accountId, null);
    return null;
  }

  Future<void> clear(int accountId) async {
    final previous = _generation;
    final next = begin();
    try {
      await _tokens.writeRequestDraft(accountId, null);
    } on Object {
      if (owns(next)) _generation = previous;
      rethrow;
    }
  }

  Future<void> clearOnSignOut(int accountId) {
    _ended = true;
    return clear(accountId);
  }
}

final requestDraftStoreProvider = Provider<RequestDraftStore>(
  (ref) => RequestDraftStore(
    ref.read(tokenStoreProvider),
    ref.read(accountSessionProvider),
    ref.read(clockProvider),
  ),
);
