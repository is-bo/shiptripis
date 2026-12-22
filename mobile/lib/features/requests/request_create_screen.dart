/// Posting a delivery request.
///
/// Five short pages, in the order a sender actually thinks: where and when,
/// what kind of thing, the parcel itself, how big, and a last look with the
/// price. Documents have no size, so their size page is not shown.
///
/// **The price is the server's fixed posting price.** The sender does not
/// choose a reward or a payment amount: the last step shows what the traveler
/// receives, Wassla's fee and the total, computed and frozen by the server. The
/// full total is paid before the request is published.
///
/// ## Validation, and why it is written this way (Phase 8F-B)
///
/// Device QA found a four-step form that could trap the person filling it in.
/// Three separate defects compounded:
///
/// 1. **The client and the server disagreed about what was required.** Parcel
///    dimensions were optional here and mandatory there, so a sender who left
///    them blank was waved through three steps and refused at the end. Which
///    parcels need a size is the server's rule; the two presets below only
///    fill the three sides (see [_SizePreset]).
/// 2. **The refusal was invisible.** The server answers a missing set with
///    `length_cm`/`width_cm`/`height_cm`, and no input on this screen was
///    bound to those keys. The form jumped back to the parcel step and said
///    nothing at all.
/// 3. **Correcting the field did not help.** [AppTextField] hands its
///    `errorText` to `TextFormField.validator`, so a standing server error
///    kept `Form.validate()` false; step validity was gated on `validate()`;
///    and the map of server errors was only ever cleared inside `_submit`,
///    which the gate made unreachable. The Next button was dead for the rest
///    of the form's life, with no way out but to abandon it.
///
/// The repair is structural rather than another `setState`:
///
/// * **This screen owns its validation.** There is no `Form` and no
///   `GlobalKey<FormState>`; every message shown is computed in
///   [_localProblems] or read from [_errors] and passed down as `errorText`.
///   One source of truth, and no widget-tree state that can go stale.
/// * **A server error is superseded the moment its field is edited.** A
///   verdict on a value that no longer exists is not a verdict; see
///   [FieldErrorMap.without].
/// * **A step is validated when the user tries to leave it**, and the first
///   invalid field is scrolled to and focused. Nothing is deferred to Post.
/// * **Post cannot bounce silently.** Every step is re-checked locally before
///   submitting, and a server field error moves to the owning step *and* says
///   so, in a notice, next to the marked field.
///
/// ## There is no Boost on this screen
///
/// A Boost is what a *published* request can be given later, when the sender
/// has watched it sit unmatched; it lives on the request detail screen and on
/// [BoostScreen], and is paid separately before it takes effect. Creation sends no Boost
/// field.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show ImageSource, XFile;

import '../../app/app_state.dart';
import '../../app/router.dart';
import '../../core/api/api_exception.dart';
import '../../core/media/pick_guard.dart';
import '../../core/media/pick_blocked_message.dart';
import '../../core/api/error_codes.dart';
import '../../core/format/locale_formats.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../core/session/token_store.dart' show randomUuid;
import '../../core/time/clock.dart';
import '../../core/time/place_clock.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/images.dart';
import '../../design/components/money.dart';
import '../../design/components/navigation.dart';
import '../../design/components/place.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/icons.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../design/typography.dart';
import '../../domain/delivery_request.dart';
import '../../domain/canonical_place.dart';
import '../../domain/parcel_catalogue.dart';
import '../../domain/pricing.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/legal_links.dart';
import '../common/size_pricing_note.dart';
import '../auth/email_gate.dart';
import 'product_editor.dart';
import 'request_draft_store.dart';
import 'request_form_parts.dart';
import 'request_labels.dart';
import 'request_quick_times.dart';

/// User-facing pricing failures are selected from structured API metadata.
/// Server prose is intentionally excluded because it is unlocalized and may
/// contain implementation details.
String requestPricingFailureMessage(BuildContext context, ApiException error) {
  if (error.kind == ApiFailureKind.validation ||
      error.kind == ApiFailureKind.conflict) {
    if (error.code != ApiErrorCode.routeInputsChanged &&
        error.code != ApiErrorCode.routePreflightMissing) {
      return L.of(context).stateUnexpectedBody;
    }
  }
  return describeFailure(context, error).body;
}

const _maxTitleLength = 160;

/// The two sizes a sender can pick off the shelf, and the exact answer.
///
/// The presets exist because most people know their parcel is "about a
/// shoebox" and will not reach for a tape measure. They are not a different
/// kind of measurement: choosing one writes its three sides into the ordinary
/// controllers, so the quote and the create call need no new field.
enum _SizePreset {
  small('30', '20', '15'),
  medium('40', '30', '20'),
  exact(null, null, null);

  const _SizePreset(this.lengthCm, this.widthCm, this.heightCm);

  final String? lengthCm;
  final String? widthCm;
  final String? heightCm;
}

/// The server's own ceiling (`MAX_UPLOAD_BYTES`). Checked here as well so a
/// 12 MB camera original is refused before it is pushed up a mobile uplink.
const _maxPhotoBytes = 10 * 1024 * 1024;

const _allowedPhotoTypes = {'image/jpeg', 'image/png', 'image/webp'};

/// Long edge and JPEG quality for a picked image.
///
/// A modern phone camera produces something like 4000×3000 and 6 MB. None of
/// that survives being looked at on a 400-point-wide card, and all of it has
/// to cross a connection this corridor cannot rely on. `image_picker` does the
/// resize in native code before the bytes ever reach Dart.
const _photoMaxEdge = 2048.0;
const _photoQuality = 88;

/// Opens the device's photo picker.
typedef ItemPhotoPicker = Future<XFile?> Function(ImageSource source);

/// The picker, behind a provider.
///
/// Two reasons rather than one. It keeps the resize policy in a single place
/// instead of at each call site, and it is the seam a widget test overrides —
/// there is no camera in a test runner, and a required photo whose only code
/// path is unreachable under test is a requirement nobody is checking.
final itemPhotoPickerProvider = Provider<ItemPhotoPicker>((ref) {
  final guard = ref.read(pickGuardProvider);
  return (source) => guard.pickImage(
    PickPurpose.itemPhoto,
    source: source,
    maxWidth: _photoMaxEdge,
    maxHeight: _photoMaxEdge,
    imageQuality: _photoQuality,
  );
});

/// Pricing inputs a widget test can start the form with.
///
/// Reaching the pricing step through the UI means driving date and time dials
/// three times over, which tests the pickers rather than the price. This opens
/// the real screen on its last step with the inputs a quote needs, so the
/// quote refresh, the stale-response guard and the totals card are exercised
/// exactly as they run on a phone (J6.3). Never used by the app.
@visibleForTesting
class RequestCreatePricingSeed {
  const RequestCreatePricingSeed({
    required this.pickup,
    required this.delivery,
    required this.readyStart,
    required this.readyEnd,
    required this.deadline,
    this.products = const [ProductDraft()],
    this.title,
    this.itemPhotoMediaId,
    this.lengthCm,
    this.widthCm,
    this.heightCm,
  });

  final CanonicalPlace pickup;
  final CanonicalPlace delivery;
  final DateTime readyStart;
  final DateTime readyEnd;
  final DateTime deadline;

  /// The declared product lines, with their raw strings. Optional, and a
  /// single blank line by default.
  final List<ProductDraft> products;

  /// The single contents title, when the form is not documents-only.
  final String? title;

  /// A staged photo id, as a successful upload would have produced.
  final int? itemPhotoMediaId;

  /// The three sides of the parcel, if the test wants one already measured.
  /// Restored through the same preset rule a kept draft is.
  final String? lengthCm;
  final String? widthCm;
  final String? heightCm;
}

/// A route chosen before the form opened — a trip found in Browse. The sender
/// still reviews and can change either end; this only saves them picking the
/// two cities again.
class RequestRoutePrefill {
  const RequestRoutePrefill({
    this.pickup,
    this.delivery,
    this.tripStops = const [],
  });

  final CanonicalPlace? pickup;
  final CanonicalPlace? delivery;

  /// The trip's own stops, when the form was opened from a trip. They become
  /// one-tap chips on the route step so the sender can change the segment
  /// without picking both cities again.
  final List<CanonicalPlace> tripStops;
}

class RequestCreateScreen extends ConsumerStatefulWidget {
  const RequestCreateScreen({super.key, this.prefill, this.debugPricingSeed});

  final RequestRoutePrefill? prefill;

  /// Test-only. See [RequestCreatePricingSeed].
  @visibleForTesting
  final RequestCreatePricingSeed? debugPricingSeed;

  @override
  ConsumerState<RequestCreateScreen> createState() =>
      RequestCreateScreenState();
}

/// The complete set sent to the draft pricing endpoint.
///
/// [products] is the canonical parsed list quoted and posted: equality compares
/// every line's data deeply, not the list identity, so a rebuilt but identical
/// declaration keeps the displayed quote tied to the values it was priced for.
@immutable
class RequestQuoteInputs {
  const RequestQuoteInputs({
    required this.pickupPlaceId,
    required this.deliveryPlaceId,
    required this.products,
    required this.lengthCm,
    required this.widthCm,
    required this.heightCm,
    required this.readyWindowEnd,
    required this.deadlineAt,
  });

  final int pickupPlaceId;
  final int deliveryPlaceId;
  final List<ParcelProduct> products;
  final double? lengthCm;
  final double? widthCm;
  final double? heightCm;
  final DateTime readyWindowEnd;
  final DateTime deadlineAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RequestQuoteInputs &&
          other.pickupPlaceId == pickupPlaceId &&
          other.deliveryPlaceId == deliveryPlaceId &&
          listEquals(other.products, products) &&
          other.lengthCm == lengthCm &&
          other.widthCm == widthCm &&
          other.heightCm == heightCm &&
          other.readyWindowEnd == readyWindowEnd &&
          other.deadlineAt == deadlineAt;

  @override
  int get hashCode => Object.hash(
    pickupPlaceId,
    deliveryPlaceId,
    Object.hashAll(products),
    lengthCm,
    widthCm,
    heightCm,
    readyWindowEnd,
    deadlineAt,
  );
}

bool requestQuoteIsCurrent(
  RequestQuoteInputs? quoted,
  RequestQuoteInputs? current,
) => quoted != null && quoted == current;

bool requestQuoteResponseMayApply({
  required int responseSequence,
  required int latestSequence,
  required RequestQuoteInputs requested,
  required RequestQuoteInputs? current,
}) =>
    responseSequence == latestSequence &&
    requestQuoteIsCurrent(requested, current);

class RequestCreateScreenState extends ConsumerState<RequestCreateScreen> {
  /// Every server field key this form has an input for. Anything outside it is
  /// surfaced as a form-level notice rather than silently dropped.
  ///
  /// Claiming a key is a promise that some widget renders it. `length_cm` and
  /// friends were claimed here while nothing displayed them, which is what
  /// turned a server refusal into a silent jump between steps — so the promise
  /// is asserted in [initState] rather than remembered.
  static const _claimedFields = {
    'pickup_place_id',
    'delivery_place_id',
    'ready_window_start',
    'ready_window_end',
    'deadline_at',
    'products',
    'dimensions',
    'length_cm',
    'width_cm',
    'height_cm',
    'title',
    'handling_notes',
    'fragile',
    'item_photo_media_id',
    'target_traveler_id',
    'description_is_accurate',
    'item_is_legal',
    'no_prohibited_goods',
    'declared_value_is_accurate',
    'customs_responsibilities_understood',
  };

  /// Which step owns which field, in the order the fields appear on screen.
  ///
  /// Read in both directions: to decide where a server error belongs, and to
  /// decide which invalid field to scroll to first. Keeping one ordered list
  /// rather than two is what stops the two answers drifting apart.
  static const _fieldsByStep = <int, List<String>>{
    _placesStep: [
      'pickup_place_id',
      'ready_window_start',
      'ready_window_end',
      'delivery_place_id',
      'deadline_at',
      'target_traveler_id',
    ],
    // The kind has no field of its own on the server: it is part of
    // `products`, whose refusals belong to the page that shows every item.
    _kindStep: ['kind'],
    _itemStep: ['item_photo_media_id', 'title', 'products', 'handling_notes'],
    _sizeStep: ['dimensions', 'length_cm', 'width_cm', 'height_cm', 'fragile'],
    _lastStep: [
      'description_is_accurate',
      'item_is_legal',
      'no_prohibited_goods',
      'declared_value_is_accurate',
      'customs_responsibilities_understood',
    ],
  };

  static const _placesStep = 0;
  static const _kindStep = 1;
  static const _itemStep = 2;
  static const _sizeStep = 3;
  static const _lastStep = 4;

  /// The pages this parcel goes through.
  List<int> get _steps => [
    for (final step in _fieldsByStep.keys)
      if (step != _sizeStep || !_productsAreEnvelopeOnly) step,
  ];

  /// The category key that makes dimensions compulsory. It is a catalogue
  /// key, never an offered list.
  static const _electronicsKey = 'electronics';

