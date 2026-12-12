/// Posting a delivery request.
///
/// Four steps, in the order a sender actually thinks: where it goes, what it
/// is, when it has to happen, and only then what they are willing to pay. Put
/// the money first and every other answer gets bent to fit it.
///
/// **There is no price on this screen and there cannot be one.** Pricing needs
/// a journey to price against, and none exists yet — the pre-creation quote
/// endpoint was retired and now answers 410. So the last field is a *proposal*,
/// labelled as a starting point, and the real numbers appear in discovery
/// where a candidate traveller gives them meaning.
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
/// ## There is no Boost on this screen (Phase J7A)
///
/// Boost used to sit on the last step, as three chips under the offer. It was
/// the wrong question at the wrong moment, and the reason is not cosmetic:
/// before the request exists there is nothing to make more attractive, and a
/// sender who wants a traveller to look harder can simply offer more. Two
/// controls for "pay the traveller more", one of which also charges a separate
/// fee, is a decision nobody should be asked to make about a parcel they have
/// not posted yet.
///
/// So the offer step asks one question — how much are you offering — against
/// the server's minimum and recommendation. A Boost is what a *published*
/// request can be given later, when the sender has watched it sit unmatched;
/// it lives on the request detail screen and on [BoostScreen].
///
/// The economics are untouched. J2's Boost is still extra reward the traveller
/// receives in full with its own fee on top, and J6.1–J6.3's authoritative
/// totals still come from the server. This phase changed *when* the question
/// is asked, not what the answer costs. Creation simply omits `boost_eur_cents`
/// from the body; the server's contract defaults it to zero.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart' show CancelToken;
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
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/delivery_request.dart';
import '../../domain/canonical_place.dart';
import '../../domain/pricing.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';
import '../common/size_pricing_note.dart';
import '../auth/email_gate.dart';
import 'request_draft_store.dart';
import 'request_labels.dart';
import 'request_quick_times.dart';

/// User-facing pricing failures are selected from structured API metadata.
/// Server prose is intentionally excluded because it is unlocalized and may
/// contain implementation details.
String requestPricingFailureMessage(BuildContext context, ApiException error) {
  if (error.kind == ApiFailureKind.validation ||
      error.kind == ApiFailureKind.conflict) {
    if (error.code != ApiErrorCode.rewardBelowMinimum &&
        error.code != ApiErrorCode.routeInputsChanged &&
        error.code != ApiErrorCode.routePreflightMissing) {
      return L.of(context).stateUnexpectedBody;
    }
  }
  return describeFailure(context, error).body;
}

/// The smallest and largest parcel the V1 contract accepts, in kilograms.
/// Enforced here only so an obvious typo never becomes a round trip; the
/// server remains the authority.
const _minWeightKg = 0.01;
const _maxWeightKg = 100.0;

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

/// One press of `−` or `+` on the offer, in cents.
///
/// One euro, as `pricingIncrementStep` says out loud in all three languages.
/// J7A moved where the control sits and how it is drawn; O2 made a press worth
/// whole euros and a held press repeat it.
const _rewardStepCents = 100;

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
    required this.weightKg,
    required this.readyStart,
    required this.readyEnd,
    required this.deadline,
    this.title,
    this.category,
    this.declaredValue,
    this.itemPhotoMediaId,
    this.lengthCm,
    this.widthCm,
    this.heightCm,
  });

  final CanonicalPlace pickup;
  final CanonicalPlace delivery;
  final String weightKg;
  final DateTime readyStart;
  final DateTime readyEnd;
  final DateTime deadline;

  /// The parcel step's answers. Optional, and unset by default: a test that
  /// only cares about the price leaves them out. Filling them in makes the
  /// form *postable* — every earlier step complete — which is the only way to
  /// see what the body of a real create call would carry (J7A).
  final String? title;
  final ItemCategory? category;
  final String? declaredValue;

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
      _RequestCreateScreenState();
}

/// The complete set sent to the draft pricing endpoint. Record equality keeps
/// the displayed quote tied to the values used for that particular request.
typedef RequestQuoteInputs = ({
  int pickupPlaceId,
  int deliveryPlaceId,
  String? category,
  double? weightKg,
  double? lengthCm,
  double? widthCm,
  double? heightCm,
  DateTime readyWindowEnd,
  DateTime deadlineAt,
  int? rewardCents,
});

bool requestQuoteIsCurrent(
  RequestQuoteInputs? quoted,
  RequestQuoteInputs? current,
) => quoted != null && quoted == current;

/// Like [requestQuoteIsCurrent], but ignores the chosen reward.
///
/// Only the totals depend on the reward: the server's minimum, recommendation
/// and deposit are priced from the route, the parcel and the timing (see
/// `quote_posting_price`). So the band, the floor and the minimum check stay
/// usable while a reward change is still being priced, instead of vanishing
/// and pulling the screen up on every tap.
bool requestQuoteBandIsCurrent(
  RequestQuoteInputs? quoted,
  RequestQuoteInputs? current,
) =>
    quoted != null &&
    current != null &&
    quoted.pickupPlaceId == current.pickupPlaceId &&
    quoted.deliveryPlaceId == current.deliveryPlaceId &&
    quoted.category == current.category &&
    quoted.weightKg == current.weightKg &&
    quoted.lengthCm == current.lengthCm &&
    quoted.widthCm == current.widthCm &&
    quoted.heightCm == current.heightCm &&
    quoted.readyWindowEnd == current.readyWindowEnd &&
    quoted.deadlineAt == current.deadlineAt;

bool requestQuoteResponseMayApply({
  required int responseSequence,
  required int latestSequence,
  required RequestQuoteInputs requested,
  required RequestQuoteInputs? current,
}) =>
    responseSequence == latestSequence &&
    requestQuoteIsCurrent(requested, current);

/// What has happened to the required item photo so far.
enum _PhotoState { empty, uploading, ready, failed }

