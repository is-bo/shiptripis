/// The ticket for one leg: a flight's boarding pass or a ferry's ticket.
///
/// Proof is what lets a sender believe the trip is real, so the screen leads
/// with that rather than treating it as paperwork.
///
/// The server verifies the file's actual bytes against its declared type, so a
/// renamed `.jpg` is refused. Stating the rule up front is cheaper than an
/// upload that fails at the far end of a phone connection — and the local
/// checks here exist only to save that round trip. The server remains the
/// authority.
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart' show ImageSource, XFile;
import 'package:intl/intl.dart' show Bidi;

import '../../app/app_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/media/pick_guard.dart';
import '../../core/media/pick_blocked_message.dart';
import '../../core/format/locale_formats.dart';
import '../../core/session/session.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/navigation.dart';
import '../../design/components/primitives.dart';
import '../../design/components/status.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../domain/canonical_place.dart';
import '../../domain/journey.dart';
import '../../l10n/app_localizations.dart';
import 'journey_labels.dart';

/// What the server accepts. Duplicated here only to avoid a doomed upload.
const _maxProofBytes = 10 * 1024 * 1024;
const _allowedProofTypes = ['image/jpeg', 'image/png', 'image/webp'];

enum _ProofKind {
  ticket,
  boardingPass,
  bookingConfirmation;

  String get wire => switch (this) {
    _ProofKind.ticket => 'ticket',
    _ProofKind.boardingPass => 'boarding_pass',
    _ProofKind.bookingConfirmation => 'booking_confirmation',
  };
}

/// Copy for every proof refusal the server can send.
///
/// Branching on the machine code, never on the server's English, and never on
/// a raw provider message: the deployed failure that started Phase 8F-A was a
/// storage `AccessDenied` surfacing as "this isn't your fault, try again in a
/// moment", which was both untrue and unactionable. Each of these says what
/// went wrong and what to do about it; the request id stays available to
/// support through the failure's own affordance rather than in the sentence.
String? proofFailureCopy(BuildContext context, ApiException error) {
  final l = L.of(context);
  return switch (error.code.raw) {
    'journey_proof_upload_closed' => l.proofErrorUploadClosed,
    'proof_not_required' => l.proofDriveNotRequired,
    'journey_not_owned' => l.journeyErrorNotOwned,
    'proof_file_missing' => l.proofThreeThings,
    'proof_file_too_large' => l.proofFileTooLarge,
    'proof_media_type_unsupported' => l.proofFileTypeNotAllowed,
    'proof_kind_unknown' => l.proofKindLabel,
    'proof_storage_unavailable' => l.proofErrorStorageUnavailable,
    _ => switch (error.statusCode) {
      413 => l.proofFileTooLarge,
      415 => l.proofFileTypeNotAllowed,
      _ => null,
    },
  };
}

class LegProofScreen extends ConsumerStatefulWidget {
  const LegProofScreen({
    required this.journeyId,
    required this.legId,
    super.key,
  });

  final int journeyId;
  final int legId;

  @override
  ConsumerState<LegProofScreen> createState() => _LegProofScreenState();
}

class _LegProofScreenState extends ConsumerState<LegProofScreen> {
  _ProofKind _kind = _ProofKind.ticket;
  XFile? _file;
  String? _fileMime;

  /// Identifies the *file*, not the attempt, and is regenerated only when a
  /// different image is chosen. That is what makes Retry safe: the server
  /// recognises the second attempt as the same upload and returns the row the
  /// first one may already have created.
  String? _idempotencyKey;

  bool _busy = false;
  double _progress = 0;
  String? _fileError;

  /// The last failure, kept so the screen can offer Retry beside the file
  /// that is still selected rather than dropping the user back to the gallery.
  ApiException? _lastFailure;

  Future<void> _pick(ImageSource source) async {
    final l = L.of(context);
    final XFile? picked;
    try {
      picked = await ref
          .read(pickGuardProvider)
          .pickImage(PickPurpose.ticketProof, source: source, imageQuality: 92);
    } on PickBlockedException catch (error) {
      if (mounted) {
        AppSnack.failure(context, null, fallback: l.pickBlocked(error));
      }
      return;
    }
    if (picked == null || !mounted) return;

    final bytes = await File(picked.path).length();
    if (!mounted) return;
    if (bytes > _maxProofBytes) {
      setState(() => _fileError = l.proofFileTooLarge);
      return;
    }
    final mime = picked.mimeType ?? _mimeFromPath(picked.path);
    if (!_allowedProofTypes.contains(mime)) {
      setState(() => _fileError = l.proofFileTypeNotAllowed);
      return;
    }

    setState(() {
      _fileError = null;
      _lastFailure = null;
      _file = picked;
      _fileMime = mime;
      _idempotencyKey = _newIdempotencyKey();
    });
  }