  final _title = TextEditingController();
  final _length = TextEditingController();
  final _width = TextEditingController();
  final _height = TextEditingController();
  final _handlingNotes = TextEditingController();

  /// One anchor per field that can carry an error, so an invalid field can be
  /// scrolled into view rather than merely coloured red somewhere off-screen.
  final _anchors = <String, GlobalKey>{};
  final _focusNodes = <String, FocusNode>{};

  /// The page's one scroll view. Owned here so a step change can put the new
  /// step back at its top, where its first question is.
  final _scroll = ScrollController();

  CanonicalPlace? _pickup;
  CanonicalPlace? _delivery;
  bool _fragile = false;

  /// The declared product lines. Always at least one line.
  List<ProductDraft> _products = const [ProductDraft()];

  /// Which size the sender chose, if any. Presets keep their numbers in the
  /// ordinary dimension controllers; [exact] is the three fields.
  _SizePreset? _sizePreset;

  DateTime? _readyStart;
  DateTime? _readyEnd;
  DateTime? _deadline;

  bool _ackDescription = false;
  bool _ackLegal = false;
  bool _ackProhibited = false;
  bool _ackValue = false;
  bool _ackCustoms = false;

  // ---- the required item photo ---------------------------------------------

  /// The file as picked. Kept across a failed upload so a storage hiccup never
  /// sends the sender back to the gallery for a photo they already chose.
  XFile? _photoFile;
  String? _photoMime;

  /// Identifies the *file*, not the attempt. Regenerated only when a different
  /// image is chosen, so Retry re-attaches to the row the first attempt may
  /// already have written instead of leaving a duplicate behind.
  String? _photoIdempotencyKey;

  /// The staged media id the create call will consume. Non-null exactly when
  /// the photo requirement is locally satisfied.
  int? _photoMediaId;

  ItemPhotoState _photoState = ItemPhotoState.empty;
  double _photoProgress = 0;

  /// A client-side refusal (too big, wrong type) — not a server one.
  String? _photoLocalError;
  ApiException? _photoFailure;

  int _step = 0;
  bool _busy = false;

  /// Steps whose problems should be visible. A step joins this set once the
  /// user has tried to leave it, or once the server has refused something on
  /// it — and never leaves, so walking back to a step still shows what is
  /// wrong with it.
  final _revealed = <int>{};

  /// True when the last submission was refused with a field error, so the
  /// jump back to the owning step can explain itself instead of just
  /// happening.
  bool _bouncedBySubmit = false;

  FieldErrorMap _errors = const FieldErrorMap.empty();

  /// The server refused a product or proof input against its current
  /// catalogue; the notice offers a reload and the catalogue refetches.
  bool _serverProductsStale = false;
  bool _serverProofRequired = false;

  /// Read once in [initState] and written in [dispose], where `ref` is gone.
  late final RequestDraftStore _draftStore;
  late final int? _accountId;
  late String _generation;
  bool _loadingDraft = false;
  Future<void>? _draftLoad;
  Object? _loadError;
  bool _picking = false;

  /// True while the restored draft is the one on screen.
  bool _restoredDraft = false;

  /// The page it opened on. The notice shows there and on the first page.
  int? _restoredStep;

  /// Set once the server has created the request, so its draft is not kept.
  bool _posted = false;

  PostingPrice? _pricingQuote;
  bool _pricingLoading = false;
  String? _pricingError;

  /// Which request is the latest. A response from any earlier one is dropped,
  /// so a slow quote for €40.00 can never land after a quick one for €30.00 and
  /// put the wrong total on screen (J6.3).
  int _quoteSeq = 0;
  CancelToken? _quoteCancel;
  bool _quoteQueued = false;

  RequestQuoteInputs? _quotedInputs;

