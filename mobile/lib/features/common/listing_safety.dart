/// Report and block on a public profile, trip or request (A2).
///
/// The same three-dot menu serves a person's page and every listing detail:
/// it reports the listing with a reason, or blocks its owner after a
/// confirmation. A guest is asked for an account first. After a block every
/// public read that could have listed that person is dropped, and the detail
/// the action started from closes, because the person is gone from it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_state.dart';
import '../../app/discovery_state.dart';
import '../../core/api/api_exception.dart';
import '../../core/api/error_codes.dart';
import '../../data/repositories.dart';
import '../../design/components/feedback.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../domain/public_discovery.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';
import 'report_sheet.dart';

/// The reasoned failure copy the listing actions have for their refusals; the
/// shared failure copy for anything else.
String listingFailureMessage(BuildContext context, Object error) {
  final l = L.of(context);
  if (error is ApiException) {
    final designed = switch (error.code) {
      ApiErrorCode.ownContent => l.listingOwnContent,
      ApiErrorCode.listingNotFound => l.listingGone,
      ApiErrorCode.profileNotFound => l.discoveryProfileGone,
      _ => null,
    };
    if (designed != null) return designed;
  }
  return describeFailure(context, error).body;
}

/// How the app words each listing report reason.
String listingReportReasonLabel(L l, ListingReportReason reason) =>
    switch (reason) {
      ListingReportReason.spam => l.chatReportReasonSpam,
      ListingReportReason.harassment => l.chatReportReasonHarassment,
      ListingReportReason.scam => l.chatReportReasonScam,
      ListingReportReason.inappropriate => l.chatReportReasonInappropriate,
      ListingReportReason.prohibited => l.listingReportReasonProhibited,
      ListingReportReason.fake => l.listingReportReasonFake,
      ListingReportReason.other => l.chatReportReasonOther,
    };

String _listingReportTitle(L l, ListingKind kind) => switch (kind) {
  ListingKind.profile => l.listingReportProfileTitle,
  ListingKind.trip => l.listingReportTripTitle,
  ListingKind.request => l.listingReportRequestTitle,
};

/// The shared report sheet for a person or listing. Used by the listing menu
/// and by the delivery help sheet's unsafe-behaviour option, so one moderation
/// reason set and one confirmation serve both.
Future<void> showListingReportSheet(
  BuildContext context, {
  required ListingTarget target,
  required String name,
  required ListingSafetyRepository repository,
  VoidCallback? onBlocked,
}) async {
  final l = L.of(context);
  var blocked = false;
  final sent = await showAppSheet<bool>(
    context,
    builder: (sheetContext) {
      final sheetL = L.of(sheetContext);
      return ReportSheet<ListingReportReason>(
        title: _listingReportTitle(sheetL, target.kind),
        subtitle: sheetL.listingReportSubtitle,
        reasons: [
          for (final reason in ListingReportReason.values)
            ReportOption(
              value: reason,
              label: listingReportReasonLabel(sheetL, reason),
            ),
        ],
        canBlock: true,
        alsoBlockTitle: sheetL.chatReportAlsoBlock,
        alsoBlockDetail: sheetL.listingReportAlsoBlockDetail,
        failureMessage: listingFailureMessage,
        onSubmit: (reason, note, alsoBlock) async {
          await repository.report(
            target: target,
            reason: reason.code,
            note: note,
          );
          if (alsoBlock) {
            await repository.block(target);
            blocked = true;
          }
        },
      );
    },
  );
  if (!context.mounted) return;
  if (blocked) {
    AppSnack.success(context, l.chatBlockDone);
    onBlocked?.call();
  } else if (sent == true) {
    AppSnack.success(context, l.chatReportSent);
  }
}

/// Whether [journeyId] is one of the viewer's own trips. That content is never
/// reportable: the server refuses it too, but the menu must not offer it.
bool isOwnJourney(WidgetRef ref, int journeyId) =>
    ref.watch(myJourneysProvider).value?.any((j) => j.id == journeyId) ?? false;