  /// Random rather than derived from the file: two different boarding passes
  /// can be byte-identical after the picker re-encodes them, and collapsing
  /// those into one proof would be worse than an extra row.
  static String _newIdempotencyKey() {
    final random = Random.secure();
    return List.generate(
      4,
      (_) => random.nextInt(1 << 32).toRadixString(36),
    ).join();
  }

  static String _mimeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    return '';
  }

  Future<void> _upload() async {
    final file = _file;
    if (file == null) return;

    setState(() {
      _busy = true;
      _progress = 0;
      _lastFailure = null;
    });
    final l = L.of(context);

    try {
      await ref
          .read(journeyRepositoryProvider)
          .uploadProof(
            journeyId: widget.journeyId,
            legId: widget.legId,
            filePath: file.path,
            fileName: file.name,
            kind: _kind.wire,
            contentType: _fileMime,
            idempotencyKey: _idempotencyKey,
            onProgress: (sent, total) {
              if (mounted && total > 0) {
                setState(() => _progress = sent / total);
              }
            },
          );
      if (!mounted) return;
      ref.invalidate(journeyDetailProvider(widget.journeyId));
      refreshVolatileState(ref);
      AppSnack.success(context, l.proofUploaded);
      context.pop();
    } on ApiException catch (error) {
      if (!mounted) return;
      // The file stays selected. A storage hiccup or a dropped connection is
      // not a reason to make someone find their boarding pass again.
      setState(() => _lastFailure = error);
      AppSnack.failure(
        context,
        error,
        fallback: proofFailureCopy(context, error),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final journey = ref.watch(journeyDetailProvider(widget.journeyId));
    final data = journey.value;
    final leg = data?.legs.where((x) => x.id == widget.legId).firstOrNull;
    // Whether a leg needs a ticket is the server's answer, never a guess from
    // its mode. Proof is only accepted before publication: once the journey is
    // live the upload endpoint refuses, so the screen stops offering.
    final open = leg != null && leg.proofRequired && data!.status.isEditable;
    final sea = leg?.mode == TransportMode.sea;
    final state =
        leg != null &&
            leg.proofRequired &&
            leg.proofState != LegProofState.missing
        ? legProofStateStyle(l, leg.proofState)
        : null;

    return AppScaffold(
      topBar: AppTopBar(
        title: _file == null ? l.proofTitle : l.proofChecklistTitle,
        showTitle: open || !journey.hasValue || (leg?.proofRequired ?? false),
        subtitle: !open
            ? null
            : _file == null
            ? l.proofThreeThings
            : sea
            ? l.proofChecklistSea
            : l.proofChecklistFlight,
        showBack: true,
        middle: state == null
            ? null
            : StatusPill(
                label: state.label,
                tone: state.tone,
                icon: state.icon,
                compact: true,
              ),
      ),
      body: AsyncView<Journey>(
        value: journey,
        onRetry: () => ref.invalidate(journeyDetailProvider(widget.journeyId)),
        loading: () => const Padding(
          padding: EdgeInsets.all(AppSpace.gutter),
          child: SkeletonDetail(),
        ),
        data: (data) {
          if (leg == null) {
            return AppEmptyState(
              title: l.stateNotFoundTitle,
              body: l.stateNotFoundBody,
              icon: Icons.search_off_rounded,
            );
          }
          if (!leg.proofRequired) {
            return AppEmptyState(
              title: l.proofNoneTitle,
              body: l.proofDriveNotRequired,
              icon: Icons.directions_car_filled_rounded,
            );
          }
          return ListView(
            padding: open
                ? AppScrollPadding.pageWithFooter(context)
                : AppScrollPadding.page(context),
            children: [
              if (data.legs.length > 1) ...[
                Text(
                  l.proofLegLabel(
                    leg.position + 1,
                    legOriginLabel(leg),
                    legDestinationLabel(leg),
                  ),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpace.lg),
              ],
              if (!open) ...[
                InfoNotice(
                  message: l.proofErrorUploadClosed,
                  icon: Icons.lock_outline_rounded,
                ),
                const SizedBox(height: AppSpace.lg),
              ] else
                ..._capture(context, l, leg, byItself: data.autoPublish),
              if (leg.proofs.isNotEmpty && _file == null) ...[
                SectionHeader(title: l.proofExistingTitle),
                for (final proof in leg.proofs) ...[
                  _ProofCard(proof: proof),
                  const SizedBox(height: AppSpace.md),
                ],
              ],
            ],
          );
        },
      ),
      footer: !open
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_file == null)
                  AppButton(
                    label: l.proofTakePhoto,
                    icon: Icons.photo_camera_outlined,
                    onPressed: () => _pick(ImageSource.camera),
                  )
                else ...[
                  AppButton(
                    label: l.proofUpload,
                    isLoading: _busy,
                    onPressed: _upload,
                  ),
                  AppButton(
                    label: l.proofAnother,
                    variant: AppButtonVariant.tertiary,
                    onPressed: _busy ? null : () => _pick(ImageSource.camera),
                  ),
                ],
                AppButton(
                  label: l.photoFromLibrary,
                  variant: AppButtonVariant.tertiary,
                  onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                ),
              ],
            ),
    );
  }

  /// Before a photo: what it has to show. After: the photo itself, to be read
  /// once before it is sent.
  List<Widget> _capture(
    BuildContext context,
    L l,
    JourneyLeg leg, {
    required bool byItself,
  }) {
    final file = _file;
    final failure = _lastFailure;
    const gap = SizedBox(height: AppSpace.lg);
    return [
      if (_fileError != null) ...[
        InfoNotice(
          message: _fileError!,
          tone: StatusTone.bad,
          icon: Icons.error_outline_rounded,
        ),
        gap,
      ],
      if (file == null) ...[
        _SampleTicket(
          leg: leg,
          name: ref.watch(
            accountProvider.select((account) => account?.fullName ?? ''),
          ),
        ),
        gap,
        HintLine(
          text: switch ((leg.mode == TransportMode.sea, byItself)) {
            (true, true) => l.proofExplainerSeaAuto,
            (true, false) => l.proofExplainerSea,
            (false, true) => l.proofExplainerFlightAuto,
            (false, false) => l.proofExplainerFlight,
          },
        ),
        gap,
      ] else ...[
        // A failed attempt keeps the file. Retrying reuses the same
        // idempotency key, so a request that actually reached the server
        // before the connection died attaches to that proof instead of
        // creating a second one.
        if (failure != null) ...[
          InfoNotice(
            title: l.proofRetryTitle,
            message: [
              proofFailureCopy(context, failure) ??
                  l.proofErrorStorageUnavailable,
              l.proofRetryFileKept,
            ].join(' '),
            tone: failure.isRetryable ? StatusTone.waiting : StatusTone.bad,
            icon: Icons.refresh_rounded,
            actionLabel: failure.isRetryable ? l.proofRetry : null,
            onAction: failure.isRetryable && !_busy ? _upload : null,
          ),
          gap,
        ],
        ClipRRect(
          borderRadius: AppRadius.card,
          child: ColoredBox(
            color: context.colors.surfaceSunken,
            child: SizedBox(
              height: 260,
              child: Image.file(
                File(file.path),
                key: ValueKey(_idempotencyKey),
                fit: BoxFit.contain,
                cacheHeight: 1040,
                semanticLabel: l.proofPhotoLabel,
                errorBuilder: (context, _, _) => Center(
                  child: Icon(
                    Icons.image_outlined,
                    size: AppIconSize.large,
                    color: context.colors.textSecondary,
                    semanticLabel: l.proofPhotoLabel,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: AppSpace.md),
          Semantics(
            liveRegion: true,
            label: l.proofUploading,
            child: LinearProgressIndicator(
              value: _progress == 0 ? null : _progress,
            ),
          ),
        ],
        gap,
        AppSegmentedChoice<_ProofKind>(
          label: l.proofKindLabel,
          selected: _kind,
          enabled: !_busy,
          onSelect: (value) => setState(() => _kind = value),
          options: [
            AppChoice(value: _ProofKind.ticket, label: l.proofKindTicket),
            AppChoice(
              value: _ProofKind.boardingPass,
              label: l.proofKindBoardingPass,
            ),
            AppChoice(
              value: _ProofKind.bookingConfirmation,
              label: l.proofKindBookingConfirmation,
            ),
          ],
        ),
      ],
    ];
  }
}

/// A drawn ticket for this very trip, with the three things a photo has to
/// show numbered on it.
class _SampleTicket extends StatelessWidget {
  const _SampleTicket({required this.leg, required this.name});

  final JourneyLeg leg;
  final String name;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final sea = leg.mode == TransportMode.sea;
    final departs = leg.departAt;
    final day = departs == null
        ? ''
        : LocaleFormats.dayMonth(
            Localizations.localeOf(context),
            departs,
            zone: leg.originPlace?.timeZone,
          );
    String end(CanonicalPlace? place, String label) => place?.iataCode ?? label;

    final facts = [
      (l.proofShowsName, name),
      (
        sea ? l.proofShowsCrossing : l.proofShowsFlight,
        [day, leg.flightNumber].where((part) => part.isNotEmpty).join(' · '),
      ),
      (
        sea ? l.proofShowsPorts : l.proofShowsAirports,
        [
          end(leg.originPlace, legOriginLabel(leg)),
          end(leg.destinationPlace, legDestinationLabel(leg)),
        ].join(' – '),
      ),
    ];

    return MergeSemantics(
      child: CustomPaint(
        painter: _TicketPainter(
          fill: c.surface,
          edge: c.hairlineStrong,
          ink: c.textPrimary,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Row(
            children: [
              Expanded(
                flex: 7,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpace.md),
                  child: Column(
                    children: [
                      for (final (i, (label, value)) in facts.indexed) ...[
                        if (i > 0) const SizedBox(height: AppSpace.md),
                        Row(
                          children: [
                            CircleAvatar(
                              radius: AppSpace.md,
                              backgroundColor: c.brandInk,
                              foregroundColor: c.surface,
                              child: Text(
                                '${i + 1}',
                                textScaler: TextScaler.noScaling,
                                style: text.labelLarge?.copyWith(
                                  color: c.surface,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    label,
                                    style: text.bodySmall?.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                                  if (value.isNotEmpty)
                                    Text(
                                      value,
                                      style: text.titleSmall,
                                      // A Latin name keeps its full stop at
                                      // its end on an Arabic page.
                                      textDirection:
                                          Bidi.detectRtlDirectionality(value)
                                          ? TextDirection.rtl
                                          : TextDirection.ltr,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Spacer(flex: 3),
            ],
          ),
        ),
      ),
    );
  }
}

class _TicketPainter extends CustomPainter {
  const _TicketPainter({
    required this.fill,
    required this.edge,
    required this.ink,
    required this.rtl,
  });

  final Color fill;
  final Color edge;
  final Color ink;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final seam = size.width * 0.7;
    final outline = Path.combine(
      PathOperation.difference,
      Path()..addRRect(AppRadius.card.toRRect(Offset.zero & size)),
      Path()
        ..addOval(Rect.fromCircle(center: Offset(seam, 0), radius: 8))
        ..addOval(
          Rect.fromCircle(center: Offset(seam, size.height), radius: 8),
        ),
    );
    final line = Paint()
      ..color = edge
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    canvas
      ..drawPath(outline, Paint()..color = fill)
      ..drawPath(outline, line);
    for (var y = 14.0; y < size.height - 12; y += 8) {
      canvas.drawLine(Offset(seam, y), Offset(seam, y + 4), line);
    }
    final bars = Random(2);
    final bar = Paint()..color = ink;
    var y = AppSpace.xxl;
    while (y < size.height - AppSpace.xxl) {
      final height = 1.2 + bars.nextInt(3) * 1.1;
      canvas.drawRect(
        Rect.fromLTRB(size.width * 0.78, y, size.width * 0.93, y + height),
        bar,
      );
      y += height + 1.6 + bars.nextInt(2) * 1.4;
    }
  }

  @override
  bool shouldRepaint(_TicketPainter old) =>
      old.fill != fill || old.edge != edge || old.ink != ink || old.rtl != rtl;
}

class _ProofCard extends StatelessWidget {
  const _ProofCard({required this.proof});

  final JourneyLegProof proof;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final locale = Localizations.localeOf(context);

    final (label, tone, icon) = switch (proof.status) {
      ProofStatus.approved => (
        l.proofStatusApproved,
        StatusTone.good,
        Icons.check_circle_rounded,
      ),
      ProofStatus.pending => (
        l.proofStatusPending,
        StatusTone.waiting,
        Icons.hourglass_top_rounded,
      ),
      ProofStatus.rejected => (
        l.proofStatusRejected,
        StatusTone.bad,
        Icons.error_outline_rounded,
      ),
      ProofStatus.unknown => (
        l.proofStatusMissing,
        StatusTone.neutral,
        Icons.help_outline_rounded,
      ),
    };

    return AppCard(
      accent: tone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(switch (proof.kind) {
                  'ticket' => l.proofKindTicket,
                  'boarding_pass' => l.proofKindBoardingPass,
                  'booking_confirmation' => l.proofKindBookingConfirmation,
                  final other => other.replaceAll('_', ' '),
                }, style: Theme.of(context).textTheme.titleSmall),
              ),
              StatusPill(label: label, tone: tone, icon: icon, compact: true),
            ],
          ),
          if (proof.reviewedAt != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              LocaleFormats.dateTime(locale, proof.reviewedAt!),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textTertiary,
              ),
            ),
          ],
          // A rejection without its reason is an unfixable problem.
          if (proof.status == ProofStatus.rejected &&
              proof.rejectionReason != null &&
              proof.rejectionReason!.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              l.proofRejectedReason(proof.rejectionReason!),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