  @override
  void initState() {
    super.initState();
    // Suppressing a key from the catch-all notice is only safe if some step
    // owns it, because owning it is what puts it on screen and what decides
    // where a refusal sends the user. An unowned claim is a silent rejection
    // waiting to happen, so it fails here in debug rather than on a phone.
    assert(() {
      final owned = {for (final fields in _fieldsByStep.values) ...fields};
      final orphans = _claimedFields.difference(owned);
      if (orphans.isEmpty) return true;
      throw StateError(
        'These server fields are claimed but no step renders them: '
        '${orphans.toList()..sort()}',
      );
    }());
    _draftStore = ref.read(requestDraftStoreProvider);
    _accountId = ref.read(accountProvider)?.id;
    _generation = _draftStore.begin();
    final seed = widget.debugPricingSeed;
    if (seed != null) {
      // A seeded open is a test's, never a sender's: it restores nothing and
      // leaves nothing to restore.
      _pickup = seed.pickup;
      _delivery = seed.delivery;
      _products = _normalizeProducts(seed.products);
      _readyStart = seed.readyStart;
      _readyEnd = seed.readyEnd;
      _deadline = seed.deadline;
      if (seed.title != null) _title.text = seed.title!;
      if (seed.lengthCm != null) _length.text = seed.lengthCm!;
      if (seed.widthCm != null) _width.text = seed.widthCm!;
      if (seed.heightCm != null) _height.text = seed.heightCm!;
      _restoreSizeChoice();
      if (seed.itemPhotoMediaId != null) {
        _photoMediaId = seed.itemPhotoMediaId;
        _photoState = ItemPhotoState.ready;
      }
      _step = _lastStep;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetchPricingQuote();
      });
    } else {
      _pickup = widget.prefill?.pickup;
      _delivery = widget.prefill?.delivery;
      // Opening from a trip is a fresh intent. Replace the older draft
      // only when this form is checkpointed or left.
      if (widget.prefill == null && _accountId != null) {
        _loadingDraft = true;
        _draftLoad = _loadDraft();
      }
    }
  }

  Future<void> _loadDraft() async {
    try {
      final draft = await _draftStore.load(_accountId!);
      if (!mounted) return;
      final path = draft?.photoFilePath;
      final missing =
          path != null &&
          draft?.photoMediaId == null &&
          !await File(path).exists();
      if (!mounted || !_draftStore.owns(_generation)) return;
      setState(() {
        _loadingDraft = false;
        if (draft != null) _restoreDraft(draft, missing: missing);
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingDraft = false;
        _loadError = error;
      });
    }
  }

  Future<bool> _checkpoint(String failure) async {
    final generation = _generation;
    if (_accountId == null || !_draftStore.owns(generation)) return false;
    try {
      await _draftStore.save(_snapshotDraft());
      return mounted && _draftStore.owns(generation);
    } on Object {
      if (mounted && _draftStore.owns(generation)) {
        AppSnack.failure(context, null, fallback: failure);
      }
      return false;
    }
  }

  @override
  void dispose() {
    // Keep what the sender typed unless the request was actually posted, and
    // never keep an untouched form: "we kept what you entered" over an empty
    // form is a lie.
    if (!_posted &&
        !_loadingDraft &&
        !_formIsUntouched &&
        widget.debugPricingSeed == null) {
      _draftStore.save(_snapshotDraft()).ignore();
    }
    _quoteCancel?.cancel();
    _title.dispose();
    _length.dispose();
    _width.dispose();
    _height.dispose();
    _handlingNotes.dispose();
    _scroll.dispose();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// Puts a kept draft back, exactly as the sender left it.
  void _restoreDraft(RequestFormDraft draft, {required bool missing}) {
    _generation = _draftStore.begin(draft.generation);
    _pickup = draft.pickup;
    _delivery = draft.delivery;
    _products = _normalizeProducts(draft.products);
    _title.text = draft.title;
    _length.text = draft.length;
    _width.text = draft.width;
    _height.text = draft.height;
    _handlingNotes.text = draft.handlingNotes;
    _fragile = draft.fragile;
    _restoreSizeChoice();
    _readyStart = draft.readyStart;
    _readyEnd = draft.readyEnd;
    _deadline = draft.deadline;
    _ackDescription = draft.ackDescription;
    _ackLegal = draft.ackLegal;
    _ackProhibited = draft.ackProhibited;
    _ackValue = draft.ackValue;
    _ackCustoms = draft.ackCustoms;
    _step = draft.step.clamp(0, _lastStep);
    final path = draft.photoFilePath;
    if (missing) {
      _step = _itemStep;
      _revealed.add(_step);
    } else if (path != null || draft.photoMediaId != null) {
      if (path != null) _photoFile = XFile(path, mimeType: draft.photoMime);
      _photoMime = draft.photoMime;
      _photoIdempotencyKey = draft.photoIdempotencyKey;
      _photoMediaId = draft.photoMediaId;
      // A file with no media id is an upload that never finished. It is kept
      // as a failed state so Retry sends it again under the same key.
      _photoState = draft.photoMediaId == null
          ? ItemPhotoState.failed
          : ItemPhotoState.ready;
    }
    _restoredDraft = true;
    _restoredStep = _step;
    if (_step == _lastStep) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetchPricingQuote();
      });
    }
  }

  List<ProductDraft> _normalizeProducts(List<ProductDraft> incoming) =>
      incoming.isEmpty
      ? const [ProductDraft()]
      : List<ProductDraft>.unmodifiable(incoming);

  RequestFormDraft _snapshotDraft() => RequestFormDraft(
    generation: _generation,
    pickup: _pickup,
    delivery: _delivery,
    products: _products,
    title: _title.text,
    length: _length.text,
    width: _width.text,
    height: _height.text,
    handlingNotes: _handlingNotes.text,
    fragile: _fragile,
    readyStart: _readyStart,
    readyEnd: _readyEnd,
    deadline: _deadline,
    ackDescription: _ackDescription,
    ackLegal: _ackLegal,
    ackProhibited: _ackProhibited,
    ackValue: _ackValue,
    ackCustoms: _ackCustoms,
    step: _step,
    photoFilePath: _photoFile?.path,
    photoMime: _photoMime,
    photoIdempotencyKey: _photoIdempotencyKey,
    photoMediaId: _photoMediaId,
  );

  /// "Start over": forget the kept draft and empty the form.
  Future<void> _startOver() async {
    if (_busy || _picking || _photoState == ItemPhotoState.uploading) return;
    setState(() => _busy = true);
    try {
      await _draftStore.clear(_accountId!);
      if (!mounted) return;
      _generation = _draftStore.begin();
      _resetForm();
    } on Object {
      if (mounted) {
        AppSnack.failure(
          context,
          null,
          fallback: L.of(context).stateUnexpectedBody,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _resetForm() {
    _quoteCancel?.cancel();
    setState(() {
      _restoredDraft = false;
      _pickup = null;
      _delivery = null;
      _products = const [ProductDraft()];
      _title.clear();
      _length.clear();
      _width.clear();
      _height.clear();
      _handlingNotes.clear();
      _fragile = false;
      _sizePreset = null;
      _readyStart = null;
      _readyEnd = null;
      _deadline = null;
      _ackDescription = false;
      _ackLegal = false;
      _ackProhibited = false;
      _ackValue = false;
      _ackCustoms = false;
      _step = 0;
      _editingReady = false;
      _noteOpen = false;
      _photoFile = null;
      _photoMime = null;
      _photoIdempotencyKey = null;
      _photoMediaId = null;
      _photoState = ItemPhotoState.empty;
      _photoProgress = 0;
      _photoLocalError = null;
      _photoFailure = null;
      _errors = const FieldErrorMap.empty();
      _serverProductsStale = false;
      _serverProofRequired = false;
      _revealed.clear();
      _bouncedBySubmit = false;
      _pricingQuote = null;
      _quotedInputs = null;
      _pricingLoading = false;
      _pricingError = null;
    });
  }

  GlobalKey _anchor(String field) => _anchors.putIfAbsent(field, GlobalKey.new);

  FocusNode _focus(String field) =>
      _focusNodes.putIfAbsent(field, FocusNode.new);

  // -------------------------------------------------------------------------
  // Local validation
  //
  // Every rule the device can decide for itself lives here, keyed by the same
  // field names the server uses. Anything with a business meaning — whether a
  // corridor is servable, whether a place is matchable — stays the server's
  // call and arrives through [FieldErrorMap].
  // -------------------------------------------------------------------------

  bool get _dimensionsPartial {
    final filled = [
      _length,
      _width,
      _height,
    ].where((c) => c.text.trim().isNotEmpty).length;
    return filled != 0 && filled != 3;
  }

  bool get _dimensionsEmpty =>
      _length.text.trim().isEmpty &&
      _width.text.trim().isEmpty &&
      _height.text.trim().isEmpty;

  /// An envelope-only parcel: every line resolves to an envelope node of the
  /// current destination catalogue. A mixed parcel keeps the physical rules.
  bool get _productsAreEnvelopeOnly {
    final categories = _loadedCategories();
    if (categories == null || categories.isEmpty || _products.isEmpty) {
      return false;
    }
    return _products.every(
      (line) => catalogueNodeFor(line, categories)?.isEnvelope == true,
    );
  }

  /// Any electronics line makes the single parcel dimension set compulsory.
  bool get _hasElectronicsLine =>
      _products.any((line) => line.category == _electronicsKey);

  bool get _productsUntouched =>
      _products.length == 1 && _products.first == const ProductDraft();

  /// Categories already loaded for the current destination. Null before a
  /// destination is chosen (no lookup is made) or while it is still loading.
  List<ParcelCategory>? _loadedCategories() {
    final delivery = _delivery;
    if (delivery == null) return null;
    final async = ref.read(parcelCategoriesProvider(delivery.id));
    return async.hasValue ? async.requireValue : null;
  }

  List<ParcelProduct>? _parsedProducts({bool requireProof = true}) {
    final categories = _loadedCategories();
    if (categories == null || categories.isEmpty) return null;
    return parsedProducts(_products, categories, requireProof: requireProof);
  }

  String? _productsProblem(L l) {
    final categories = _loadedCategories();
    if (categories == null || categories.isEmpty) {
      return l.parcelCategoryUnavailable;
    }
    return parsedProducts(_products, categories) == null
        ? l.formFixBeforeContinuing
        : null;
  }

  /// The size choice the three typed values express.
  _SizePreset? _presetOfSize() {
    final length = _length.text.trim();
    final width = _width.text.trim();
    final height = _height.text.trim();
    if (length == _SizePreset.small.lengthCm &&
        width == _SizePreset.small.widthCm &&
        height == _SizePreset.small.heightCm) {
      return _SizePreset.small;
    }
    if (length == _SizePreset.medium.lengthCm &&
        width == _SizePreset.medium.widthCm &&
        height == _SizePreset.medium.heightCm) {
      return _SizePreset.medium;
    }
    return length.isEmpty && width.isEmpty && height.isEmpty
        ? null
        : _SizePreset.exact;
  }

  /// A kept draft carries numbers, not a choice; this is where they become one.
  void _restoreSizeChoice() {
    _sizePreset = _presetOfSize();
  }

  String? _requiredText(L l, TextEditingController controller, int maxLength) {
    final value = controller.text.trim();
    if (value.isEmpty) return l.validationRequired;
    if (value.characters.length > maxLength) {
      return l.validationTooLong(maxLength);
    }
    return null;
  }

  /// A single dimension's *shape*. Emptiness is fine — the group rule below
  /// decides whether an empty set is a problem.
  String? _dimensionShape(L l, TextEditingController controller) {
    final raw = controller.text.trim();
    if (raw.isEmpty) return null;
    final value = parseDecimalInput(raw);
    if (value == null) return l.validationNumberInvalid;
    return value > 0 ? null : l.validationMustBePositive;
  }

  /// True when the form holds nothing worth coming back to.
  bool get _formIsUntouched =>
      _step == 0 &&
      _pickup == null &&
      _delivery == null &&
      _productsUntouched &&
      _photoFile == null &&
      _photoMediaId == null &&
      _readyStart == null &&
      _readyEnd == null &&
      _deadline == null &&
      !_fragile &&
      _sizePreset == null &&
      !_ackDescription &&
      !_ackLegal &&
      !_ackProhibited &&
      !_ackValue &&
      !_ackCustoms &&
      [
        _title,
        _length,
        _width,
        _height,
        _handlingNotes,
      ].every((controller) => controller.text.isEmpty);

  /// Everything wrong with [step] right now, keyed by server field name.
  ///
  /// Reads controllers, state and the watched destination catalogue; nothing
  /// is cached, so "the button works the instant the field is fixed" stays
  /// true.
  Map<String, String> _localProblems(L l, int step) {
    final problems = <String, String>{};
    switch (step) {
      case _placesStep:
        if (_pickup == null) problems['pickup_place_id'] = l.validationRequired;
        if (_delivery == null) {
          problems['delivery_place_id'] = l.validationRequired;
        } else if (_pickup != null && _pickup!.id == _delivery!.id) {
          problems['delivery_place_id'] = l.validationSelectOne;
        }
        if (_readyStart == null) {
          problems['ready_window_start'] = l.validationRequired;
        }
        if (_readyEnd == null) {
          problems['ready_window_end'] = l.validationRequired;
        } else if (_readyStart != null && !_readyEnd!.isAfter(_readyStart!)) {
          problems['ready_window_end'] = l.validationReadyWindowOrder;
        }
        final deadline = _deadline;
        if (deadline == null) {
          problems['deadline_at'] = l.validationRequired;
        } else if (!deadline.isAfter(DateTime.now())) {
          problems['deadline_at'] = l.validationDateInPast;
        } else if (_readyEnd != null && deadline.isBefore(_readyEnd!)) {
          problems['deadline_at'] = l.validationDeadlineBeforeReady;
        }
      case _kindStep:
        final categories = _loadedCategories();
        if (categories == null || categories.isEmpty) {
          problems['kind'] = l.parcelCategoryUnavailable;
        } else if (catalogueNodeFor(_products.first, categories) == null) {
          problems['kind'] = l.validationSelectOne;
        }
      case _itemStep:
        if (_photoMediaId == null) {
          problems['item_photo_media_id'] = switch (_photoState) {
            ItemPhotoState.uploading => l.requestItemPhotoUploading,
            ItemPhotoState.failed => l.requestItemPhotoUploadFailed,
            _ => _photoLocalError ?? l.requestItemPhotoRequired,
          };
        }
        // Direct documents carry no "what's inside", size or fragility: the
        // category says what they are and the server prices them by it, and
        // whatever the sender typed earlier stays in the controllers for a
        // switch back.
        if (!_productsAreEnvelopeOnly) {
          final title = _requiredText(l, _title, _maxTitleLength);
          if (title != null) problems['title'] = title;
        }
        final productsProblem = _productsProblem(l);
        if (productsProblem != null) problems['products'] = productsProblem;
      case _sizeStep:
        for (final (field, controller) in <(String, TextEditingController)>[
          ('length_cm', _length),
          ('width_cm', _width),
          ('height_cm', _height),
        ]) {
          final shape = _dimensionShape(l, controller);
          if (shape != null) problems[field] = shape;
        }
        if (_dimensionsEmpty) {
          if (_hasElectronicsLine) {
            problems['dimensions'] = l.requestSizeRequired;
          }
        } else if (_dimensionsPartial) {
          problems['dimensions'] = l.requestDimensionsPartialFix;
        }
      default:
        if (!_ackDescription) {
          problems['description_is_accurate'] = l.validationRequired;
        }
        if (!_ackLegal) problems['item_is_legal'] = l.validationRequired;
        if (!_ackProhibited) {
          problems['no_prohibited_goods'] = l.validationRequired;
        }
        if (!_ackValue) {
          problems['declared_value_is_accurate'] = l.validationRequired;
        }
        if (!_ackCustoms) {
          problems['customs_responsibilities_understood'] =
              l.validationRequired;
        }
    }
    return problems;
  }

  /// Server errors still standing on [step].
  ///
  /// A standing error blocks the step, because the value it refused has not
  /// been changed. Editing the field clears it — see [_supersede].
  Iterable<String> _serverProblems(int step) =>
      _fieldsByStep[step]!.where((field) => _errors[field] != null);

  bool _stepIsValid(L l, int step) =>
      _localProblems(l, step).isEmpty && _serverProblems(step).isEmpty;

  /// Every step before [step] that is not yet valid — what stops the user
  /// jumping ahead, and what the final Post consults so it can never submit
  /// data the device already knows is incomplete.
  List<int> _incompleteStepsBefore(L l, int step) => [
    for (final earlier in _steps)
      if (earlier < step && !_stepIsValid(l, earlier)) earlier,
  ];

  /// The message to show for [field], or null.
  ///
  /// The server's verdict wins while it stands: it knows things the device
  /// does not. Local problems appear only once the step has been revealed, so
  /// an untouched form is not shouting at anyone.
  String? _errorFor(L l, String field, {int? step}) {
    final server = _errors[field];
    if (server != null) return server;
    final owner = step ?? _step;
    if (!_revealed.contains(owner)) return null;
    return _localProblems(l, owner)[field];
  }

  // -------------------------------------------------------------------------
  // Superseding stale server errors
  // -------------------------------------------------------------------------

  /// A text field's `onChanged`: drop the server errors on [fields] because
  /// the user just changed them, and re-render so the step's own validity —
  /// and with it the footer — reflects the new text.
  ///
  /// This is the fix for the dead Next button. The server refused a value; the
  /// value is now different; the refusal no longer describes anything. Keeping
  /// it would go on blocking the step over data the server has never seen. It
  /// is deliberately per-field: correcting a weight says nothing about a
  /// title, so a title's error survives.
  void Function(String) _onEdit(List<String> fields) => (_) {
    setState(() => _errors = _errors.without(fields));
  };

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  Future<void> offerRoute(RequestRoutePrefill? incoming) async {
    // Wait for the editor to be visible and any earlier draft to finish loading.
    await WidgetsBinding.instance.endOfFrame;
    await _draftLoad;
    if (!mounted || !_canReceiveRoute) return;
    final l = L.of(context);
    if (incoming == null || _busy || _loadingDraft || _loadError != null) {
      AppSnack.info(context, l.requestAlreadyOpen);
      return;
    }
    final places = [
      if (incoming.pickup != null) incoming.pickup!,
      if (incoming.delivery != null) incoming.delivery!,
    ];
    final apply = await confirmAction(
      context,
      title: l.requestAlreadyOpen,
      body: l.requestOfferRoute,
      consequence: InlineRoute(
        stops: [
          for (final place in places.isEmpty ? incoming.tripStops : places)
            InlineRouteStop(label: placeLabel(place)),
        ],
      ),
      confirmLabel: l.requestApplyRoute,
      cancelLabel: l.requestKeepRoute,
    );
    if (!mounted || !apply || !_canReceiveRoute || _busy) return;
    final previousDeliveryId = _delivery?.id;
    final nextDeliveryId = incoming.delivery?.id;
    _quoteCancel?.cancel();
    _quoteSeq++;
    setState(() {
      _pickup = incoming.pickup;
      _delivery = incoming.delivery;
      _tripStops = incoming.tripStops;
      _errors = _errors.without(const [
        'pickup_place_id',
        'delivery_place_id',
        'products',
      ]);
      _step = 0;
      _bouncedBySubmit = false;
      _pricingQuote = null;
      _quotedInputs = null;
      _pricingError = null;
      _pricingLoading = false;
    });
    if (nextDeliveryId != null && nextDeliveryId != previousDeliveryId) {
      ref.invalidate(parcelCategoriesProvider(nextDeliveryId));
    }
    _jumpToTop();
  }

  bool get _canReceiveRoute =>
      !_posted &&
      _draftStore.owns(_generation) &&
      _accountId == ref.read(accountProvider)?.id &&
      ModalRoute.isCurrentOf(context) == true;

  Future<void> _pickPlace({required bool isPickup}) async {
    final l = L.of(context);
    final chosen = await context.pickCanonicalPlace(
      title: isPickup ? l.requestPickupLocation : l.requestDeliveryLocation,
      current: isPickup ? _pickup : _delivery,
    );
    if (!mounted || chosen == null) return;
    _applyPlace(isPickup: isPickup, chosen: chosen);
  }

  /// Sets one end of the route, from the picker or from a quick chip.
  void _applyPlace({required bool isPickup, required CanonicalPlace chosen}) {
    final deliveryChanged = !isPickup && _delivery?.id != chosen.id;
    if (deliveryChanged) {
      _quoteCancel?.cancel();
      _quoteSeq++;
    }
    setState(() {
      if (isPickup) {
        _pickup = chosen;
        _errors = _errors.without(const ['pickup_place_id']);
      } else {
        _delivery = chosen;
        _errors = _errors.without(const ['delivery_place_id', 'products']);
        if (deliveryChanged) {
          _pricingQuote = null;
          _quotedInputs = null;
          _pricingError = null;
          _pricingLoading = false;
        }
      }
    });
    if (deliveryChanged) {
      ref.invalidate(parcelCategoriesProvider(chosen.id));
    }
  }

  /// A new declaration supersedes the old refusal of it; a change that adds or
  /// removes the electronics requirement also supersedes old size refusals.
  void _onProductsChanged(List<ProductDraft> lines) {
    final wasElectronics = _hasElectronicsLine;
    setState(() {
      _products = _normalizeProducts(lines);
      _serverProductsStale = false;
      _serverProofRequired = false;
      _errors = _errors.without(const ['products']);
      if (_hasElectronicsLine != wasElectronics) {
        _errors = _errors.without(const [
          'dimensions',
          'length_cm',
          'width_cm',
          'height_cm',
        ]);
      }
    });
  }

  void _retryCategories() {
    final delivery = _delivery;
    if (delivery == null) return;
    setState(() => _errors = _errors.without(const ['products']));
    ref.invalidate(parcelCategoriesProvider(delivery.id));
  }

  bool _isProofRefusal(ApiException error) {
    final code = error.code.raw.toLowerCase();
    if (code.contains('proof') && code != 'proof_not_required') return true;
    return _hasKeyLike(error.extras, 'proof');
  }

  bool _isStaleProductsRefusal(ApiException error) {
    final code = error.code.raw.toLowerCase();
    if (code.contains('product') ||
        code.contains('catalog') ||
        code.contains('categor') ||
        code == 'requires_approval') {
      return true;
    }
    // Nested per-line DRF errors (a list of maps) are preserved in extras;
    // a flat "products" message is an ordinary ceiling refusal.
    return error.extras.containsKey('products');
  }

  static bool _hasKeyLike(Object? value, String needle) {
    if (value is Map) {
      for (final entry in value.entries) {
        if ('${entry.key}'.toLowerCase().contains(needle)) return true;
        if (_hasKeyLike(entry.value, needle)) return true;
      }
    } else if (value is List) {
      for (final item in value) {
        if (_hasKeyLike(item, needle)) return true;
      }
    }
    return false;
  }

  List<ProductDraft> _withoutProofs(List<ProductDraft> lines) => [
    for (final line in lines)
      ProductDraft(
        category: line.category,
        subcategory: line.subcategory,
        description: line.description,
        quantity: line.quantity,
        weight: line.weight,
        value: line.value,
      ),
  ];

  /// Applies inside setState: records the refusal and, for a proof refusal,
  /// drops the staged proof ids so the sender must upload a fresh proof.
  void _applyServerProductRefusal({required bool proofRequired}) {
    _serverProductsStale = true;
    if (proofRequired) {
      _serverProofRequired = true;
      _products = _withoutProofs(_products);
    }
  }

  void _refetchCatalogue() {
    final delivery = _delivery;
    if (delivery != null) ref.invalidate(parcelCategoriesProvider(delivery.id));
  }

  void _reloadProducts() {
    setState(() {
      _serverProductsStale = false;
      _serverProofRequired = false;
      _errors = _errors.without(const ['products']);
      _pricingError = null;
    });
    _refetchCatalogue();
  }

  /// Picks a size from the segmented control.
  ///
  /// A preset writes its three sides into the ordinary controllers, so the
  /// quote and the create call cannot tell a preset from a measured parcel.
  /// The choice is a new answer to whatever the server refused, so the size's
  /// errors go with it.
  void _selectSize(_SizePreset preset) {
    setState(() {
      _sizePreset = preset;
      if (preset.lengthCm != null) {
        _length.text = preset.lengthCm!;
        _width.text = preset.widthCm!;
        _height.text = preset.heightCm!;
      }
      _errors = _errors.without(const [
        'dimensions',
        'length_cm',
        'width_cm',
        'height_cm',
      ]);
    });
  }

  Future<void> _pickReadyStart() async {
    final value = await pickMomentInZone(
      context,
      current: _readyStart,
      notBefore: null,
      zone: _pickup?.timeZone,
    );
    if (!mounted || value == null) return;
    setState(() {
      _readyStart = value;
      if (_readyEnd != null && !_readyEnd!.isAfter(value)) {
        _readyEnd = null;
      }
      _errors = _errors.without(const [
        'ready_window_start',
        'ready_window_end',
      ]);
    });
  }

  Future<void> _pickReadyEnd() async {
    final value = await pickMomentInZone(
      context,
      current: _readyEnd,
      notBefore: _readyStart,
      zone: _pickup?.timeZone,
    );
    if (!mounted || value == null) return;
    setState(() {
      _readyEnd = value;
      _editingReady = _readyStart == null;
      if (_deadline != null && _deadline!.isBefore(value)) {
        _deadline = null;
      }
      _errors = _errors.without(const ['ready_window_end', 'deadline_at']);
    });
  }

  Future<void> _pickDeadline() async {
    final value = await pickMomentInZone(
      context,
      current: _deadline,
      notBefore: _readyEnd,
      zone: _delivery?.timeZone,
    );
    if (!mounted || value == null) return;
    _applyDeadline(value);
  }

  void _applyDeadline(DateTime value) {
    setState(() {
      _deadline = value;
      _errors = _errors.without(const ['deadline_at']);
    });
  }

  /// Fills both pickup fields from one chip, clearing a deadline the new
  /// window no longer fits — exactly as picking the two times by hand does.
  void _applyPickupWindow(PickupWindow window) {
    setState(() {
      _readyStart = window.start;
      _readyEnd = window.end;
      _editingReady = false;
      if (_deadline != null && _deadline!.isBefore(window.end)) {
        _deadline = null;
      }
      _errors = _errors.without(const [
        'ready_window_start',
        'ready_window_end',
        'deadline_at',
      ]);
    });
  }

  // ---- the item photo ------------------------------------------------------

  Future<void> _pickPhoto(ImageSource source) async {
    if (_picking || _busy) return;
    final l = L.of(context);
    final generation = _generation;
    final XFile picked;
    final int bytes;
    setState(() => _picking = true);
    try {
      if (!await _checkpoint(l.photoPickBlocked)) return;
      final photo = await ref.read(itemPhotoPickerProvider)(source);
      if (photo == null || !mounted || !_draftStore.owns(generation)) return;
      picked = photo;
      bytes = await picked.length();
    } on Object catch (error) {
      if (mounted && _draftStore.owns(generation)) {
        AppSnack.failure(
          context,
          null,
          fallback: switch (error) {
            PickBlockedException() => l.pickBlocked(error),
            FileSystemException() => l.profilePhotoUnreadable,
            _ => l.profilePhotoPickFailed,
          },
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _picking = false);
    }
    if (!mounted || !_draftStore.owns(generation)) return;
    if (bytes > _maxPhotoBytes) {
      setState(() {
        _photoLocalError = l.requestItemPhotoTooLarge;
        _photoState = ItemPhotoState.empty;
      });
      return;
    }
    final mime = picked.mimeType ?? _mimeFromPath(picked.path);
    if (!_allowedPhotoTypes.contains(mime)) {
      setState(() {
        _photoLocalError = l.requestItemPhotoTypeNotAllowed;
        _photoState = ItemPhotoState.empty;
      });
      return;
    }

    setState(() {
      _photoFile = picked;
      _photoMime = mime;
      // A different file is a different upload, so it gets its own key. Two
      // photos of the same box can be byte-identical after the picker
      // re-encodes them, and collapsing those into one row would be worse
      // than an extra one.
      _photoIdempotencyKey = randomUuid();
      _photoMediaId = null;
      _photoLocalError = null;
      _photoFailure = null;
      _errors = _errors.without(const ['item_photo_media_id']);
    });
    await _uploadPhoto();
  }

  /// Uploads the chosen photo and keeps the id the request will consume.
  ///
  /// Deliberately on pick rather than on Post: by the time the sender reaches
  /// the last step the photo is already stored, so Post is one call, and a
  /// failure here costs a retry rather than a half-created request.
  Future<void> _uploadPhoto() async {
    final file = _photoFile;
    if (file == null || _photoState == ItemPhotoState.uploading) return;
    final generation = _generation;

    setState(() {
      _photoState = ItemPhotoState.uploading;
      _photoProgress = 0;
      _photoFailure = null;
    });

    try {
      if (!await _checkpoint(
        L.of(context).requestItemPhotoStorageUnavailable,
      )) {
        if (mounted && _draftStore.owns(generation)) {
          setState(() => _photoState = ItemPhotoState.failed);
        }
        return;
      }
      final media = await ref
          .read(requestRepositoryProvider)
          .stageItemPhoto(
            filePath: file.path,
            fileName: file.name,
            contentType: _photoMime,
            idempotencyKey: _photoIdempotencyKey,
            onProgress: (sent, total) {
              if (mounted && total > 0) {
                setState(() => _photoProgress = sent / total);
              }
            },
          );
      if (!mounted || !_draftStore.owns(generation)) return;
      setState(() {
        _photoMediaId = media.id;
        _photoState = ItemPhotoState.ready;
        _errors = _errors.without(const ['item_photo_media_id']);
      });
      _draftStore.save(_snapshotDraft()).ignore();
    } on FileSystemException {
      if (!mounted || !_draftStore.owns(generation)) return;
      _removePhoto();
      setState(() => _revealed.add(_itemStep));
    } on ApiException catch (error) {
      if (!mounted || !_draftStore.owns(generation)) return;
      // The file stays selected. A dropped connection is not a reason to make
      // someone photograph their parcel again.
      setState(() {
        _photoFailure = error;
        _photoState = ItemPhotoState.failed;
      });
    }
  }

  void _removePhoto() {
    setState(() {
      _photoFile = null;
      _photoMime = null;
      _photoMediaId = null;
      _photoIdempotencyKey = null;
      _photoState = ItemPhotoState.empty;
      _photoLocalError = null;
      _photoFailure = null;
    });
    _draftStore.save(_snapshotDraft()).ignore();
  }

  static String _mimeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    return '';
  }

  String _photoFailureCopy(L l, ApiException error) => switch (error.code.raw) {
    'parcel_photo_too_large' => l.requestItemPhotoTooLarge,
    'parcel_photo_media_type_unsupported' => l.requestItemPhotoTypeNotAllowed,
    'parcel_photo_storage_unavailable' => l.requestItemPhotoStorageUnavailable,
    'parcel_photo_missing' => l.requestItemPhotoRequired,
    _ => switch (error.statusCode) {
      413 => l.requestItemPhotoTooLarge,
      415 => l.requestItemPhotoTypeNotAllowed,
      _ => l.requestItemPhotoUploadFailed,
    },
  };

  // ---- navigation ----------------------------------------------------------

  /// Returns to a completed step.
  ///
  /// Backward only, and deliberately with no forward branch to be tempted by.
  /// [AppStepIndicator] does not turn a step the user has not reached into a
  /// control at all, so a future step cannot be tapped in the first place;
  /// every forward move goes through [_next], which validates the step being
  /// left. A step skipped is a required answer missing, and the only place
  /// that could surface is a 400 at the very end.
  void _goBackToStep(int target) {
    assert(target < _step, 'forward navigation must go through _next');
    if (target >= _step) return;
    setState(() {
      _step = target;
      _bouncedBySubmit = false;
    });
    _jumpToTop();
  }

  /// Puts a newly shown step at its top, and lets go of the keyboard the old
  /// step was using.
  ///
  /// Only ever called after a step change the user asked for. A refused Next
  /// or Post keeps the scroll where [announceAndFocusFirstProblem] sends it.
  void _jumpToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      FocusManager.instance.primaryFocus?.unfocus();
    });
  }

  void _next() {
    if (_busy || _posted) return;
    final l = L.of(context);
    setState(() {
      _revealed.add(_step);
      _bouncedBySubmit = false;
    });

    if (!_stepIsValid(l, _step)) {
      _announceAndFocusFirstProblem(l, _step);
      return;
    }
    if (_step < _lastStep) {
      setState(() {
        _step = _steps.firstWhere((step) => step > _step);
        _editingReady = false;
      });
      _jumpToTop();
      if (_step == _lastStep) {
        _fetchPricingQuote();
      }
      return;
    }

    // Post re-checks every step, not just this one. Discovering on the server
    // that step 1 was incomplete is exactly the round trip that made the form
    // feel like a trap.
    final blocking = _incompleteStepsBefore(l, _lastStep);
    if (blocking.isNotEmpty) {
      final first = blocking.first;
      setState(() {
        _revealed.addAll(blocking);
        _step = first;
      });
      _announceAndFocusFirstProblem(l, first);
      return;
    }
    final inputs = _currentQuoteInputs();
    if (inputs == null || !requestQuoteIsCurrent(_quotedInputs, inputs)) {
      if (!_pricingLoading) unawaited(_fetchPricingQuote());
      return;
    }
    _submit(inputs);
  }

  /// Fetches the quote once the destination catalogue is available on the
  /// review step: a seeded or restored open, and a catalogue retry resuming.
  void _queueQuoteIfNeeded() {
    if (_quoteQueued ||
        _step != _lastStep ||
        _busy ||
        _posted ||
        _pricingLoading ||
        _pricingError != null) {
      return;
    }
    if (_quoteIsCurrent || _currentQuoteInputs() == null) return;
    _quoteQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _quoteQueued = false;
      if (!mounted || _step != _lastStep || _busy || _posted) return;
      if (_pricingLoading || _pricingError != null || _quoteIsCurrent) return;
      if (_currentQuoteInputs() == null) return;
      unawaited(_fetchPricingQuote());
    });
  }

  Future<void> _fetchPricingQuote() async {
    final inputs = _currentQuoteInputs();
    if (inputs == null) return;

    final seq = ++_quoteSeq;
    _quoteCancel?.cancel();
    final cancel = _quoteCancel = CancelToken();

    setState(() {
      _pricingLoading = true;
      _pricingError = null;
    });

    try {
      final quote = await ref
          .read(requestRepositoryProvider)
          .quotePricingDraft(
            pickupPlaceId: inputs.pickupPlaceId,
            deliveryPlaceId: inputs.deliveryPlaceId,
            products: inputs.products,
            lengthCm: inputs.lengthCm,
            widthCm: inputs.widthCm,
            heightCm: inputs.heightCm,
            readyWindowEnd: inputs.readyWindowEnd,
            deadlineAt: inputs.deadlineAt,
            cancelToken: cancel,
          );
      if (!mounted) return;
      if (!requestQuoteResponseMayApply(
        responseSequence: seq,
        latestSequence: _quoteSeq,
        requested: inputs,
        current: _currentQuoteInputs(),
      )) {
        if (seq != _quoteSeq) return;
        setState(() => _pricingLoading = false);
        return;
      }
      setState(() {
        _pricingQuote = quote;
        _quotedInputs = inputs;
        _pricingLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _quoteSeq) return;
      final proofRefusal = _isProofRefusal(e);
      final staleRefusal = proofRefusal || _isStaleProductsRefusal(e);
      setState(() {
        _pricingLoading = false;
        if (staleRefusal) {
          _applyServerProductRefusal(proofRequired: proofRefusal);
        }
        _pricingError = staleRefusal
            ? L.of(context).staleTryAgain
            : requestPricingFailureMessage(context, e);
      });
      if (staleRefusal) _refetchCatalogue();
    } catch (_) {
      if (!mounted || seq != _quoteSeq) return;
      setState(() {
        _pricingLoading = false;
        _pricingError = L.of(context).stateUnexpectedBody;
      });
    }
  }

  RequestQuoteInputs? _currentQuoteInputs() {
    final pickup = _pickup;
    final delivery = _delivery;
    final readyEnd = _readyEnd;
    final deadline = _deadline;
    if (pickup == null ||
        delivery == null ||
        readyEnd == null ||
        deadline == null) {
      return null;
    }
    final products = _parsedProducts(requireProof: false);
    if (products == null) return null;

    // Documents-only parcels have no dimensions; a partial set is not a
    // volume, and any electronics line needs the three sides.
    double? length;
    double? width;
    double? height;
    if (!_productsAreEnvelopeOnly) {
      if (_dimensionsPartial) return null;
      if (_dimensionsEmpty) {
        if (_hasElectronicsLine) return null;
      } else {
        length = parseDecimalInput(_length.text);
        width = parseDecimalInput(_width.text);
        height = parseDecimalInput(_height.text);
        if (length == null ||
            width == null ||
            height == null ||
            length <= 0 ||
            width <= 0 ||
            height <= 0) {
          return null;
        }
      }
    }

    return RequestQuoteInputs(
      pickupPlaceId: pickup.id,
      deliveryPlaceId: delivery.id,
      products: products,
      lengthCm: length,
      widthCm: width,
      heightCm: height,
      readyWindowEnd: readyEnd,
      deadlineAt: deadline,
    );
  }

  /// True when [_pricingQuote] was priced for exactly what the form holds.
  bool get _quoteIsCurrent =>
      _pricingQuote != null &&
      requestQuoteIsCurrent(_quotedInputs, _currentQuoteInputs());

  /// Says what is wrong, then puts the cursor on it.
  ///
  /// Both halves matter. The announcement is the only feedback a screen-reader
  /// user gets from a button that declines to advance; the scroll is the only
  /// feedback a sighted user gets when the offending field is below the fold.
  void _announceAndFocusFirstProblem(L l, int step) {
    final problems = _localProblems(l, step);
    final standing = _serverProblems(step).toList();
    final ordered = _fieldsByStep[step]!
        .where(
          (field) => problems.containsKey(field) || standing.contains(field),
        )
        .toList();
    if (ordered.isEmpty) return;

    final count = ordered.length;
    final view = View.maybeOf(context);
    if (view != null) {
      // `sendAnnouncement` rather than the deprecated `announce`: the latter
      // reaches for the implicit view, which does not exist under multiple
      // windows. The message is the field's own error when there is one
      // problem, because "Fix 1 field" is strictly less useful than the
      // sentence that says what is wrong with it.
      unawaited(
        SemanticsService.sendAnnouncement(
          view,
          count == 1
              ? (problems[ordered.first] ??
                    _errors[ordered.first] ??
                    l.formFixBeforeContinuing)
              : l.formFixCountBeforeContinuing(count),
          Directionality.of(context),
        ),
      );
    }

    // After the frame, because the error text this scrolls to has only just
    // been asked for and is not laid out yet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = ordered.first;
      final anchorContext = _anchors[target]?.currentContext;
      if (anchorContext != null) {
        unawaited(
          Scrollable.ensureVisible(
            anchorContext,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            alignment: 0.15,
          ),
        );
      }
      _focusNodes[target]?.requestFocus();
    });
  }

  Future<void> _submit(RequestQuoteInputs inputs) async {
    if (_busy || _posted) return;
    // Create keeps the proof requirement; the quote never sends a proof id.
    final products = _parsedProducts();
    if (products == null) return;
    setState(() {
      _busy = true;
      _errors = const FieldErrorMap.empty();
      _bouncedBySubmit = false;
    });

    try {
      final documents = _productsAreEnvelopeOnly;
      final draft = DeliveryRequestDraft(
        pickupPlaceId: inputs.pickupPlaceId,
        deliveryPlaceId: inputs.deliveryPlaceId,
        readyWindowStart: _readyStart!,
        readyWindowEnd: _readyEnd!,
        deadlineAt: _deadline!,
        // Exactly the canonical products the quote was priced for.
        products: products,
        lengthCm: inputs.lengthCm,
        widthCm: inputs.widthCm,
        heightCm: inputs.heightCm,
        // Documents are named by their category, never by a title the field
        // kept from another category.
        title: documents
            ? itemCategoryLabel(L.of(context), ItemCategory.documents)
            : _title.text.trim(),
        // Nothing hidden travels for direct documents: fragile is stated false
        // because the tile is not shown for them.
        handlingNotes: _handlingNotes.text.trim(),
        fragile: documents ? false : _fragile,
        itemPhotoMediaId: _photoMediaId!,
        acknowledgements: SafetyAcknowledgements(
          descriptionIsAccurate: _ackDescription,
          itemIsLegal: _ackLegal,
          noProhibitedGoods: _ackProhibited,
          declaredValueIsAccurate: _ackValue,
          customsResponsibilitiesUnderstood: _ackCustoms,
        ),
      );

      // Persist the exact generation before a response can be lost.
      if (!await _checkpoint(L.of(context).stateUnexpectedBody)) return;
      final created = await ref
          .read(requestRepositoryProvider)
          .create(draft, idempotencyKey: _generation);
      _posted = true;
      if (_draftStore.owns(_generation)) {
        _draftStore.clear(_accountId!).ignore();
      }
      if (!mounted) return;
      refreshVolatileState(ref);

      // A request with a posting payment owed is `awaiting_deposit`: it
      // exists, but no traveller can see it. Sending the sender anywhere other
      // than the payment would leave them believing they had posted something.
      // Only an explicitly open request is "posted"; a replay may return no
      // order for a request pending approval or already refused.
      final id = '${created.request.id}';
      final status = created.request.status;
      if (created.postingDeposit != null ||
          status == RequestStatus.awaitingDeposit) {
        context.pushReplacementNamed(
          Routes.requestPayment,
          pathParameters: {'id': id},
        );
      } else {
        if (status == RequestStatus.open) {
          AppSnack.success(context, L.of(context).requestCreated);
        }
        context.pushReplacementNamed(
          Routes.requestDetail,
          pathParameters: {'id': id},
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      // A lost response followed by edits is a conflict. Keep the same key
      // and the edits while the sender reviews the request that already exists.
      final existing = error.intExtra('parcel_id');
      if (error.code == ApiErrorCode.idempotencyKeyReused &&
          _draftStore.owns(_generation) &&
          existing != null &&
          existing > 0) {
        final l = L.of(context);
        final view = await confirmAction(
          context,
          title: l.requestCreateTitle,
          body: l.requestAlreadyCreated,
          confirmLabel: l.paymentSuccessViewRequestAction,
        );
        if (view && mounted && _draftStore.owns(_generation)) {
          context.pushNamed(
            Routes.requestDetail,
            pathParameters: {'id': '$existing'},
          );
        }
        return;
      }
      _handleSubmitFailure(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A refused submission has to leave the user somewhere they can act.
  ///
  /// Moving to another step without a word is what the device QA saw. So the
  /// step is revealed, a notice at its head says the server refused this and
  /// the problem is marked below, and the first refused field is scrolled to.
  void _handleSubmitFailure(ApiException error) {
    // An unconfirmed email is not a problem with the form: send the person to
    // confirm and leave everything they typed exactly as it is.
    if (isEmailVerificationRequired(error)) {
      handleEmailVerificationRequired(context, error);
      return;
    }
    final l = L.of(context);
    var errors = FieldErrorMap.from(error);
    final proofRefusal = _isProofRefusal(error);
    final staleRefusal = proofRefusal || _isStaleProductsRefusal(error);
    if (staleRefusal && errors.isEmpty) {
      errors = FieldErrorMap({
        'products': [
          proofRefusal ? l.parcelProofRequired : l.parcelCategoryUnavailable,
        ],
      });
    }
    final owner = _stepOwning(errors);

    // A staged photo the server no longer recognises has to be re-taken; the
    // id we hold is worthless, and pretending otherwise would leave Post
    // failing forever on a photo that looks present.
    final photoGone =
        error.code == ApiErrorCode.parcelItemPhotoUnavailable ||
        errors['item_photo_media_id'] != null;

    setState(() {
      _errors = errors;
      if (staleRefusal) {
        _applyServerProductRefusal(proofRequired: proofRefusal);
      }
      if (photoGone) {
        _photoMediaId = null;
        _photoState = _photoFile == null
            ? ItemPhotoState.empty
            : ItemPhotoState.failed;
      }
      if (owner != null) {
        _revealed.add(owner);
        _bouncedBySubmit = owner != _step;
        _step = owner;
      }
    });
    if (staleRefusal) _refetchCatalogue();

    if (errors.isEmpty) {
      AppSnack.failure(context, error);
      return;
    }
    if (owner != null) _announceAndFocusFirstProblem(l, owner);
  }

  /// The earliest step that owns a rejected field, so the user lands on the
  /// question rather than on a banner about it.
  int? _stepOwning(FieldErrorMap errors) {
    for (final entry in _fieldsByStep.entries) {
      if (entry.value.any((field) => errors[field] != null)) {
        // Documents have no size page; what was refused shows on the item.
        return _steps.contains(entry.key) ? entry.key : _itemStep;
      }
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    if (_loadingDraft || _loadError != null) {
      return AppScaffold(
        topBar: AppTopBar(title: l.requestCreateTitle, showBack: true),
        body: _loadingDraft
            ? const Center(child: CircularProgressIndicator.adaptive())
            : AppErrorState(
                error: _loadError,
                onRetry: () {
                  setState(() {
                    _loadError = null;
                    _loadingDraft = true;
                  });
                  _draftLoad = _loadDraft();
                },
              ),
      );
    }
    final delivery = _delivery;
    // No destination, no catalogue lookup. Keyed by the delivery place so a
    // new destination reloads the catalogue for its country.
    final categoriesAsync = delivery == null
        ? null
        : ref.watch(parcelCategoriesProvider(delivery.id));
    final unclaimed = _errors.unclaimed(_claimedFields);
    final stepValid = _stepIsValid(l, _step);
    _queueQuoteIfNeeded();

    // There is deliberately no `Form` here. Its `validate()` was the vehicle
    // for the stale-error deadlock: `AppTextField` feeds its server
    // `errorText` into the validator, so one standing server error kept
    // `validate()` false forever while the only code that cleared server
    // errors sat behind that same gate. Validation is this screen's, computed
    // fresh in `_localProblems` and handed down as `errorText`.
    final steps = _steps;
    final previous = steps.where((step) => step < _step).lastOrNull;
    final ticksLeft = _ticksLeft;
    return PopScope(
      // The arrow and the phone's own back both go one page back; only the
      // first page leaves the form.
      canPop: previous == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && previous != null && !_busy) _goBackToStep(previous);
      },
      child: DismissKeyboardOnTap(
        child: AppScaffold(
          topBar: AppTopBar(
            title: _stepTitle(l, _step),
            subtitle: _step != _sizeStep
                ? null
                : _hasElectronicsLine
                ? l.requestSizeSubtitle
                : '${l.requestSizeSubtitle} ${l.fieldOptional}.',
            showBack: true,
            middle: AppStepIndicator(
              currentIndex: steps.indexOf(_step),
              steps: [for (final step in steps) _stepTitle(l, step)],
              onStepTapped: (index) => _goBackToStep(steps[index]),
            ),
          ),
          // One scroll view that lays out every child, step or not. A lazy one
          // forgets the fields a step has scrolled past, and an error on one of
          // them then has nothing to scroll back to.
          body: SingleChildScrollView(
            controller: _scroll,
            padding: AppScrollPadding.pageWithFooter(context, top: AppSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // What the form kept from the last visit. Start over is the
                // only way to decline it: carrying on from the restored answers
                // is what the notice is for.
                if (_restoredDraft &&
                    (_step == _restoredStep || _step == _placesStep)) ...[
                  InfoNotice(
                    message: l.requestDraftKept,
                    icon: Icons.history_rounded,
                    actionLabel: l.actionStartOver,
                    onAction:
                        _busy ||
                            _picking ||
                            _photoState == ItemPhotoState.uploading
                        ? null
                        : _startOver,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],

                if (unclaimed.isNotEmpty) ...[
                  InfoNotice(
                    message: unclaimed.join('\n'),
                    tone: StatusTone.bad,
                    icon: Icons.error_outline_rounded,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],

                // The explanation for a jump the user did not ask for. Without
                // it a rejected Post simply teleports them backwards.
                if (_bouncedBySubmit) ...[
                  InfoNotice(
                    message: l.formServerRefusedOnStep,
                    tone: StatusTone.bad,
                    icon: Icons.report_problem_outlined,
                  ),
                  const SizedBox(height: AppSpace.lg),
                ],

                ...switch (_step) {
                  _placesStep => _whereAndWhenStep(l),
                  _kindStep => _kindPage(l, categoriesAsync),
                  _itemStep => _itemPage(l, categoriesAsync),
                  _sizeStep => _sizePage(l),
                  _ => _reviewStep(l),
                },
              ],
            ),
          ),
          footer: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Next stays enabled on purpose. A disabled primary action with
              // nothing to explain it is the most common dead end in a form
              // like this; pressing it reveals exactly which fields are missing
              // and takes the user to the first one. What it will never do is
              // submit data the device already knows is incomplete.
              if (_revealed.contains(_step) &&
                  !stepValid &&
                  ticksLeft == 0) ...[
                InfoNotice(
                  message: _footerProblemMessage(l),
                  tone: StatusTone.bad,
                  icon: Icons.error_outline_rounded,
                ),
                const SizedBox(height: AppSpace.md),
              ],
              // The last page says how many boxes are left instead: the boxes
              // are all it asks for.
              AppButton(
                label: _step != _lastStep
                    ? l.actionNext
                    : ticksLeft > 0
                    ? l.requestTicksLeft(ticksLeft)
                    : l.requestPostAction,
                isLoading: _busy,
                onPressed: _busy || ticksLeft > 0 ? null : _next,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _stepTitle(L l, int step) => switch (step) {
    _placesStep => l.requestWhereWhenTitle,
    _kindStep => l.requestTypesTitle,
    _itemStep => l.requestItemTitle,
    _sizeStep => l.requestSizeTitle,
    _ => l.requestReviewTitle,
  };

  /// How many statements on the last page still wait for a tick.
  int get _ticksLeft => _step != _lastStep
      ? 0
      : [
          _ackDescription,
          _ackLegal,
          _ackProhibited,
          _ackValue,
          _ackCustoms,
        ].where((ticked) => !ticked).length;

  String _footerProblemMessage(L l) {
    final count =
        _localProblems(l, _step).length + _serverProblems(_step).length;
    return count <= 1
        ? l.formFixBeforeContinuing
        : l.formFixCountBeforeContinuing(count);
  }

  // ---- Step 1: where and when ----------------------------------------------

  /// The trip's stops, when the form was opened from one.
  late List<CanonicalPlace> _tripStops = widget.prefill?.tripStops ?? const [];

  /// One-tap pickup choices: the trip's stops except its last (a pickup there
  /// would leave nowhere to deliver), or the sender's recent cities until one
  /// is chosen.
  List<CanonicalPlace> get _pickupQuickPlaces {
    final stops = _tripStops;
    if (stops.isNotEmpty) {
      return stops.length < 2 ? const [] : stops.sublist(0, stops.length - 1);
    }
    return _pickup == null ? _recentCities(excludeId: _delivery?.id) : const [];
  }

  /// One-tap delivery choices: only the trip stops after the chosen pickup,
  /// or the sender's recent cities until one is chosen.
  List<CanonicalPlace> get _deliveryQuickPlaces {
    final stops = _tripStops;
    if (stops.isNotEmpty) {
      final index = stops.indexWhere((stop) => stop.id == _pickup?.id);
      if (index < 0 || index + 1 >= stops.length) return const [];
      return stops.sublist(index + 1);
    }
    return _delivery == null ? _recentCities(excludeId: _pickup?.id) : const [];
  }

  /// The sender's own recent cities, newest first and never repeated: the
  /// catalogue places their past requests name, one per city. Loading and a
  /// failure both mean no chips, never a spinner in the middle of a form.
  List<CanonicalPlace> _recentCities({int? excludeId}) {
    final requests = ref.watch(myRequestsProvider).value;
    if (requests == null) return const [];
    final seen = <int>{};
    final cities = <CanonicalPlace>[];
    for (final request in requests) {
      for (final place in [request.pickupPlace, request.deliveryPlace]) {
        if (place == null) continue;
        // Matching speaks in cities: an airport chip stands for the city it
        // serves.
        final city = PlaceRef.fromCanonical(place).toLocality();
        if (city.id == excludeId || !seen.add(city.id)) continue;
        cities.add(city);
        if (cities.length == 4) return cities;
      }
    }
    return cities;
  }

  Widget _placeChips({
    required List<CanonicalPlace> places,
    required CanonicalPlace? selected,
    required ValueChanged<CanonicalPlace> onPicked,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
    child: Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.xs,
      children: [
        for (final place in places)
          ChoiceChip(
            label: Text(placeLabel(place)),
            selected: selected?.id == place.id,
            onSelected: (value) {
              if (value) onPicked(place);
            },
          ),
      ],
    ),
  );

  /// True while the pickup window's own two fields are open for a change.
  bool _editingReady = false;

  Widget _fieldError(String message) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpace.sm),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: context.colors.danger),
      ),
    ),
  );

  Widget _question(String words) => Padding(
    padding: const EdgeInsets.only(top: AppSpace.sm, bottom: AppSpace.sm),
    child: Text(
      words,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(color: context.colors.textSecondary),
    ),
  );

  /// One end of the route: the city, or what to choose.
  List<Widget> _placeRow(
    L l, {
    required bool isPickup,
    required List<CanonicalPlace> quick,
  }) {
    final place = isPickup ? _pickup : _delivery;
    final field = isPickup ? 'pickup_place_id' : 'delivery_place_id';
    final error = _errorFor(l, field);
    return [
      AppRow(
        key: _anchor(field),
        title: place == null
            ? (isPickup ? l.requestPickupLocation : l.requestDeliveryLocation)
            : placeLabel(place),
        subtitle: place == null
            ? (isPickup ? l.requestPickupHint : l.requestDeliveryHint)
            : isPickup
            ? l.requestFromLabel
            : l.requestToLabel,
        leading: place != null && CountryMark.has(place.countryCode)
            ? CountryMark(place.countryCode, width: 30)
            : Icon(
                Icons.place_outlined,
                size: AppIconSize.large,
                color: context.colors.textPrimary,
              ),
        onTap: () => _pickPlace(isPickup: isPickup),
      ),
      if (error != null) _fieldError(error),
      if (quick.isNotEmpty)
        _placeChips(
          places: quick,
          selected: place,
          onPicked: (chosen) => _applyPlace(isPickup: isPickup, chosen: chosen),
        ),
    ];
  }

  List<Widget> _whereAndWhenStep(L l) => [
    AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._placeRow(l, isPickup: true, quick: _pickupQuickPlaces),
          const Divider(),
          ..._readySection(l),
        ],
      ),
    ),
    const SizedBox(height: AppSpace.md),
    AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._placeRow(l, isPickup: false, quick: _deliveryQuickPlaces),
          ..._deadlineSection(l),
        ],
      ),
    ),
    const SizedBox(height: AppSpace.lg),
    HintLine(text: l.requestCityOnlyNote, icon: Icons.lock_outline_rounded),
  ];

  // ---- Step 2: what kind of thing ------------------------------------------

  /// Why there is nothing to choose from yet: no destination, still loading,
  /// failed or empty. Null once the destination's catalogue is here.
  Widget? _catalogueGap(L l, AsyncValue<List<ParcelCategory>>? async) {
    if (async == null) {
      return InfoNotice(
        message: l.parcelCategoryUnavailable,
        tone: StatusTone.bad,
        icon: Icons.error_outline_rounded,
      );
    }
    if (!async.hasValue && async.hasError) {
      final copy = describeFailure(context, async.error);
      return InfoNotice(
        title: copy.title,
        message: copy.body,
        tone: copy.tone,
        icon: copy.icon,
        actionLabel: l.actionRetry,
        onAction: _retryCategories,
      );
    }
    if (!async.hasValue) {
      return Semantics(
        label: l.a11yLoadingContent,
        liveRegion: true,
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
          child: Center(child: CircularProgressIndicator.adaptive()),
        ),
      );
    }
    if (async.requireValue.isEmpty) {
      return AppEmptyState(
        title: l.stateUnexpectedTitle,
        body: l.stateUnexpectedBody,
        icon: Icons.error_outline_rounded,
        actionLabel: l.actionRetry,
        onAction: _retryCategories,
        compact: true,
      );
    }
    return null;
  }

  /// Sets the kind of the first item. A new kind keeps what was typed and
  /// drops the proof, which answered the old one.
  void _chooseKind(ParcelCategory root, [ParcelCategory? child]) {
    final line = _products.first;
    if (line.category == root.key &&
        (child == null || child.key == line.subcategory)) {
      return;
    }
    _onProductsChanged([
      ProductDraft(
        category: root.key,
        subcategory: child?.key,
        description: line.description,
        quantity: line.quantity,
        weight: line.weight,
        value: line.value,
      ),
      ..._products.skip(1),
    ]);
    // A root that only groups others asks for one of them, right below.
    if (child == null && !root.selectable) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final below = _anchors['kind-children']?.currentContext;
        if (!mounted || below == null) return;
        unawaited(
          Scrollable.ensureVisible(
            below,
            duration: AppMotion.respecting(context, AppMotion.normal),
            curve: AppMotion.enter,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ),
        );
      });
    }
  }

  List<Widget> _kindPage(L l, AsyncValue<List<ParcelCategory>>? async) {
    final gap = _catalogueGap(l, async);
    if (gap != null) return [KeyedSubtree(key: _anchor('kind'), child: gap)];
    final categories = async!.requireValue;
    final line = _products.first;
    final locale = Localizations.localeOf(context);
    final root = categories
        .where((category) => category.key == line.category)
        .firstOrNull;
    final children = root == null || root.selectable
        ? const <ParcelCategory>[]
        : [
            for (final child in root.children)
              if (child.selectable) child,
          ];
    // A kept draft can name a kind this destination no longer offers.
    final gone =
        line.category != null &&
        (root == null ||
            line.subcategory != null &&
                catalogueNodeFor(line, categories) == null);
    final error = _errorFor(l, 'kind');
    return [
      if (async.hasError) ...[
        InlineFailure(error: async.error, onRetry: _retryCategories),
        const SizedBox(height: AppSpace.md),
      ],
      PairedRows(
        key: _anchor('kind'),
        fillLast: false,
        roomFor: 190,
        gap: AppSpace.md,
        children: [
          for (final category in categories)
            ParcelKindTile(
              category: category,
              selected: category.key == line.category,
              onTap: !_busy && (category.selectable || category.hasChildren)
                  ? () => _chooseKind(category)
                  : null,
            ),
        ],
      ),
      if (children.isNotEmpty)
        Padding(
          key: _anchor('kind-children'),
          padding: const EdgeInsets.only(top: AppSpace.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _question(l.parcelChooseSubcategory),
              PairedRows(
                fillLast: false,
                children: [
                  for (final child in children)
                    RequestChoice(
                      label: child.localizedLabel(locale),
                      selected: child.key == line.subcategory,
                      onTap: () => _chooseKind(root!, child),
                    ),
                ],
              ),
            ],
          ),
        ),
      if (gone || error != null) ...[
        const SizedBox(height: AppSpace.md),
        InfoNotice(
          message: gone ? l.parcelCategoryUnavailable : error!,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        ),
      ],
      const SizedBox(height: AppSpace.sm),
      AppButton(
        label: l.requestProhibitedItemsLink,
        variant: AppButtonVariant.tertiary,
        onPressed: () => openLegalUrl(context, '/prohibited-items'),
      ),
    ];
  }

  // ---- Step 3: the parcel itself -------------------------------------------
  //
  // The photo, the name and the first item's figures share one card; every
  // other item has its own. A documents-only parcel is named by its category
  // and has no name, figures or size; what was typed stays in the controllers
  // for a switch back.

  List<Widget> _itemPage(L l, AsyncValue<List<ParcelCategory>>? async) {
    final documents = _productsAreEnvelopeOnly;
    final photo = ItemPhoto(
      key: _anchor('item_photo_media_id'),
      help: documents
          ? l.requestItemPhotoHelpDocuments
          : l.requestItemPhotoHelp,
      state: _photoState,
      file: _photoFile,
      progress: _photoProgress,
      // Shown the instant it happens, not held back until the step is
      // revealed. A sender who picks a 12 MB original and sees the sheet
      // close with nothing on screen has been told their phone is broken.
      localError: _photoLocalError,
      errorText: _errorFor(l, 'item_photo_media_id'),
      failureCopy: _photoFailure == null
          ? null
          : _photoFailureCopy(l, _photoFailure!),
      // A restored file with no media id is an upload that never finished;
      // Retry is exactly what it needs.
      canRetry: _photoFailure?.isRetryable ?? _photoFile != null,
      busy: _busy || _picking,
      onGallery: () => _pickPhoto(ImageSource.gallery),
      onCamera: () => _pickPhoto(ImageSource.camera),
      onRetry: _uploadPhoto,
      onReplace: _changePhoto,
    );
    final gap = _catalogueGap(l, async);
    final serverError = _errors['products'];
    final noteError = _errors['handling_notes'];
    return [
      if (gap != null) ...[
        KeyedSubtree(key: _anchor('products'), child: gap),
        const SizedBox(height: AppSpace.md),
        AppCard(child: photo),
      ] else ...[
        if (async!.hasError) ...[
          InlineFailure(error: async.error, onRetry: _retryCategories),
          const SizedBox(height: AppSpace.md),
        ],
        if (_serverProductsStale) ...[
          InfoNotice(
            title: l.staleTitle,
            message: _serverProofRequired
                ? l.parcelProofRequired
                : l.staleTryAgain,
            tone: StatusTone.bad,
            icon: Icons.refresh_rounded,
            actionLabel: l.actionRefresh,
            onAction: _reloadProducts,
          ),
          const SizedBox(height: AppSpace.md),
        ] else if (serverError != null) ...[
          InfoNotice(
            message: serverError,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
          const SizedBox(height: AppSpace.md),
        ],
        ProductEditor(
          key: _anchor('products'),
          lines: _products,
          categories: async.requireValue,
          onChanged: _onProductsChanged,
          showErrors: _revealed.contains(_itemStep),
          enabled: !_busy,
          startOpen:
              !documents &&
              (_title.text.trim().isEmpty || _errorFor(l, 'title') != null),
          head: (context, edit) => [
            photo,
            const SizedBox(height: AppSpace.md),
            if (documents)
              Text(
                _documentsLabel(l),
                style: Theme.of(context).textTheme.titleMedium,
              )
            else if (edit != null)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _title.text.trim(),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  AppIconButton(
                    icon: Icons.edit_outlined,
                    label: l.requestEditItem,
                    tone: context.colors.info,
                    onPressed: _busy ? null : edit,
                  ),
                ],
              )
            else
              AppTextField(
                key: _anchor('title'),
                focusNode: _focus('title'),
                label: l.requestTitle,
                controller: _title,
                hint: l.requestTitleHint,
                isRequired: true,
                maxLength: _maxTitleLength,
                errorText: _errorFor(l, 'title'),
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                onChanged: _onEdit(const ['title']),
              ),
          ],
        ),
      ],
      const SizedBox(height: AppSpace.sm),
      if (_noteOpen || _handlingNotes.text.isNotEmpty || noteError != null) ...[
        const SizedBox(height: AppSpace.sm),
        AppTextField(
          key: _anchor('handling_notes'),
          label: '${l.requestHandlingNotes} · ${l.fieldOptional}',
          controller: _handlingNotes,
          hint: documents
              ? l.requestHandlingNotesHintDocuments
              : l.requestHandlingNotesHint,
          maxLines: 3,
          minLines: 2,
          errorText: noteError,
          textCapitalization: TextCapitalization.sentences,
          onChanged: _onEdit(const ['handling_notes']),
        ),
      ] else
        AppButton(
          label: l.requestAddNote,
          variant: AppButtonVariant.tertiary,
          onPressed: () => setState(() => _noteOpen = true),
        ),
    ];
  }

  bool _noteOpen = false;

  /// The ways to change the photo, and to take it off.
  Future<void> _changePhoto() async {
    final l = L.of(context);
    final change = await showAppSheet<VoidCallback>(
      context,
      builder: (sheet) => AppSheet(
        title: l.requestItemPhoto,
        child: AppRowCard(
          children: [
            for (final (icon, label, act) in <(IconData, String, VoidCallback)>[
              (
                Icons.photo_camera_outlined,
                l.requestItemPhotoTakePhoto,
                () => _pickPhoto(ImageSource.camera),
              ),
              (
                Icons.photo_library_outlined,
                l.requestItemPhotoFromGallery,
                () => _pickPhoto(ImageSource.gallery),
              ),
              (
                Icons.delete_outline_rounded,
                l.requestItemPhotoRemove,
                _removePhoto,
              ),
            ])
              AppRow(
                icon: icon,
                title: label,
                onTap: () => Navigator.of(sheet).pop(act),
              ),
          ],
        ),
      ),
    );
    if (mounted && !_busy) change?.call();
  }

  // ---- Step 4: size --------------------------------------------------------

  List<Widget> _sizePage(L l) {
    final error = _errorFor(l, 'dimensions');
    final options = [
      (
        _SizePreset.small,
        l.requestSizeSmall,
        l.requestSizeSmallHelp,
        const WasslaIcon(WasslaGlyph.parcel),
      ),
      (
        _SizePreset.medium,
        l.requestSizeMedium,
        l.requestSizeMediumHelp,
        const WasslaIcon(WasslaGlyph.parcel, size: 36),
      ),
      (
        _SizePreset.exact,
        l.requestSizeExact,
        l.requestSizeExactHelp,
        Icon(
          Icons.straighten_rounded,
          size: 28,
          color: context.colors.textPrimary,
        ),
      ),
    ];
    return [
      Column(
        key: _anchor('dimensions'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (preset, title, help, icon) in options) ...[
            AppOptionCard(
              title: title,
              subtitle: help,
              leading: icon,
              selected: _sizePreset == preset,
              onTap: () => _selectSize(preset),
            ),
            const SizedBox(height: AppSpace.md),
          ],
          // The group's own refusal, "Choose a size" or the server's
          // dimensions error, sits with the choice it is about.
          if (error != null) _fieldError(error),
        ],
      ),
      if (_sizePreset == _SizePreset.exact)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, (field, label, controller)) in [
              ('length_cm', l.requestLength, _length),
              ('width_cm', l.requestWidth, _width),
              ('height_cm', l.requestHeight, _height),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: AppSpace.md),
              Expanded(
                child: AppTextField(
                  key: _anchor(field),
                  focusNode: _focus(field),
                  label: label,
                  controller: controller,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  textInputAction: TextInputAction.next,
                  onChanged: _onEdit([field, 'dimensions']),
                  unit: l.requestDimensionUnit,
                  errorText: _errorFor(l, field),
                ),
              ),
            ],
          ],
        ),
      const SizedBox(height: AppSpace.xs),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        child: Material(
          type: MaterialType.transparency,
          child: SwitchListTile.adaptive(
            key: _anchor('fragile'),
            contentPadding: EdgeInsets.zero,
            value: _fragile,
            onChanged: (value) => setState(() {
              _fragile = value;
              _errors = _errors.without(const ['fragile']);
            }),
            title: Text(
              l.requestFragile,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            subtitle: Text(
              _errors['fragile'] ?? l.requestFragileHelp,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: _errors['fragile'] == null
                    ? context.colors.textSecondary
                    : context.colors.danger,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: AppSpace.lg),
      HintLine(text: l.requestSizeExplainer),
    ];
  }

  // ---- Step 1, its two moments ---------------------------------------------

  /// True when both pickup fields already hold exactly [window].
  bool _isPickupWindow(PickupWindow window) =>
      _readyStart == window.start && _readyEnd == window.end;

  /// When it can be collected: four one-tap answers, then one line that says
  /// what was chosen.
  List<Widget> _readySection(L l) {
    final locale = Localizations.localeOf(context);
    final zone = _pickup?.timeZone;
    final start = _readyStart;
    final end = _readyEnd;
    final startError = _errorFor(l, 'ready_window_start');
    final endError = _errorFor(l, 'ready_window_end');
    final elsewhere =
        zone != null &&
        PlaceClock.differsFromDevice(zone, start ?? DateTime.now());
    if (start != null &&
        end != null &&
        !_editingReady &&
        startError == null &&
        endError == null) {
      return [
        AppRow(
          key: _anchor('ready_window_start'),
          icon: Icons.schedule_rounded,
          title: _readyTitle(l, locale, zone, start),
          subtitle: [
            PlaceClock.today(zone, start) == PlaceClock.today(zone, end)
                ? l.requestTimeSpan(
                    LocaleFormats.time(locale, start, zone: zone),
                    LocaleFormats.time(locale, end, zone: zone),
                  )
                : l.requestReadyUntilShort(
                    LocaleFormats.dateTime(locale, end, zone: zone),
                  ),
            if (elsewhere) l.journeyLocalTime(placeLabel(_pickup!)),
          ].join('\n'),
          trailing: Icon(
            Icons.edit_outlined,
            size: AppIconSize.medium,
            color: context.colors.info,
          ),
          onTap: () => setState(() => _editingReady = true),
        ),
      ];
    }
    // The chips are read against the app's clock, so a test can pin "now", and
    // on the clock of the city each moment happens in.
    final windows = pickupQuickWindowsIn(zone, ref.read(clockProvider)());
    return [
      Column(
        key: _anchor('ready_window_start'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _question(l.requestReadyQuestion),
          PairedRows(
            children: [
              if (windows.today case final today?)
                RequestChoice(
                  label: l.requestPickupToday,
                  selected: _isPickupWindow(today),
                  onTap: () => _applyPickupWindow(today),
                ),
              RequestChoice(
                label: l.requestPickupTomorrow,
                selected: _isPickupWindow(windows.tomorrow),
                onTap: () => _applyPickupWindow(windows.tomorrow),
              ),
              RequestChoice(
                label: l.requestPickupNext7,
                selected: _isPickupWindow(windows.next7),
                onTap: () => _applyPickupWindow(windows.next7),
              ),
              RequestChoice(
                label: l.requestPickupChooseDates,
                icon: Icons.calendar_month_outlined,
                selected: false,
                onTap: () {
                  setState(() => _editingReady = true);
                  unawaited(_pickReadyStart());
                },
              ),
            ],
          ),
          if (startError != null && !_editingReady) ...[
            const SizedBox(height: AppSpace.sm),
            _fieldError(startError),
          ],
        ],
      ),
      if (_editingReady || start != null || end != null) ...[
        const SizedBox(height: AppSpace.md),
        AppSelectField(
          label: l.requestReadyFrom,
          isRequired: true,
          placeholder: l.actionSelect,
          value: start == null
              ? null
              : LocaleFormats.dateTime(locale, start, zone: zone),
          helper: l.requestReadyWindowHelp,
          errorText: startError,
          icon: Icons.event_available_rounded,
          onTap: _pickReadyStart,
        ),
        AppSelectField(
          key: _anchor('ready_window_end'),
          label: l.requestReadyUntil,
          isRequired: true,
          placeholder: l.actionSelect,
          value: end == null
              ? null
              : LocaleFormats.dateTime(locale, end, zone: zone),
          helper: elsewhere ? l.journeyLocalTime(placeLabel(_pickup!)) : null,
          errorText: endError,
          icon: Icons.event_busy_rounded,
          onTap: _pickReadyEnd,
        ),
      ],
    ];
  }

  String _readyTitle(L l, Locale locale, String? zone, DateTime start) {
    final day = PlaceClock.today(zone, start);
    final today = PlaceClock.today(zone, ref.read(clockProvider)());
    if (day == today) return l.requestReadyToday;
    if (day == DateTime(today.year, today.month, today.day + 1)) {
      return l.requestReadyTomorrow;
    }
    return l.requestReadyOn(LocaleFormats.dayMonth(locale, start, zone: zone));
  }

  /// When it must be there. The day answers count from the end of the pickup
  /// window, so they are offered once there is one.
  List<Widget> _deadlineSection(L l) {
    final locale = Localizations.localeOf(context);
    final zone = _delivery?.timeZone;
    final deadline = _deadline;
    final until = _readyEnd;
    final days = until == null
        ? const <(String, DateTime)>[]
        : <(String, DateTime)>[
            (l.requestDeadlineSameDay, deadlineEndOfDayIn(zone, until, 0)),
            (l.requestDeadlineNextDay, deadlineEndOfDayIn(zone, until, 1)),
            (l.requestDeadlineThreeDays, deadlineEndOfDayIn(zone, until, 3)),
          ];
    final error = _errorFor(l, 'deadline_at');
    return [
      Column(
        key: _anchor('deadline_at'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _question(l.requestMustArrive),
          PairedRows(
            children: [
              for (final (label, value) in days)
                RequestChoice(
                  label: label,
                  selected: deadline == value,
                  onTap: () => _applyDeadline(value),
                ),
              RequestChoice(
                label: l.requestDeadlineChoose,
                icon: Icons.calendar_month_outlined,
                selected:
                    deadline != null && days.every((day) => day.$2 != deadline),
                onTap: _pickDeadline,
              ),
            ],
          ),
          if (deadline != null) ...[
            const SizedBox(height: AppSpace.md),
            HintLine(
              icon: Icons.flag_outlined,
              color: context.colors.textPrimary,
              text: [
                l.requestArriveBy(
                  LocaleFormats.dateTime(locale, deadline, zone: zone),
                ),
                if (zone != null &&
                    PlaceClock.differsFromDevice(zone, deadline))
                  l.journeyLocalTime(placeLabel(_delivery!)),
              ].join('\n'),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: AppSpace.sm),
            _fieldError(error),
          ],
        ],
      ),
    ];
  }

  // ---- Step 5: review ------------------------------------------------------

  /// The catalogue node pair behind one declared line, or null when the
  /// destination catalogue does not offer it.
  ({ParcelCategory root, ParcelCategory? child})? _catalogueEntry(
    List<ParcelCategory>? categories,
    ProductDraft line,
  ) {
    if (categories == null) return null;
    for (final root in categories) {
      if (root.key != line.category) continue;
      ParcelCategory? child;
      for (final candidate in root.children) {
        if (candidate.key == line.subcategory) {
          child = candidate;
          break;
        }
      }
      return (root: root, child: child);
    }
    return null;
  }

  /// The name of a documents-only parcel. One-tap Documents keeps the app's
  /// title; any other envelope takes the catalogue's stored label, including
  /// its optional child.
  String _documentsLabel(L l) {
    final locale = Localizations.localeOf(context);
    final line = _products.first;
    if (line.category == 'documents' && line.subcategory == null) {
      return itemCategoryLabel(l, ItemCategory.documents);
    }
    final entry = _catalogueEntry(_loadedCategories(), line);
    return [
      entry?.root.localizedLabel(locale) ?? line.category ?? '',
      if (line.subcategory != null)
        entry?.child?.localizedLabel(locale) ?? line.subcategory!,
    ].where((part) => part.isNotEmpty).join(' · ');
  }

  /// Every declared line for the review summary. A direct-documents parcel
  /// keeps its single named category row and no count, weight or per-line
  /// detail.
  List<Widget> _reviewProductRows(L l) {
    final locale = Localizations.localeOf(context);
    final categories = _loadedCategories();
    if (_productsAreEnvelopeOnly) {
      return [
        DetailRow(label: l.requestCategory, value: Text(_documentsLabel(l))),
      ];
    }
    final parsed = _parsedProducts();
    final rows = <Widget>[];
    for (var i = 0; i < _products.length; i++) {
      final line = _products[i];
      final entry = _catalogueEntry(categories, line);
      final node = categories == null
          ? null
          : catalogueNodeFor(line, categories);
      final envelope = node?.isEnvelope == true;
      final envelopeWeight = node?.defaultWeightKg;
      final rootLabel = entry?.root.localizedLabel(locale) ?? line.category;
      final childLabel =
          entry?.child?.localizedLabel(locale) ?? line.subcategory;
      final product = parsed != null && parsed.length == _products.length
          ? parsed[i]
          : null;
      final quantity = product?.quantity.toString() ?? line.quantity.trim();
      final weight = product?.totalWeightKg ?? parseDecimalInput(line.weight);
      final valueCents = product?.totalValueEurCents;
      rows.add(
        DetailRow(
          label: envelope
              ? l.requestCategory
              : rootLabel == null || rootLabel.isEmpty
              ? l.parcelCategoryUnavailable
              : rootLabel,
          value: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: envelope
                ? [
                    if (rootLabel != null && rootLabel.isNotEmpty)
                      Text(rootLabel, textAlign: TextAlign.end),
                    if (childLabel != null && childLabel.isNotEmpty)
                      Text(childLabel, textAlign: TextAlign.end),
                    // Only a weight the catalogue configures, never invented.
                    if (envelopeWeight != null)
                      Text(
                        l.parcelEnvelopeWeight(
                          formatWeight(context, envelopeWeight),
                        ),
                        textAlign: TextAlign.end,
                      ),
                  ]
                : [
                    if (childLabel != null && childLabel.isNotEmpty)
                      Text(childLabel),
                    if (line.description.trim().isNotEmpty)
                      Text(
                        line.description.trim(),
                        textAlign: TextAlign.end,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (quantity.isNotEmpty)
                      Text(
                        '${l.parcelQuantity} $quantity',
                        textAlign: TextAlign.end,
                      ),
                    if (weight != null)
                      Text(
                        '${l.parcelLineWeight} ${formatWeight(context, weight)}',
                        textAlign: TextAlign.end,
                      ),
                    if (valueCents != null)
                      Text(
                        '${l.parcelLineValue} '
                        '${Money.eurCents(valueCents).format(locale)}',
                        textAlign: TextAlign.end,
                      ),
                  ],
          ),
        ),
      );
    }
    return rows;
  }

  List<Widget> _reviewStep(L l) {
    final locale = Localizations.localeOf(context);
    final pickup = _pickup;
    final delivery = _delivery;
    final documents = _productsAreEnvelopeOnly;
    final length = parseDecimalInput(_length.text);
    final width = parseDecimalInput(_width.text);
    final height = parseDecimalInput(_height.text);
    final dimensionsReady =
        !documents &&
        !_dimensionsEmpty &&
        !_dimensionsPartial &&
        length != null &&
        width != null &&
        height != null;

    final quote = _pricingQuote;
    final photo = _photoFile;
    return [
      _ReviewCard(
        photo: photo,
        title: documents ? _documentsLabel(l) : _title.text.trim(),
        route: pickup == null || delivery == null
            ? null
            : RouteSummary(
                from: placeLabel(pickup),
                to: placeLabel(delivery),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
        dates: _readyStart == null || _deadline == null
            ? null
            : l.requestDateSpan(
                LocaleFormats.dayMonth(
                  locale,
                  _readyStart!,
                  zone: pickup?.timeZone,
                ),
                LocaleFormats.dayMonth(
                  locale,
                  _deadline!,
                  zone: delivery?.timeZone,
                ),
              ),
        price: quote?.senderTotal,
        priceIsCurrent: _quoteIsCurrent,
        loading: _pricingLoading,
      ),
      if (_pricingError != null) ...[
        const SizedBox(height: AppSpace.md),
        InfoNotice(
          message: _pricingError!,
          tone: StatusTone.bad,
          icon: _serverProductsStale
              ? Icons.refresh_rounded
              : Icons.error_outline_rounded,
          actionLabel: _serverProductsStale ? l.actionRefresh : l.actionRetry,
          onAction: _serverProductsStale ? _reloadProducts : _fetchPricingQuote,
        ),
      ],
      if (quote != null && _quoteIsCurrent && quote.requiresApproval) ...[
        const SizedBox(height: AppSpace.md),
        InfoNotice(
          message: l.parcelApprovalNotice,
          tone: StatusTone.progress,
          icon: Icons.fact_check_outlined,
        ),
      ],
      if (quote != null && quote.isPricedBySize) ...[
        const SizedBox(height: AppSpace.md),
        SizePricingNote(
          chargeableKg: quote.chargeableWeightKg,
          actualKg: quote.actualWeightKg,
        ),
      ],
      const SizedBox(height: AppSpace.sm),

      _question(l.requestAcknowledgementsTitle),
      // Five separate statements, not one blanket agreement: each is a
      // distinct claim about a physical object crossing a border, and a
      // dispute can turn on exactly one of them.
      AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.xs,
          vertical: AppSpace.sm,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            children: [
              for (final (field, title, value, set) in [
                (
                  'description_is_accurate',
                  l.requestAckDescriptionAccurate,
                  _ackDescription,
                  (bool v) => _ackDescription = v,
                ),
                (
                  'item_is_legal',
                  l.requestAckItemLegal,
                  _ackLegal,
                  (bool v) => _ackLegal = v,
                ),
                (
                  'no_prohibited_goods',
                  l.requestAckNoProhibited,
                  _ackProhibited,
                  (bool v) => _ackProhibited = v,
                ),
                (
                  'declared_value_is_accurate',
                  l.requestAckValueAccurate,
                  _ackValue,
                  (bool v) => _ackValue = v,
                ),
                (
                  'customs_responsibilities_understood',
                  l.requestAckCustoms,
                  _ackCustoms,
                  (bool v) => _ackCustoms = v,
                ),
              ])
                AppCheckTile(
                  key: _anchor(field),
                  value: value,
                  onChanged: (v) => setState(() {
                    set(v);
                    _errors = _errors.without([field]);
                  }),
                  title: title,
                  errorText: _errors[field],
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpace.md),
      AppRowCard(
        children: [
          AppRow(
            title: l.requestDetails,
            icon: Icons.receipt_long_outlined,
            trailing: Icon(
              _detailsOpen
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              color: context.colors.textTertiary,
            ),
            onTap: () => setState(() => _detailsOpen = !_detailsOpen),
          ),
          if (_detailsOpen)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._reviewProductRows(l),
                // Direct documents have no dimensions to review; the category
                // row above already says what they are.
                if (dimensionsReady)
                  DetailRow(
                    label: l.requestDimensions,
                    value: Text(
                      formatDimensions(context, length, width, height),
                    ),
                  ),
                if (_fragile && !documents)
                  DetailRow(
                    label: l.requestFragile,
                    value: const Icon(
                      Icons.check_rounded,
                      size: AppIconSize.medium,
                    ),
                  ),
                if (_handlingNotes.text.trim().isNotEmpty)
                  DetailRow(
                    label: l.requestNoteLabel,
                    value: Text(_handlingNotes.text.trim()),
                  ),
                if (_readyStart != null && _readyEnd != null)
                  DetailRow(
                    label: l.requestReadyWindow,
                    value: Text(
                      LocaleFormats.range(
                        locale,
                        _readyStart!,
                        _readyEnd!,
                        zone: pickup?.timeZone,
                      ),
                    ),
                  ),
                if (_deadline != null)
                  DetailRow(
                    label: l.requestDeadline,
                    value: Text(
                      LocaleFormats.dateTime(
                        locale,
                        _deadline!,
                        zone: delivery?.timeZone,
                      ),
                    ),
                  ),
                if (quote != null) ...[
                  const SizedBox(height: AppSpace.sm),
                  _PricingTotalsCard(quote: quote, isCurrent: _quoteIsCurrent),
                  const SizedBox(height: AppSpace.sm),
                ],
              ],
            ),
        ],
      ),
    ];
  }

  bool _detailsOpen = false;
}

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