class _RequestCreateScreenState extends ConsumerState<RequestCreateScreen> {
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
    'actual_weight_kg',
    'dimensions',
    'length_cm',
    'width_cm',
    'height_cm',
    'declared_value_eur_cents',
    'sender_proposed_reward_eur_cents',
    'title',
    'category',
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
    0: ['pickup_place_id', 'delivery_place_id', 'target_traveler_id'],
    1: [
      'category',
      'item_photo_media_id',
      'title',
      'actual_weight_kg',
      'dimensions',
      'length_cm',
      'width_cm',
      'height_cm',
      'declared_value_eur_cents',
      'fragile',
      'handling_notes',
    ],
    2: ['ready_window_start', 'ready_window_end', 'deadline_at'],
    3: [
      'description_is_accurate',
      'item_is_legal',
      'no_prohibited_goods',
      'declared_value_is_accurate',
      'customs_responsibilities_understood',
      'sender_proposed_reward_eur_cents',
    ],
  };

  static const _lastStep = 3;

  final _title = TextEditingController();
  final _weight = TextEditingController();
  final _length = TextEditingController();
  final _width = TextEditingController();
  final _height = TextEditingController();
  final _declaredValue = TextEditingController();
  final _handlingNotes = TextEditingController();
  final _reward = TextEditingController();

  /// One anchor per field that can carry an error, so an invalid field can be
  /// scrolled into view rather than merely coloured red somewhere off-screen.
  final _anchors = <String, GlobalKey>{};
  final _focusNodes = <String, FocusNode>{};

  /// The page's one scroll view. Owned here so a step change can put the new
  /// step back at its top, where its first question is.
  final _scroll = ScrollController();

  CanonicalPlace? _pickup;
  CanonicalPlace? _delivery;
  ItemCategory? _category;
  bool _fragile = false;

  /// Which size the sender chose, if any. Presets keep their numbers in the
  /// ordinary dimension controllers; [exact] is the three fields.
  _SizePreset? _sizePreset;

  /// Clothing and "something else" may or may not be in a box; the tick is
  /// what asks for a size at all. Not a draft field: a kept draft restores it
  /// from the presence of a size, which is the same fact.
  bool _packedInBox = false;

  DateTime? _readyStart;
  DateTime? _readyEnd;
  DateTime? _deadline;

  bool _ackDescription = false;
  bool _ackLegal = false;
  bool _ackProhibited = false;
  bool _ackValue = false;
  bool _ackCustoms = false;
  String? _acceptedRoute;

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

  _PhotoState _photoState = _PhotoState.empty;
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

  /// Read once in [initState] and written in [dispose], where `ref` is gone.
  late final RequestDraftStore _draftStore;
  late final int? _accountId;
  late String _generation;
  bool _loadingDraft = false;
  Object? _loadError;
  bool _picking = false;

  /// True while the restored draft is the one on screen.
  bool _restoredDraft = false;

  /// Set once the server has created the request, so its draft is not kept.
  bool _posted = false;

  PostingPricingQuote? _pricingQuote;
  bool _pricingLoading = false;
  String? _pricingError;
  Timer? _rewardDebounceTimer;

  /// Which request is the latest. A response from any earlier one is dropped,
  /// so a slow quote for €40.00 can never land after a quick one for €30.00 and
  /// put the wrong total on screen (J6.3).
  int _quoteSeq = 0;
  CancelToken? _quoteCancel;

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
      _weight.text = seed.weightKg;
      _readyStart = seed.readyStart;
      _readyEnd = seed.readyEnd;
      _deadline = seed.deadline;
      if (seed.title != null) _title.text = seed.title!;
      if (seed.declaredValue != null) _declaredValue.text = seed.declaredValue!;
      _category = seed.category;
      if (seed.lengthCm != null) _length.text = seed.lengthCm!;
      if (seed.widthCm != null) _width.text = seed.widthCm!;
      if (seed.heightCm != null) _height.text = seed.heightCm!;
      _restoreSizeChoice();
      if (seed.itemPhotoMediaId != null) {
        _photoMediaId = seed.itemPhotoMediaId;
        _photoState = _PhotoState.ready;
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
        unawaited(_loadDraft());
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
    _rewardDebounceTimer?.cancel();
    _quoteCancel?.cancel();
    _title.dispose();
    _weight.dispose();
    _length.dispose();
    _width.dispose();
    _height.dispose();
    _declaredValue.dispose();
    _handlingNotes.dispose();
    _reward.dispose();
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
    _category = draft.category;
    _title.text = draft.title;
    _weight.text = draft.weight;
    _length.text = draft.length;
    _width.text = draft.width;
    _height.text = draft.height;
    _declaredValue.text = draft.declaredValue;
    _handlingNotes.text = draft.handlingNotes;
    _reward.text = draft.reward;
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
      _step = 1;
      _revealed.add(_step);
    } else if (path != null || draft.photoMediaId != null) {
      if (path != null) _photoFile = XFile(path, mimeType: draft.photoMime);
      _photoMime = draft.photoMime;
      _photoIdempotencyKey = draft.photoIdempotencyKey;
      _photoMediaId = draft.photoMediaId;
      // A file with no media id is an upload that never finished. It is kept
      // as a failed state so Retry sends it again under the same key.
      _photoState = draft.photoMediaId == null
          ? _PhotoState.failed
          : _PhotoState.ready;
    }
    _restoredDraft = true;
    if (_step == _lastStep) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetchPricingQuote();
      });
    }
  }

  RequestFormDraft _snapshotDraft() => RequestFormDraft(
    generation: _generation,
    pickup: _pickup,
    delivery: _delivery,
    category: _category,
    title: _title.text,
    weight: _weight.text,
    length: _length.text,
    width: _width.text,
    height: _height.text,
    declaredValue: _declaredValue.text,
    handlingNotes: _handlingNotes.text,
    reward: _reward.text,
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
    if (_busy || _picking || _photoState == _PhotoState.uploading) return;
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
    _rewardDebounceTimer?.cancel();
    _quoteCancel?.cancel();
    setState(() {
      _restoredDraft = false;
      _pickup = null;
      _delivery = null;
      _category = null;
      _title.clear();
      _weight.clear();
      _length.clear();
      _width.clear();
      _height.clear();
      _declaredValue.clear();
      _handlingNotes.clear();
      _reward.clear();
      _fragile = false;
      _sizePreset = null;
      _packedInBox = false;
      _readyStart = null;
      _readyEnd = null;
      _deadline = null;
      _ackDescription = false;
      _ackLegal = false;
      _ackProhibited = false;
      _ackValue = false;
      _ackCustoms = false;
      _acceptedRoute = null;
      _step = 0;
      _photoFile = null;
      _photoMime = null;
      _photoIdempotencyKey = null;
      _photoMediaId = null;
      _photoState = _PhotoState.empty;
      _photoProgress = 0;
      _photoLocalError = null;
      _photoFailure = null;
      _errors = const FieldErrorMap.empty();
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

  /// Clothing and "something else" are only in a box when the sender says so.
  bool get _categoryCarriesBoxSize =>
      _category == ItemCategory.clothing || _category == ItemCategory.other;

  /// The parcels whose size the server asks for: a box or electronics always,
  /// clothing and "something else" only once the box tick says they have one.
  bool get _sizeIsAsked =>
      _category == ItemCategory.smallBox ||
      _category == ItemCategory.electronics ||
      (_categoryCarriesBoxSize && _packedInBox);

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

  /// A kept draft carries numbers, not a choice; this is where they become
  /// one. A clothing parcel holding a size was therefore boxed when it was
  /// left, which is what the tick means.
  void _restoreSizeChoice() {
    _sizePreset = _presetOfSize();
    _packedInBox = _categoryCarriesBoxSize && _sizePreset != null;
  }

  bool get _allAcknowledged =>
      _ackDescription &&
      _ackLegal &&
      _ackProhibited &&
      _ackValue &&
      _ackCustoms &&
      _routeAccepted;

  bool get _routeAccepted {
    final route = _pricingQuote?.commercialRoute;
    return route == null ||
        (_bandIsCurrent &&
            route.available(Localizations.localeOf(context).languageCode) &&
            _acceptedRoute == route.token &&
            _fitsRoute(route));
  }

  bool _fitsRoute(CommercialRoute route) =>
      _category != null &&
      route.permits(
        itemCategoryWire(_category!),
        _pricingQuote?.actualWeightKg ?? parseDecimalInput(_weight.text) ?? 0,
        AppAmountField.centsOf(_declaredValue) ?? 0,
      );

  String? _requiredText(L l, TextEditingController controller, int maxLength) {
    final value = controller.text.trim();
    if (value.isEmpty) return l.validationRequired;
    if (value.characters.length > maxLength) {
      return l.validationTooLong(maxLength);
    }
    return null;
  }

  String? _weightProblem(L l) {
    final raw = _weight.text.trim();
    if (raw.isEmpty) return l.validationRequired;
    final kg = parseDecimalInput(raw);
    if (kg == null) return l.validationNumberInvalid;
    if (kg <= 0) return l.validationMustBePositive;
    if (kg < _minWeightKg || kg > _maxWeightKg) {
      return l.validationWeightRange(
        _minWeightKg.toStringAsFixed(2),
        _maxWeightKg.toStringAsFixed(0),
      );
    }
    return null;
  }

  /// A single dimension's *shape*. Emptiness is fine — the group rule below
  /// decides whether an empty box is a problem.
  String? _dimensionShape(L l, TextEditingController controller) {
    final raw = controller.text.trim();
    if (raw.isEmpty) return null;
    final value = parseDecimalInput(raw);
    if (value == null) return l.validationNumberInvalid;
    return value > 0 ? null : l.validationMustBePositive;
  }

  String? _amountProblem(L l, TextEditingController controller) {
    if (controller.text.trim().isEmpty) return l.validationRequired;
    final cents = AppAmountField.centsOf(controller);
    if (cents == null) {
      return AppAmountField.hasExcessPrecision(controller)
          ? l.validationMoneyPrecision
          : l.validationNumberInvalid;
    }
    return cents <= 0 ? l.validationMustBePositive : null;
  }

  /// Declared value. Documents may be declared at zero — an empty field is
  /// read as zero — because the server accepts that for them; every other
  /// category still has to state a positive amount.
  String? _declaredValueProblem(L l) {
    if (_category != ItemCategory.documents) {
      return _amountProblem(l, _declaredValue);
    }
    if (_declaredValue.text.trim().isEmpty) return null;
    final cents = AppAmountField.centsOf(_declaredValue);
    if (cents == null) {
      return AppAmountField.hasExcessPrecision(_declaredValue)
          ? l.validationMoneyPrecision
          : l.validationNumberInvalid;
    }
    return cents < 0 ? l.validationMustBePositive : null;
  }

  /// True when the form holds nothing worth coming back to.
  bool get _formIsUntouched =>
      _step == 0 &&
      _pickup == null &&
      _delivery == null &&
      _category == null &&
      _photoFile == null &&
      _photoMediaId == null &&
      _readyStart == null &&
      _readyEnd == null &&
      _deadline == null &&
      !_fragile &&
      _sizePreset == null &&
      !_packedInBox &&
      !_ackDescription &&
      !_ackLegal &&
      !_ackProhibited &&
      !_ackValue &&
      !_ackCustoms &&
      [
        _title,
        _weight,
        _length,
        _width,
        _height,
        _declaredValue,
        _handlingNotes,
        _reward,
      ].every((controller) => controller.text.isEmpty);

  /// Everything wrong with [step] right now, keyed by server field name.
  ///
  /// Pure: it reads controllers and state and nothing else. That is what
  /// makes "the button works the instant the field is fixed" true rather than
  /// hopeful — there is no cached verdict anywhere to go stale.
  Map<String, String> _localProblems(L l, int step) {
    final problems = <String, String>{};
    switch (step) {
      case 0:
        if (_pickup == null) problems['pickup_place_id'] = l.validationRequired;
        if (_delivery == null) {
          problems['delivery_place_id'] = l.validationRequired;
        } else if (_pickup != null && _pickup!.id == _delivery!.id) {
          problems['delivery_place_id'] = l.validationSelectOne;
        }
      case 1:
        if (_photoMediaId == null) {
          problems['item_photo_media_id'] = switch (_photoState) {
            _PhotoState.uploading => l.requestItemPhotoUploading,
            _PhotoState.failed => l.requestItemPhotoUploadFailed,
            _ => _photoLocalError ?? l.requestItemPhotoRequired,
          };
        }
        if (_category == null) problems['category'] = l.validationSelectOne;
        // Documents carry no "what's inside", weight, size or fragility: the
        // category says what they are and the server prices them by it, and
        // whatever the sender typed earlier stays in the controllers for a
        // switch back.
        if (_category != ItemCategory.documents) {
          final title = _requiredText(l, _title, _maxTitleLength);
          if (title != null) problems['title'] = title;
          final weight = _weightProblem(l);
          if (weight != null) problems['actual_weight_kg'] = weight;

          // A size the server requires has to be chosen, and a half-typed
          // exact set says which way out to take. Where no size is asked for,
          // leftover numbers are not a problem at all.
          if (_sizeIsAsked) {
            for (final (field, controller) in <(String, TextEditingController)>[
              ('length_cm', _length),
              ('width_cm', _width),
              ('height_cm', _height),
            ]) {
              final shape = _dimensionShape(l, controller);
              if (shape != null) problems[field] = shape;
            }
            if (_dimensionsEmpty) {
              problems['dimensions'] = l.requestSizeRequired;
            } else if (_dimensionsPartial) {
              problems['dimensions'] = l.requestDimensionsPartialFix;
            }
          }
        }
        final declared = _declaredValueProblem(l);
        if (declared != null) problems['declared_value_eur_cents'] = declared;
      case 2:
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
        if (!_ackCustoms || !_routeAccepted) {
          problems['customs_responsibilities_understood'] =
              l.validationRequired;
        }
        final reward = _amountProblem(l, _reward);
        if (reward != null) {
          problems['sender_proposed_reward_eur_cents'] = reward;
        } else if (_bandIsCurrent) {
          final rewardCents = AppAmountField.centsOf(_reward) ?? 0;
          final minCents = _pricingQuote!.minimumReward.minorUnits;
          if (rewardCents < minCents) {
            problems['sender_proposed_reward_eur_cents'] = l
                .pricingBelowMinimumError(
                  _pricingQuote!.minimumReward.format(
                    Localizations.localeOf(context),
                  ),
                );
          }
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
    for (var i = 0; i < step; i++)
      if (!_stepIsValid(l, i)) i,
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
    setState(() {
      if (isPickup) {
        _pickup = chosen;
        _errors = _errors.without(const ['pickup_place_id']);
      } else {
        _delivery = chosen;
        _errors = _errors.without(const ['delivery_place_id']);
      }
    });
  }

  /// Picks the parcel category from the chips.
  ///
  /// Documents need no "what's inside", weight, size or fragility, and a
  /// clothing parcel not in a box is asked for none either — choosing such a category drops any
  /// refusal those hidden fields were carrying, because a verdict on a field
  /// that is no longer asked speaks about nothing. The entered text stays in
  /// the controllers for a switch back.
  void _selectCategory(ItemCategory category) {
    setState(() {
      _category = category;
      if (category == ItemCategory.documents) {
        _errors = _errors.without(const [
          'category',
          'title',
          'actual_weight_kg',
          'dimensions',
          'length_cm',
          'width_cm',
          'height_cm',
          'fragile',
        ]);
      } else {
        _errors = _errors.without(const ['category']);
        if (!_sizeIsAsked) {
          _errors = _errors.without(const [
            'dimensions',
            'length_cm',
            'width_cm',
            'height_cm',
          ]);
        }
      }
    });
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

  void _togglePackedInBox(bool value) {
    setState(() {
      _packedInBox = value;
      // Unticking hides the size section and stops sending it, so a refusal on
      // it is about a question that is no longer being asked.
      if (!value) {
        _errors = _errors.without(const [
          'dimensions',
          'length_cm',
          'width_cm',
          'height_cm',
        ]);
      }
    });
  }

  /// Picks a moment on the clock of [zone], and returns the instant that wall
  /// time means there. Without a zone the phone's own clock stands in.
  Future<void> _pickMoment({
    required DateTime? current,
    required DateTime? notBefore,
    required String? zone,
    required ValueChanged<DateTime> onPicked,
  }) async {
    final now = DateTime.now();
    final floor = notBefore != null && notBefore.isAfter(now) ? notBefore : now;
    final seed = current != null && current.isAfter(now) ? current : floor;
    final initial = PlaceClock.wall(zone, seed.isBefore(floor) ? floor : seed);

    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: PlaceClock.today(zone, floor),
      lastDate: PlaceClock.today(zone, now.add(const Duration(days: 365))),
    );
    if (!mounted || date == null) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || time == null) return;

    onPicked(
      PlaceClock.instant(
        zone,
        DateTime(date.year, date.month, date.day, time.hour, time.minute),
      ),
    );
  }

  Future<void> _pickReadyStart() => _pickMoment(
    current: _readyStart,
    notBefore: null,
    zone: _pickup?.timeZone,
    onPicked: (value) => setState(() {
      _readyStart = value;
      if (_readyEnd != null && !_readyEnd!.isAfter(value)) {
        _readyEnd = null;
      }
      _errors = _errors.without(const [
        'ready_window_start',
        'ready_window_end',
      ]);
    }),
  );

  Future<void> _pickReadyEnd() => _pickMoment(
    current: _readyEnd,
    notBefore: _readyStart,
    zone: _pickup?.timeZone,
    onPicked: (value) => setState(() {
      _readyEnd = value;
      if (_deadline != null && _deadline!.isBefore(value)) {
        _deadline = null;
      }
      _errors = _errors.without(const ['ready_window_end', 'deadline_at']);
    }),
  );

  Future<void> _pickDeadline() => _pickMoment(
    current: _deadline,
    notBefore: _readyEnd,
    zone: _delivery?.timeZone,
    onPicked: _applyDeadline,
  );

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
        _photoState = _PhotoState.empty;
      });
      return;
    }
    final mime = picked.mimeType ?? _mimeFromPath(picked.path);
    if (!_allowedPhotoTypes.contains(mime)) {
      setState(() {
        _photoLocalError = l.requestItemPhotoTypeNotAllowed;
        _photoState = _PhotoState.empty;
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
    if (file == null || _photoState == _PhotoState.uploading) return;
    final generation = _generation;

    setState(() {
      _photoState = _PhotoState.uploading;
      _photoProgress = 0;
      _photoFailure = null;
    });

    try {
      if (!await _checkpoint(
        L.of(context).requestItemPhotoStorageUnavailable,
      )) {
        if (mounted && _draftStore.owns(generation)) {
          setState(() => _photoState = _PhotoState.failed);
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
        _photoState = _PhotoState.ready;
        _errors = _errors.without(const ['item_photo_media_id']);
      });
      _draftStore.save(_snapshotDraft()).ignore();
    } on FileSystemException {
      if (!mounted || !_draftStore.owns(generation)) return;
      _removePhoto();
      setState(() => _revealed.add(1));
    } on ApiException catch (error) {
      if (!mounted || !_draftStore.owns(generation)) return;
      // The file stays selected. A dropped connection is not a reason to make
      // someone photograph their parcel again.
      setState(() {
        _photoFailure = error;
        _photoState = _PhotoState.failed;
      });
    }
  }

  void _removePhoto() {
    setState(() {
      _photoFile = null;
      _photoMime = null;
      _photoMediaId = null;
      _photoIdempotencyKey = null;
      _photoState = _PhotoState.empty;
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
    if (_busy) return;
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
      setState(() => _step++);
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
    if (!_quoteIsCurrent) {
      if (!_pricingLoading) unawaited(_fetchPricingQuote());
      return;
    }
    _submit();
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
            actualWeightKg: inputs.weightKg,
            category: inputs.category,
            lengthCm: inputs.lengthCm,
            widthCm: inputs.widthCm,
            heightCm: inputs.heightCm,
            readyWindowEnd: inputs.readyWindowEnd,
            deadlineAt: inputs.deadlineAt,
            chosenRewardEurCents: inputs.rewardCents,
            // No Boost is offered before publication (J7A), so none is quoted
            // for. The key is omitted rather than sent as zero; the server's
            // creation contract defaults it, and an explicit zero would only
            // say the sender declined something they were never shown.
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
      var prefilled = false;
      setState(() {
        if (_pricingQuote?.commercialRoute?.token !=
            quote.commercialRoute?.token) {
          _acceptedRoute = null;
        }
        _pricingQuote = quote;
        _quotedInputs = inputs;
        _pricingLoading = false;
        // If reward is empty, prefill with recommended
        if (_reward.text.trim().isEmpty) {
          _reward.text = quote.recommendedReward.editableString;
          prefilled = true;
        }
      });
      // The prefill chose a reward, and a quote without a chosen reward has
      // no totals. One follow-up read prices it; the server does the sums.
      if (prefilled) unawaited(_fetchPricingQuote());
    } on ApiException catch (e) {
      if (!mounted || seq != _quoteSeq) return;
      setState(() {
        _pricingLoading = false;
        _pricingError = requestPricingFailureMessage(context, e);
      });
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
    final category = _category;
    final documents = category == ItemCategory.documents;
    // Documents are weighed by the server's pricing step, and a size is sent
    // only for the parcels that are asked for one — a clothing parcel not in
    // a box keeps whatever numbers an earlier choice left in the fields, and
    // sends none of them.
    final weight = documents ? null : parseDecimalInput(_weight.text);
    final sized = _sizeIsAsked;
    final length = sized ? parseDecimalInput(_length.text) : null;
    final width = sized ? parseDecimalInput(_width.text) : null;
    final height = sized ? parseDecimalInput(_height.text) : null;
    final reward = AppAmountField.centsOf(_reward);
    final readyEnd = _readyEnd;
    final deadline = _deadline;
    if (pickup == null ||
        delivery == null ||
        (!documents && (weight == null || weight <= 0)) ||
        readyEnd == null ||
        deadline == null ||
        (sized && _length.text.trim().isNotEmpty && length == null) ||
        (sized && _width.text.trim().isNotEmpty && width == null) ||
        (sized && _height.text.trim().isNotEmpty && height == null) ||
        (_reward.text.trim().isNotEmpty && reward == null)) {
      return null;
    }
    return (
      pickupPlaceId: pickup.id,
      deliveryPlaceId: delivery.id,
      category: category == null ? null : itemCategoryWire(category),
      weightKg: weight,
      lengthCm: length,
      widthCm: width,
      heightCm: height,
      readyWindowEnd: readyEnd,
      deadlineAt: deadline,
      rewardCents: reward,
    );
  }

  /// True when [_pricingQuote] was priced for exactly what the form holds.
  bool get _quoteIsCurrent =>
      _pricingQuote != null &&
      requestQuoteIsCurrent(_quotedInputs, _currentQuoteInputs());

  /// True when the quote's band and deposit fit the form as it stands,
  /// ignoring only the reward that is being adjusted.
  bool get _bandIsCurrent =>
      _pricingQuote != null &&
      requestQuoteBandIsCurrent(_quotedInputs, _currentQuoteInputs());

  /// Moves the offer by one step and prices it.
  ///
  /// The step is a whole euro. The floor is the server's minimum — pressing
  /// `−` at the minimum leaves the value where it is rather than sending an
  /// amount the server will refuse — and it is read from the band, which does
  /// not change when the reward does.
  void _adjustReward(int deltaCents) {
    final currentCents =
        AppAmountField.centsOf(_reward) ??
        (_quoteIsCurrent
            ? _pricingQuote?.recommendedReward.minorUnits
            : null) ??
        _rewardStepCents * 20;
    final minCents =
        (_bandIsCurrent ? _pricingQuote?.minimumReward.minorUnits : null) ??
        _rewardStepCents;
    final newCents = max(minCents, currentCents + deltaCents);
    final text = Money.eurCents(newCents).editableString;
    // Assigning `.text` collapses the selection to offset -1, which drops the
    // caret to the head of the field. A sender holding `+` would watch their
    // cursor jump to the front of the number they are adjusting.
    _reward.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    // The same path as typing, deliberately. A press is a keystroke here, not
    // a discrete choice: holding `+` through five steps must move the field
    // five times and read the price once.
    _onRewardChanged(text);
  }

  void _onRewardChanged(String text) {
    _onEdit(const ['sender_proposed_reward_eur_cents'])(text);
    _rewardDebounceTimer?.cancel();
    _rewardDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _fetchPricingQuote();
    });
  }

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

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const FieldErrorMap.empty();
      _bouncedBySubmit = false;
    });

    try {
      final documents = _category == ItemCategory.documents;
      final draft = DeliveryRequestDraft(
        pickupPlaceId: _pickup!.id,
        deliveryPlaceId: _delivery!.id,
        readyWindowStart: _readyStart!,
        readyWindowEnd: _readyEnd!,
        deadlineAt: _deadline!,
        actualWeightKg: documents ? null : parseDecimalInput(_weight.text),
        lengthCm: _sizeIsAsked ? parseDecimalInput(_length.text) : null,
        widthCm: _sizeIsAsked ? parseDecimalInput(_width.text) : null,
        heightCm: _sizeIsAsked ? parseDecimalInput(_height.text) : null,
        declaredValueEurCents: AppAmountField.centsOf(_declaredValue) ?? 0,
        senderProposedRewardEurCents: AppAmountField.centsOf(_reward) ?? 0,
        // Documents are named by their category, never by a title the field
        // kept from another category.
        title: documents
            ? itemCategoryLabel(L.of(context), ItemCategory.documents)
            : _title.text.trim(),
        // Documents forbid a weight the server weighs itself; nothing hidden
        // travels, and fragile is stated false because the tile is not shown
        // for them.
        category: _category!,
        handlingNotes: _handlingNotes.text.trim(),
        fragile: documents ? false : _fragile,
        itemPhotoMediaId: _photoMediaId!,
        commercialAssent: _pricingQuote?.commercialRoute?.assent,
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
      AppSnack.success(context, L.of(context).requestCreated);

      // A request that owes a deposit is `awaiting_deposit`: it exists, but no
      // traveller can see it. Sending the sender anywhere other than the
      // deposit would leave them believing they had posted something.
      final id = '${created.request.id}';
      if (created.postingDeposit != null) {
        context.pushReplacementNamed(
          Routes.requestDeposit,
          pathParameters: {'id': id},
        );
      } else {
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
    final errors = FieldErrorMap.from(error);
    final owner = _stepOwning(errors);

    // A staged photo the server no longer recognises has to be re-taken; the
    // id we hold is worthless, and pretending otherwise would leave Post
    // failing forever on a photo that looks present.
    final photoGone =
        error.code == ApiErrorCode.parcelItemPhotoUnavailable ||
        errors['item_photo_media_id'] != null;

    setState(() {
      _errors = errors;
      if (photoGone) {
        _photoMediaId = null;
        _photoState = _photoFile == null
            ? _PhotoState.empty
            : _PhotoState.failed;
      }
      if (owner != null) {
        _revealed.add(owner);
        _bouncedBySubmit = owner != _step;
        _step = owner;
      }
    });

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
      if (entry.value.any((field) => errors[field] != null)) return entry.key;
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
                  unawaited(_loadDraft());
                },
              ),
      );
    }
    final unclaimed = _errors.unclaimed(_claimedFields);
    final stepValid = _stepIsValid(l, _step);

    // There is deliberately no `Form` here. Its `validate()` was the vehicle
    // for the stale-error deadlock: `AppTextField` feeds its server
    // `errorText` into the validator, so one standing server error kept
    // `validate()` false forever while the only code that cleared server
    // errors sat behind that same gate. Validation is this screen's, computed
    // fresh in `_localProblems` and handed down as `errorText`.
    return DismissKeyboardOnTap(
      child: AppScaffold(
        topBar: AppTopBar(title: l.requestCreateTitle, showBack: true),
        // One scroll view that lays out every child, step or not. A lazy one
        // forgets the fields a step has scrolled past, and an error on one of
        // them then has nothing to scroll back to.
        body: SingleChildScrollView(
          controller: _scroll,
          padding: AppScrollPadding.pageWithFooter(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppStepIndicator(
                currentIndex: _step,
                steps: [
                  l.requestStepRoute,
                  l.requestStepParcel,
                  l.requestStepTiming,
                  l.requestStepReview,
                ],
                onStepTapped: _goBackToStep,
              ),
              const SizedBox(height: AppSpace.xl),

              // What the form kept from the last visit. Start over is the
              // only way to decline it: carrying on from the restored answers
              // is what the notice is for.
              if (_restoredDraft) ...[
                InfoNotice(
                  message: l.requestDraftKept,
                  icon: Icons.history_rounded,
                  actionLabel: l.actionStartOver,
                  onAction:
                      _busy || _picking || _photoState == _PhotoState.uploading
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
                0 => _routeStep(l),
                1 => _parcelStep(l),
                2 => _timingStep(l),
                _ => _reviewStep(l),
              },
            ],
          ),
        ),
        footer: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The button stays enabled on purpose. A disabled primary action
            // with nothing to explain it is the most common dead end in a form
            // like this; pressing it reveals exactly which fields are missing
            // and takes the user to the first one. What it will never do is
            // submit data the device already knows is incomplete.
            if (_revealed.contains(_step) && !stepValid) ...[
              InfoNotice(
                message: _footerProblemMessage(l),
                tone: StatusTone.bad,
                icon: Icons.error_outline_rounded,
              ),
              const SizedBox(height: AppSpace.md),
            ],
            Row(
              children: [
                // Back takes the width of the word "Back" and no more.
                // A fixed one-third share broke "Retour" across two lines in
                // French and "Back" itself at 1.6× text, and there is no
                // reason for a secondary action to claim a share of the bar
                // it cannot use.
                if (_step > 0) ...[
                  Flexible(
                    child: AppButton(
                      label: l.actionBack,
                      variant: AppButtonVariant.secondary,
                      expand: false,
                      onPressed: _busy ? null : () => _goBackToStep(_step - 1),
                    ),
                  ),
                  const SizedBox(width: AppSpace.md),
                ],
                Expanded(
                  child: AppButton(
                    label: _step == _lastStep
                        ? l.requestPostAction
                        : l.actionNext,
                    isLoading: _busy,
                    onPressed: _busy ? null : _next,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _footerProblemMessage(L l) {
    final count =
        _localProblems(l, _step).length + _serverProblems(_step).length;
    return count <= 1
        ? l.formFixBeforeContinuing
        : l.formFixCountBeforeContinuing(count);
  }

  // ---- Step 1: route -------------------------------------------------------

  /// The trip's stops, when the form was opened from one.
  List<CanonicalPlace> get _tripStops =>
      widget.prefill?.tripStops ?? const <CanonicalPlace>[];

  /// One-tap pickup choices: the trip's stops except its last (a pickup there
  /// would leave nowhere to deliver), or the sender's recent cities.
  List<CanonicalPlace> get _pickupQuickPlaces {
    final stops = _tripStops;
    if (stops.isNotEmpty) {
      return stops.length < 2 ? const [] : stops.sublist(0, stops.length - 1);
    }
    return _recentCities(excludeId: _pickup?.id);
  }

  /// One-tap delivery choices: only the trip stops after the chosen pickup,
  /// or the sender's recent cities.
  List<CanonicalPlace> get _deliveryQuickPlaces {
    final stops = _tripStops;
    if (stops.isNotEmpty) {
      final index = stops.indexWhere((stop) => stop.id == _pickup?.id);
      if (index < 0 || index + 1 >= stops.length) return const [];
      return stops.sublist(index + 1);
    }
    return _recentCities(excludeId: _delivery?.id);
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

  List<Widget> _routeStep(L l) {
    final sameProblem =
        _pickup != null && _delivery != null && _pickup!.id == _delivery!.id;
    final pickupQuick = _pickupQuickPlaces;
    final deliveryQuick = _deliveryQuickPlaces;

    return [
      AppSelectField(
        key: _anchor('pickup_place_id'),
        label: l.requestPickupLocation,
        isRequired: true,
        placeholder: l.actionSelect,
        value: _pickup == null ? null : placeLabel(_pickup!),
        secondary: _pickup == null ? null : placeContext(context, _pickup!),
        helper: l.requestPickupHint,
        errorText: _errorFor(l, 'pickup_place_id'),
        icon: Icons.outbox_rounded,
        onTap: () => _pickPlace(isPickup: true),
      ),
      if (pickupQuick.isNotEmpty)
        _placeChips(
          places: pickupQuick,
          selected: _pickup,
          onPicked: (place) => _applyPlace(isPickup: true, chosen: place),
        ),
      AppSelectField(
        key: _anchor('delivery_place_id'),
        label: l.requestDeliveryLocation,
        isRequired: true,
        placeholder: l.actionSelect,
        value: _delivery == null ? null : placeLabel(_delivery!),
        secondary: _delivery == null ? null : placeContext(context, _delivery!),
        helper: l.requestDeliveryHint,
        errorText: _errorFor(l, 'delivery_place_id'),
        icon: Icons.place_outlined,
        onTap: () => _pickPlace(isPickup: false),
      ),
      if (deliveryQuick.isNotEmpty)
        _placeChips(
          places: deliveryQuick,
          selected: _delivery,
          onPicked: (place) => _applyPlace(isPickup: false, chosen: place),
        ),
      if (sameProblem) ...[
        const SizedBox(height: AppSpace.sm),
        InfoNotice(
          message: l.validationSelectOne,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        ),
      ],
      const SizedBox(height: AppSpace.lg),
      InfoNotice(
        message: l.locationPrivacyBeforeFunding,
        icon: Icons.lock_outline_rounded,
      ),
    ];
  }

  // ---- Step 2: parcel ------------------------------------------------------
  //
  // Order is deliberate: the category first, because it decides which
  // questions follow at all; then the photo, the thing the sender is holding
  // and a traveller will look at; then what it is called and what it is; then
  // the physical facts; then value and handling. Required fields carry the
  // asterisk and the screen-reader word; optional ones say "Optional" in the
  // label rather than leaving the user to find out by pressing Next.
  //
  // Documents are named by their category and weighed by the server's
  // pricing step, so "what's inside", weight, size and fragility are not
  // asked for them — and whatever was typed before a switch
  // stays in the controllers for a switch back.

  List<Widget> _parcelStep(L l) {
    final documents = _category == ItemCategory.documents;

    return [
      SectionHeader(title: l.requestCategory),
      Wrap(
        key: _anchor('category'),
        spacing: AppSpace.sm,
        runSpacing: AppSpace.xs,
        children: [
          for (final category in _offeredCategories)
            ChoiceChip(
              label: Text(itemCategoryLabel(l, category)),
              selected: _category == category,
              onSelected: (value) {
                if (value) _selectCategory(category);
              },
            ),
        ],
      ),
      if (_errorFor(l, 'category') != null) ...[
        const SizedBox(height: AppSpace.sm),
        InfoNotice(
          message: _errorFor(l, 'category')!,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        ),
      ],
      const SizedBox(height: AppSpace.lg),

      _ItemPhotoSection(
        anchorKey: _anchor('item_photo_media_id'),
        help: documents ? l.requestItemPhotoHelpDocuments : null,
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
        onRemove: _removePhoto,
      ),
      const SizedBox(height: AppSpace.xl),

      if (!documents) ...[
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
        AppTextField(
          key: _anchor('actual_weight_kg'),
          focusNode: _focus('actual_weight_kg'),
          label: l.requestWeight,
          controller: _weight,
          isRequired: true,
          helper: l.requestWeightHelp,
          errorText: _errorFor(l, 'actual_weight_kg'),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          unit: l.requestWeightUnit,
          onChanged: _onEdit(const ['actual_weight_kg']),
        ),

        // Clothing and "something else" are in a box only when the sender
        // says so, and only then is a size asked for.
        if (_categoryCarriesBoxSize)
          AppCheckTile(
            value: _packedInBox,
            onChanged: _togglePackedInBox,
            title: l.requestPackedInBox,
          ),
        if (_sizeIsAsked) ...[
          AppSegmentedChoice<_SizePreset>(
            key: _anchor('dimensions'),
            label: l.requestDimensions,
            isRequired: true,
            options: [
              AppChoice(value: _SizePreset.small, label: l.requestSizeSmall),
              AppChoice(value: _SizePreset.medium, label: l.requestSizeMedium),
              AppChoice(value: _SizePreset.exact, label: l.requestSizeExact),
            ],
            selected: _sizePreset,
            onSelect: _selectSize,
            helper: switch (_sizePreset) {
              _SizePreset.small => l.requestSizeSmallHelp,
              _SizePreset.medium => l.requestSizeMediumHelp,
              _SizePreset.exact => l.requestSizeExactHelp,
              null => null,
            },
            // The group's own refusal — "Choose a size", or the server's
            // dimensions error — sits with the choice it is about.
            errorText: _errorFor(l, 'dimensions'),
          ),
          if (_sizePreset == _SizePreset.exact)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _DimensionField(
                    anchorKey: _anchor('length_cm'),
                    focusNode: _focus('length_cm'),
                    label: l.requestLength,
                    controller: _length,
                    unit: l.requestDimensionUnit,
                    errorText: _errorFor(l, 'length_cm'),
                    onChanged: _onEdit(const ['length_cm', 'dimensions']),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: _DimensionField(
                    anchorKey: _anchor('width_cm'),
                    focusNode: _focus('width_cm'),
                    label: l.requestWidth,
                    controller: _width,
                    unit: l.requestDimensionUnit,
                    errorText: _errorFor(l, 'width_cm'),
                    onChanged: _onEdit(const ['width_cm', 'dimensions']),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: _DimensionField(
                    anchorKey: _anchor('height_cm'),
                    focusNode: _focus('height_cm'),
                    label: l.requestHeight,
                    controller: _height,
                    unit: l.requestDimensionUnit,
                    errorText: _errorFor(l, 'height_cm'),
                    onChanged: _onEdit(const ['height_cm', 'dimensions']),
                  ),
                ),
              ],
            ),
          const SizedBox(height: AppSpace.sm),
          Text(
            l.requestSizeExplainer,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.colors.textTertiary),
          ),
          const SizedBox(height: AppSpace.xl),
        ],
      ],

      AppAmountField(
        key: _anchor('declared_value_eur_cents'),
        focusNode: _focus('declared_value_eur_cents'),
        label: l.requestDeclaredValue,
        controller: _declaredValue,
        isRequired: !documents,
        helper: l.requestDeclaredValueHelp,
        errorText: _errorFor(l, 'declared_value_eur_cents'),
        onChanged: _onEdit(const ['declared_value_eur_cents']),
      ),
      if (!documents) ...[
        const SizedBox(height: AppSpace.sm),
        AppCheckTile(
          value: _fragile,
          onChanged: (value) => setState(() {
            _fragile = value;
            _errors = _errors.without(const ['fragile']);
          }),
          title: l.requestFragile,
          errorText: _errors['fragile'],
        ),
      ],
      const SizedBox(height: AppSpace.lg),
      AppTextField(
        key: _anchor('handling_notes'),
        label: '${l.requestHandlingNotes} · ${l.fieldOptional}',
        controller: _handlingNotes,
        hint: documents
            ? l.requestHandlingNotesHintDocuments
            : l.requestHandlingNotesHint,
        maxLines: 3,
        minLines: 2,
        errorText: _errors['handling_notes'],
        textCapitalization: TextCapitalization.sentences,
        onChanged: _onEdit(const ['handling_notes']),
      ),
    ];
  }

  // ---- Step 3: timing ------------------------------------------------------

  /// True when both pickup fields already hold exactly [window].
  bool _isPickupWindow(PickupWindow window) =>
      _readyStart == window.start && _readyEnd == window.end;

  List<Widget> _timingStep(L l) {
    final locale = Localizations.localeOf(context);
    final pickupZone = _pickup?.timeZone;
    final deliveryZone = _delivery?.timeZone;
    // The chips are read against the app's clock, so a test can pin "now", and
    // on the clock of the city each moment happens in.
    final windows = pickupQuickWindowsIn(pickupZone, ref.read(clockProvider)());
    final until = _readyEnd;
    final deadlineChips = until == null
        ? const <(String, DateTime)>[]
        : <(String, DateTime)>[
            (
              l.requestDeadlineSameDay,
              deadlineEndOfDayIn(deliveryZone, until, 0),
            ),
            (
              l.requestDeadlineNextDay,
              deadlineEndOfDayIn(deliveryZone, until, 1),
            ),
            (
              l.requestDeadlineThreeDays,
              deadlineEndOfDayIn(deliveryZone, until, 3),
            ),
          ];
    final pickupDiffers =
        pickupZone != null &&
        PlaceClock.differsFromDevice(pickupZone, _readyStart ?? DateTime.now());
    final deliveryDiffers =
        deliveryZone != null &&
        PlaceClock.differsFromDevice(deliveryZone, _deadline ?? DateTime.now());
    final pickupCity = _pickup == null ? '' : placeLabel(_pickup!);
    final deliveryCity = _delivery == null ? '' : placeLabel(_delivery!);

    return [
      Wrap(
        spacing: AppSpace.sm,
        runSpacing: AppSpace.xs,
        children: [
          if (windows.today case final today?)
            ChoiceChip(
              label: Text(l.requestPickupToday),
              selected: _isPickupWindow(today),
              onSelected: (value) {
                if (value) _applyPickupWindow(today);
              },
            ),
          ChoiceChip(
            label: Text(l.requestPickupTomorrow),
            selected: _isPickupWindow(windows.tomorrow),
            onSelected: (value) {
              if (value) _applyPickupWindow(windows.tomorrow);
            },
          ),
          ChoiceChip(
            label: Text(l.requestPickupNext7),
            selected: _isPickupWindow(windows.next7),
            onSelected: (value) {
              if (value) _applyPickupWindow(windows.next7);
            },
          ),
          ChoiceChip(
            label: Text(l.requestPickupChooseDates),
            selected: false,
            onSelected: (value) {
              if (value) unawaited(_pickReadyStart());
            },
          ),
        ],
      ),
      const SizedBox(height: AppSpace.md),
      AppSelectField(
        key: _anchor('ready_window_start'),
        label: l.requestReadyFrom,
        isRequired: true,
        placeholder: l.actionSelect,
        value: _readyStart == null
            ? null
            : LocaleFormats.dateTime(locale, _readyStart!, zone: pickupZone),
        helper: l.requestReadyWindowHelp,
        errorText: _errorFor(l, 'ready_window_start'),
        icon: Icons.event_available_rounded,
        onTap: _pickReadyStart,
      ),
      AppSelectField(
        key: _anchor('ready_window_end'),
        label: l.requestReadyUntil,
        isRequired: true,
        placeholder: l.actionSelect,
        value: _readyEnd == null
            ? null
            : LocaleFormats.dateTime(locale, _readyEnd!, zone: pickupZone),
        helper: pickupDiffers ? l.journeyLocalTime(pickupCity) : null,
        errorText: _errorFor(l, 'ready_window_end'),
        icon: Icons.event_busy_rounded,
        onTap: _pickReadyEnd,
      ),
      // Offered only once there is an "until" to count from.
      if (deadlineChips.isNotEmpty) ...[
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.xs,
          children: [
            for (final (label, value) in deadlineChips)
              ChoiceChip(
                label: Text(label),
                selected: _deadline == value,
                onSelected: (selected) {
                  if (selected) _applyDeadline(value);
                },
              ),
            ChoiceChip(
              label: Text(l.requestDeadlineChoose),
              selected: false,
              onSelected: (value) {
                if (value) unawaited(_pickDeadline());
              },
            ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
      ],
      AppSelectField(
        key: _anchor('deadline_at'),
        label: l.requestDeadline,
        isRequired: true,
        placeholder: l.actionSelect,
        value: _deadline == null
            ? null
            : LocaleFormats.dateTime(locale, _deadline!, zone: deliveryZone),
        helper: deliveryDiffers
            ? l.journeyLocalTime(deliveryCity)
            : l.requestDeadlineHelp,
        errorText: _errorFor(l, 'deadline_at'),
        icon: Icons.flag_outlined,
        onTap: _pickDeadline,
      ),
    ];
  }

  // ---- Step 4: review ------------------------------------------------------

  List<Widget> _commercialReview(L l, CommercialRoute route, Locale locale) {
    final language = locale.languageCode;
    if (!_bandIsCurrent) return [InfoNotice(message: l.pricingUpdating)];
    if (!route.available(language)) {
      return [InfoNotice(message: l.commercialClosed, tone: StatusTone.bad)];
    }
    final categories = [
      for (final category in _offeredCategories)
        if (route.categories.contains(itemCategoryWire(category)))
          itemCategoryLabel(l, category),
    ].join(', ');
    final modes = [
      if (route.modes.contains('FLIGHT')) l.journeyModeFlight,
      if (route.modes.contains('DRIVE')) l.journeyModeDrive,
      if (route.modes.contains('SEA')) l.journeyModeSea,
    ].join(', ');
    return [
      SectionHeader(title: l.commercialTitle, subtitle: route.revision),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(route.instructions(language)),
            const SizedBox(height: AppSpace.md),
            Text(modes),
            Text(categories),
            Text(
              l.commercialLimits(
                route.grams.toString(),
                Money.eurCents(route.cents).format(locale),
              ),
            ),
            for (final key in route.documents)
              Text('• ${route.document(key, language)}'),
            const SizedBox(height: AppSpace.md),
            Text(
              route.claimHours > 0
                  ? l.commercialClaim(
                      Money.eurCents(route.claimCents).format(locale),
                      route.claimHours.toString(),
                    )
                  : l.commercialNoClaim,
            ),
            const SizedBox(height: AppSpace.md),
            Text(l.commercialNotice),
          ],
        ),
      ),
      if (!_fitsRoute(route))
        InfoNotice(message: l.commercialOutside, tone: StatusTone.bad)
      else
        AppCheckTile(
          title: l.commercialCheck,
          value: _acceptedRoute == route.token,
          onChanged: (checked) =>
              setState(() => _acceptedRoute = checked ? route.token : null),
        ),
    ];
  }

  List<Widget> _reviewStep(L l) {
    final locale = Localizations.localeOf(context);
    final pickup = _pickup;
    final delivery = _delivery;

    return [
      SectionHeader(title: l.requestReviewTitle),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pickup != null && delivery != null)
              RouteSummary(from: placeLabel(pickup), to: placeLabel(delivery)),
            const SizedBox(height: AppSpace.md),
            if (_category != ItemCategory.documents)
              DetailRow(label: l.requestTitle, value: Text(_title.text.trim())),
            if (_category != null)
              DetailRow(
                label: l.requestCategory,
                value: Text(itemCategoryLabel(l, _category!)),
              ),
            // Documents have no weight or dimensions to review; the category
            // row above already says what they are.
            if (_category != ItemCategory.documents)
              DetailRow(
                label: l.requestWeight,
                value: Text(
                  formatWeight(context, parseDecimalInput(_weight.text)),
                ),
              ),
            if (_sizeIsAsked &&
                !_dimensionsPartial &&
                _length.text.trim().isNotEmpty)
              DetailRow(
                label: l.requestDimensions,
                value: Text(
                  formatDimensions(
                    context,
                    parseDecimalInput(_length.text),
                    parseDecimalInput(_width.text),
                    parseDecimalInput(_height.text),
                  ),
                ),
              ),
            DetailRow(
              label: l.requestItemPhoto,
              value: Text(
                _photoMediaId != null
                    ? l.requestItemPhotoReady
                    : l.requestItemPhotoRequired,
                textAlign: TextAlign.end,
              ),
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
          ],
        ),
      ),
      const SizedBox(height: AppSpace.xl),

      if (_pricingQuote?.commercialRoute case final route?) ...[
        ..._commercialReview(l, route, locale),
        const SizedBox(height: AppSpace.xl),
      ],
      SectionHeader(title: l.requestAcknowledgementsTitle),
      // Five separate statements, not one blanket agreement: each is a
      // distinct claim about a physical object crossing a border, and a
      // dispute can turn on exactly one of them.
      AppCheckTile(
        key: _anchor('description_is_accurate'),
        value: _ackDescription,
        onChanged: (v) => setState(() {
          _ackDescription = v;
          _errors = _errors.without(const ['description_is_accurate']);
        }),
        title: l.requestAckDescriptionAccurate,
        errorText: _errors['description_is_accurate'],
      ),
      AppCheckTile(
        key: _anchor('item_is_legal'),
        value: _ackLegal,
        onChanged: (v) => setState(() {
          _ackLegal = v;
          _errors = _errors.without(const ['item_is_legal']);
        }),
        title: l.requestAckItemLegal,
        errorText: _errors['item_is_legal'],
      ),
      AppCheckTile(
        key: _anchor('no_prohibited_goods'),
        value: _ackProhibited,
        onChanged: (v) => setState(() {
          _ackProhibited = v;
          _errors = _errors.without(const ['no_prohibited_goods']);
        }),
        title: l.requestAckNoProhibited,
        errorText: _errors['no_prohibited_goods'],
        linkLabel: l.requestProhibitedItemsLink,
        onLink: _showProhibited,
      ),
      AppCheckTile(
        key: _anchor('declared_value_is_accurate'),
        value: _ackValue,
        onChanged: (v) => setState(() {
          _ackValue = v;
          _errors = _errors.without(const ['declared_value_is_accurate']);
        }),
        title: l.requestAckValueAccurate,
        errorText: _errors['declared_value_is_accurate'],
      ),
      AppCheckTile(
        key: _anchor('customs_responsibilities_understood'),
        value: _ackCustoms,
        onChanged: (v) => setState(() {
          _ackCustoms = v;
          _errors = _errors.without(const [
            'customs_responsibilities_understood',
          ]);
        }),
        title: l.requestAckCustoms,
        errorText: _errors['customs_responsibilities_understood'],
      ),
      if (_revealed.contains(_lastStep) && !_allAcknowledged) ...[
        const SizedBox(height: AppSpace.md),
        InfoNotice(
          message: l.requestAckAllRequired,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        ),
      ],
      // The offer, and nothing else. There is no Boost here and there cannot
      // be one: see the library comment. The whole section is about one
      // number — what the sender is offering the traveller to carry this.
      SectionHeader(
        title: l.pricingYourOfferLabel,
        subtitle: l.requestProposedRewardHelp,
      ),
      if (_pricingLoading && _pricingQuote == null)
        const Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
            child: CircularProgressIndicator(),
          ),
        )
      else ...[
        // The band the offer sits in, stated before the sender chooses rather
        // than discovered by being refused. Both figures are the server's, and
        // neither depends on the reward, so the band stays while one is being
        // priced.
        if (_bandIsCurrent) ...[
          _OfferBand(
            minimum: _pricingQuote!.minimumReward,
            recommended: _pricingQuote!.recommendedReward,
          ),
          // The price band is priced from the parcel, not from the reward, so
          // this note belongs with it and survives a reward change.
          if (_pricingQuote!.isPricedBySize) ...[
            const SizedBox(height: AppSpace.sm),
            SizePricingNote(
              chargeableKg: _pricingQuote!.chargeableWeightKg,
              actualKg: _pricingQuote!.actualWeightKg,
            ),
          ],
          const SizedBox(height: AppSpace.md),
        ],

        AppAmountStepper(
          key: _anchor('sender_proposed_reward_eur_cents'),
          focusNode: _focus('sender_proposed_reward_eur_cents'),
          label: l.pricingYourOfferLabel,
          // The section heading two lines above already says "Your offer".
          labelVisible: false,
          controller: _reward,
          errorText: _errorFor(l, 'sender_proposed_reward_eur_cents'),
          onChanged: _onRewardChanged,
          decrementLabel: l.pricingDecrementStep,
          incrementLabel: l.pricingIncrementStep,
          onDecrement: () => _adjustReward(-_rewardStepCents),
          onIncrement: () => _adjustReward(_rewardStepCents),
        ),

        // The typed amount is compared with the band's recommendation, so
        // this note is instant and survives the quote refresh.
        if (_bandIsCurrent &&
            _errorFor(l, 'sender_proposed_reward_eur_cents') == null) ...[
          if ((AppAmountField.centsOf(_reward) ?? 0) <
              _pricingQuote!.recommendedReward.minorUnits)
            InfoNotice(
              message: l.pricingBelowRecommended,
              tone: StatusTone.neutral,
              icon: Icons.info_outline_rounded,
            )
          else
            InfoNotice(
              message: l.pricingCompetitive,
              tone: StatusTone.good,
              icon: Icons.check_circle_outline_rounded,
            ),
          const SizedBox(height: AppSpace.md),
        ],

        if (_pricingQuote != null)
          _PricingTotalsCard(quote: _pricingQuote!, isCurrent: _quoteIsCurrent),

        if (_pricingError != null) ...[
          const SizedBox(height: AppSpace.sm),
          InfoNotice(
            message: _pricingError!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
            actionLabel: l.actionRetry,
            onAction: _fetchPricingQuote,
          ),
        ],
      ],
    ];
  }

  void _showProhibited() {
    showAppSheet<void>(
      context,
      builder: (sheetContext) {
        final sheetL = L.of(sheetContext);
        return AppSheet(
          title: sheetL.requestProhibitedItemsLink,
          child: Text(
            sheetL.requestAckNoProhibited,
            style: Theme.of(sheetContext).textTheme.bodyMedium,
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Pieces
// ---------------------------------------------------------------------------

/// The required photograph of the item.
///
/// Sits at the head of the parcel step because it is the first thing a
/// traveller looks at and the first thing the sender has to hand. One image,
/// not a gallery: V1 needs evidence of what is being carried, and a
/// multi-image manager would be a bigger surface with no more truth in it.
class _ItemPhotoSection extends StatelessWidget {
  const _ItemPhotoSection({
    required this.anchorKey,
    required this.help,
    required this.state,
    required this.file,
    required this.progress,
    required this.localError,
    required this.errorText,
    required this.failureCopy,
    required this.canRetry,
    required this.busy,
    required this.onGallery,
    required this.onCamera,
    required this.onRetry,
    required this.onRemove,
  });

  final GlobalKey anchorKey;

  /// The line under the heading; null keeps the general one.
  final String? help;
  final _PhotoState state;
  final XFile? file;
  final double progress;

  /// A refusal this device made — too large, wrong type. Always shown,
  /// because it is the answer to a tap the user just made.
  final String? localError;

  final String? errorText;
  final String? failureCopy;
  final bool canRetry;
  final bool busy;
  final VoidCallback onGallery;
  final VoidCallback onCamera;
  final VoidCallback onRetry;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final uploading = state == _PhotoState.uploading;
    return Column(
      key: anchorKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: l.requestItemPhoto,
          subtitle: help ?? l.requestItemPhotoHelp,
        ),
        if (file != null || state == _PhotoState.ready) ...[
          if (file != null)
            _PhotoPreview(file: file!, state: state, progress: progress)
          else
            Text(l.requestItemPhotoReady),
          const SizedBox(height: AppSpace.md),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: l.requestItemPhotoReplace,
                  variant: AppButtonVariant.secondary,
                  icon: Icons.photo_library_outlined,
                  onPressed: busy || uploading ? null : onGallery,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: AppButton(
                  label: l.requestItemPhotoRemove,
                  variant: AppButtonVariant.tertiary,
                  icon: Icons.delete_outline_rounded,
                  onPressed: busy || uploading ? null : onRemove,
                ),
              ),
            ],
          ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: l.requestItemPhotoFromGallery,
                  variant: AppButtonVariant.secondary,
                  icon: Icons.photo_library_outlined,
                  onPressed: busy ? null : onGallery,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: AppButton(
                  label: l.requestItemPhotoTakePhoto,
                  variant: AppButtonVariant.secondary,
                  icon: Icons.photo_camera_outlined,
                  onPressed: busy ? null : onCamera,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpace.sm),
        Text(
          l.requestItemPhotoFormatRule,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: c.textTertiary),
        ),

        if (uploading) ...[
          const SizedBox(height: AppSpace.md),
          Semantics(
            liveRegion: true,
            label: l.requestItemPhotoUploading,
            child: LinearProgressIndicator(
              value: progress == 0 ? null : progress,
            ),
          ),
        ],

        // A failed upload keeps the file and offers Retry beside it. The retry
        // carries the same idempotency key, so an attempt that actually
        // reached the server before the connection died re-attaches to that
        // row instead of creating a second one.
        if (state == _PhotoState.failed) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            // A restored draft kept the file, not the server's last sentence.
            message: failureCopy ?? l.requestItemPhotoUploadFailed,
            tone: canRetry ? StatusTone.waiting : StatusTone.bad,
            icon: Icons.refresh_rounded,
            actionLabel: canRetry ? l.actionRetry : null,
            onAction: canRetry && !busy ? onRetry : null,
          ),
        ],

        if (localError != null) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: localError!,
            tone: StatusTone.bad,
            icon: Icons.error_outline_rounded,
          ),
        ],

        if (localError == null &&
            errorText != null &&
            state != _PhotoState.failed) ...[
          const SizedBox(height: AppSpace.md),
          InfoNotice(
            message: errorText!,
            // An upload still in flight blocks the step but is nobody's
            // mistake, and colouring it as one sends the sender looking for a
            // different photograph.
            tone: uploading ? StatusTone.waiting : StatusTone.bad,
            icon: uploading
                ? Icons.hourglass_top_rounded
                : Icons.error_outline_rounded,
          ),
        ],

        const SizedBox(height: AppSpace.sm),
        Text(
          l.requestItemPhotoPrivacy,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: c.textTertiary),
        ),
      ],
    );
  }
}