/// Whether [requestId] is one of the viewer's own parcel requests.
bool isOwnRequest(WidgetRef ref, int requestId) =>
    ref.watch(myRequestsProvider).value?.any((r) => r.id == requestId) ?? false;

/// Whether [profileId] is the viewer's own public profile.
bool isOwnProfile(WidgetRef ref, String profileId) =>
    ref.watch(ownProfileProvider).value?.card.id == profileId;

enum _ListingAction { report, block }

/// The three-dot menu on someone else's profile, trip or request.
class ListingSafetyMenu extends ConsumerWidget {
  const ListingSafetyMenu({
    required this.target,
    required this.name,
    this.onBlocked,
    this.tone,
    super.key,
  });

  final ListingTarget target;

  /// The name in the block confirmation.
  final String name;

  /// Runs after a block, for a list the menu cannot see (Find Travelers).
  final VoidCallback? onBlocked;

  /// The colour of the dots, white on a photo.
  final Color? tone;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppIconButton(
    icon: Icons.more_vert_rounded,
    tone: tone,
    label: L.of(context).listingSafetyMenu,
    onPressed: () => _open(context, ref),
  );

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final l = L.of(context);
    final action = await showAppSheet<_ListingAction>(
      context,
      builder: (_) => AppChoiceSheet<_ListingAction>(
        title: l.listingSafetyMenu,
        selected: null,
        options: [
          AppSheetOption(
            value: _ListingAction.report,
            label: l.reviewsReportAction,
            icon: Icons.flag_outlined,
          ),
          AppSheetOption(
            value: _ListingAction.block,
            label: l.chatBlockAction,
            icon: Icons.block_rounded,
          ),
        ],
      ),
    );
    if (action == null || !context.mounted) return;
    if (!await ensureAccount(context, AccountReason.report) ||
        !context.mounted) {
      return;
    }
    switch (action) {
      case _ListingAction.report:
        await _report(context, ref);
      case _ListingAction.block:
        await _block(context, ref);
    }
  }

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    await showListingReportSheet(
      context,
      target: target,
      name: name,
      repository: ref.read(listingSafetyRepositoryProvider),
      onBlocked: () => _afterBlock(context, ref),
    );
  }

  Future<void> _block(BuildContext context, WidgetRef ref) async {
    final l = L.of(context);
    final named = name.trim();
    final confirmed = await confirmAction(
      context,
      title: named.isEmpty
          ? l.chatBlockConfirmTitle
          : l.listingBlockConfirmTitle(named),
      body: l.listingBlockConfirmBody,
      confirmLabel: l.chatBlockAction,
      isDestructive: true,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(listingSafetyRepositoryProvider).block(target);
    } on Object catch (error) {
      if (context.mounted) {
        AppSnack.failure(
          context,
          error,
          fallback: listingFailureMessage(context, error),
        );
      }
      return;
    }
    if (!context.mounted) return;
    AppSnack.success(context, l.chatBlockDone);
    _afterBlock(context, ref);
  }

  /// Drops every public read that may have listed the person just blocked,
  /// then closes the detail the action started from.
  void _afterBlock(BuildContext context, WidgetRef ref) {
    ref
      ..invalidate(previewTripsProvider)
      ..invalidate(previewRequestsProvider)
      ..invalidate(senderMatchesProvider)
      ..invalidate(travelerMatchesProvider)
      ..invalidate(tripFeedProvider)
      ..invalidate(requestFeedProvider)
      ..invalidate(peopleFeedProvider)
      ..invalidate(routeAlertsProvider)
      // Any person page still open behind the detail is the blocked person
      // (or another, which re-reads harmlessly); the server now says 404.
      ..invalidate(personProvider);
    onBlocked?.call();
    Navigator.of(context).maybePop();
  }
}