/// The parcel in one card, with its price.
class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.photo,
    required this.title,
    required this.route,
    required this.dates,
    required this.price,
    required this.priceIsCurrent,
    required this.loading,
  });

  final XFile? photo;
  final String title;
  final Widget? route;
  final String? dates;
  final Money? price;

  /// False while the shown price was worked out for earlier answers.
  final bool priceIsCurrent;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final quiet = text.bodyMedium?.copyWith(color: c.textSecondary);
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.titleMedium),
        ?route,
        if (dates != null) Text(dates!, style: quiet),
      ],
    );
    final figure = price == null
        ? (loading
              ? const SizedBox.square(
                  dimension: AppIconSize.large,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : null)
        : Semantics(
            liveRegion: !priceIsCurrent,
            label: priceIsCurrent ? null : l.pricingUpdating,
            excludeSemantics: !priceIsCurrent,
            child: Opacity(
              opacity: priceIsCurrent ? 1 : 0.4,
              child: MoneyText(
                price!,
                size: AppTypography.page,
                weight: 700,
                semanticPrefix: l.moneyYouPay,
              ),
            ),
          );
    return AppCard(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The price goes under when the words would have to break for it.
          final large =
              constraints.maxWidth <
              280 * MediaQuery.textScalerOf(context).scale(1);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (photo != null) ...[
                    ClipRRect(
                      borderRadius: AppRadius.rMd,
                      child: Image.file(
                        File(photo!.path),
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                        cacheWidth: decodeWidthFor(context, 72),
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                    const SizedBox(width: AppSpace.md),
                  ],
                  Expanded(child: words),
                  if (!large && figure != null) ...[
                    const SizedBox(width: AppSpace.sm),
                    figure,
                  ],
                ],
              ),
              if (large && figure != null) ...[
                const SizedBox(height: AppSpace.sm),
                figure,
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The fixed price the sender pays, as the server states it.
///
/// Every figure is the server's: the traveler's reward, Wassla's fee and the
/// total (`economics`). Nothing here adds anything to anything.
class _PricingTotalsCard extends StatelessWidget {
  const _PricingTotalsCard({required this.quote, required this.isCurrent});

  final PostingPrice quote;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final lines = <MoneyLine>[
      MoneyLine(label: l.moneyTravelerReceives, amount: quote.travelerReward),
      MoneyLine(label: l.moneyPlatformFee, amount: quote.platformFee),
      MoneyLine.total(label: l.moneyYouPay, amount: quote.senderTotal),
    ];

    final figures = Column(
      key: const ValueKey('request-pricing-totals'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoneyBreakdown(title: l.moneyBreakdownTitle, lines: lines),
        const SizedBox(height: AppSpace.md),
        InfoNotice(
          message: l.postingPaymentFullPriceNote,
          tone: StatusTone.neutral,
          icon: Icons.info_outline_rounded,
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 2,
          child: isCurrent
              ? null
              : Semantics(
                  liveRegion: true,
                  label: l.pricingUpdating,
                  child: const LinearProgressIndicator(minHeight: 2),
                ),
        ),
        const SizedBox(height: AppSpace.xs),
        ExcludeSemantics(
          excluding: !isCurrent,
          child: Opacity(opacity: isCurrent ? 1 : 0.4, child: figures),
        ),
      ],
    );
  }
}