/// The chosen image, at a size worth looking at.
///
/// Reads from the local file rather than from the server: the bytes are on the
/// device already, and asking the API for a signed URL to show the user their
/// own photograph would be a round trip for nothing.
class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({
    required this.file,
    required this.state,
    required this.progress,
  });

  final XFile file;
  final _PhotoState state;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;

    final (label, tone, icon) = switch (state) {
      _PhotoState.ready => (
        l.requestItemPhotoReady,
        StatusTone.good,
        Icons.check_circle_rounded,
      ),
      _PhotoState.uploading => (
        l.requestItemPhotoUploading,
        StatusTone.waiting,
        Icons.cloud_upload_outlined,
      ),
      _PhotoState.failed => (
        l.requestItemPhotoUploadFailed,
        StatusTone.bad,
        Icons.error_outline_rounded,
      ),
      _PhotoState.empty => (
        l.requestItemPhotoChoose,
        StatusTone.neutral,
        Icons.image_outlined,
      ),
    };
    final style = StatusStyle.of(context, tone);

    return Semantics(
      image: true,
      label: '${l.requestItemPhoto}. $label',
      child: ExcludeSemantics(
        child: Container(
          decoration: BoxDecoration(
            color: c.surfaceSunken,
            borderRadius: AppRadius.rMd,
            border: Border.all(color: c.hairlineStrong),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              SizedBox(
                height: 180,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Decoded at the preview's width, not the photo's 2048 px;
                    // the upload still sends the file itself.
                    LayoutBuilder(
                      builder: (context, constraints) => Image.file(
                        File(file.path),
                        fit: BoxFit.cover,
                        cacheWidth: decodeWidthFor(
                          context,
                          constraints.maxWidth,
                        ),
                        // A picked file can be gone by the time it is drawn —
                        // a share-sheet temporary, a revoked permission. A
                        // grey placeholder is a far better answer than a red
                        // box of framework text.
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: c.surfaceSunken,
                          child: Icon(
                            Icons.image_not_supported_outlined,
                            color: c.textTertiary,
                          ),
                        ),
                      ),
                    ),
                    if (state == _PhotoState.uploading)
                      ColoredBox(
                        color: c.surface.withValues(alpha: 0.55),
                        child: Center(
                          child: SizedBox(
                            width: 42,
                            height: 42,
                            child: CircularProgressIndicator(
                              value: progress == 0 ? null : progress,
                              strokeWidth: 3,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.lg,
                  vertical: AppSpace.md,
                ),
                child: Row(
                  children: [
                    Icon(icon, size: 18, color: style.accent),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        label,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The categories a sender may choose. `unknown` is a parse fallback for rows
/// this build does not recognise, never an option.
const _offeredCategories = <ItemCategory>[
  ItemCategory.documents,
  ItemCategory.smallBox,
  ItemCategory.electronics,
  ItemCategory.clothing,
  ItemCategory.other,
];

class _DimensionField extends StatelessWidget {
  const _DimensionField({
    required this.anchorKey,
    required this.focusNode,
    required this.label,
    required this.controller,
    required this.unit,
    required this.errorText,
    required this.onChanged,
  });

  final GlobalKey anchorKey;
  final FocusNode focusNode;
  final String label;
  final TextEditingController controller;
  final String unit;

  /// Bound at last. The server answers a bad measurement with `length_cm`,
  /// and until 8F-B nothing on this screen rendered that key — which is how a
  /// refusal became a silent jump back to this step.
  final String? errorText;

  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => AppTextField(
    key: anchorKey,
    focusNode: focusNode,
    label: label,
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: TextInputAction.next,
    onChanged: onChanged,
    unit: unit,
    errorText: errorText,
  );
}

/// The band the offer has to sit in: the server's minimum and its
/// recommendation, side by side above the input.
///
/// Read-only on purpose. The recommendation is already in the field when the
/// step opens, so these two are reference points rather than controls — what
/// the sender may not go below, and what the server thinks will get carried.
/// One sunken strip divided by a hairline rather than two bordered cards: this
/// is supporting context for the number below it, not two more decisions.
class _OfferBand extends StatelessWidget {
  const _OfferBand({required this.minimum, required this.recommended});

  final Money minimum;
  final Money recommended;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final locale = Localizations.localeOf(context);

    return Container(
      decoration: BoxDecoration(
        color: c.surfaceSunken,
        borderRadius: AppRadius.rMd,
        border: Border.all(color: c.hairline),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _OfferBandCell(
                label: l.pricingMinimumLabel,
                value: minimum.format(locale),
                emphasised: false,
              ),
            ),
            SizedBox(width: 1, child: ColoredBox(color: c.hairline)),
            Expanded(
              child: _OfferBandCell(
                label: l.pricingRecommendedLabel,
                value: recommended.format(locale),
                emphasised: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OfferBandCell extends StatelessWidget {
  const _OfferBandCell({
    required this.label,
    required this.value,
    required this.emphasised,
  });

  final String label;
  final String value;

  /// The recommendation carries the brand colour; the minimum is a bound, not
  /// a suggestion, and colouring both would recommend neither.
  final bool emphasised;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Semantics(
      container: true,
      label: label,
      value: value,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: text.bodySmall?.copyWith(
                  color: emphasised ? c.brandInk : c.textSecondary,
                  fontWeight: emphasised ? FontWeight.w600 : null,
                ),
              ),
              const SizedBox(height: AppSpace.xxs),
              Text(
                value,
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: emphasised ? c.brandInk : c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the sender is about to owe for this offer, as the server states it
/// (J6.3, narrowed by J7A).
///
/// Every figure is a `chosen_terms` field: the same terms, under the same
/// names, that the Offer and the Deal will carry. Nothing here adds anything
/// to anything — `travelerTotal` and `senderTotalWithBoost` are read verbatim,
/// and they are the whole obligation whatever it is made of.
///
/// Three lines, always. A request being created carries no Boost (J7A), so
/// there is no Boost bonus, no Boost fee and no split between a base reward
/// and a total to print — and a card that could name a Boost here would be
/// naming something the sender was never offered. The itemised Boost reading
/// lives where a Boost can exist: the Boost screen, the Offer and the Deal.
///
/// While the form holds a reward the quote was not priced for, the old figures
/// are dimmed, hidden from screen readers and marked as updating: a stale
/// total must never read as this request's total.
class _PricingTotalsCard extends StatelessWidget {
  const _PricingTotalsCard({required this.quote, required this.isCurrent});

  final PostingPricingQuote quote;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);
    final terms = quote.chosenTerms;

    final lines = <MoneyLine>[];
    if (terms.hasTotals) {
      lines.add(
        MoneyLine(label: l.moneyTravelerReceives, amount: terms.travelerTotal!),
      );
      if (terms.platformFee case final fee?) {
        lines.add(MoneyLine(label: l.moneyPlatformFee, amount: fee));
      }
      lines.add(
        MoneyLine.total(
          label: l.moneyYouPay,
          amount: terms.senderTotalWithBoost!,
        ),
      );
    }

    final figures = Column(
      key: const ValueKey('request-pricing-totals'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lines.isNotEmpty)
          MoneyBreakdown(title: l.moneyBreakdownTitle, lines: lines),
        const SizedBox(height: AppSpace.sm),
        AppCard(
          child: DetailRow(
            label: l.depositSectionTitle,
            value: Text(
              quote.deposit.recommendedDeposit.format(locale),
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The bar's slot is always reserved, even while current: inserting it
        // only while stale pushed the card and everything below it down by its
        // own height on every keystroke.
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
