/// Refusing a parcel at pickup: refuse form (all reason wire values, note
/// required for Other, camera limits, separate photo retry, no-photo path),
/// post-refusal pages for traveler and sender with server amounts only,
/// ProblemsSection entry, AR 360x690 @1.3 + keyboard inset, and screenshots.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/money.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/problems.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/parcel_refusal.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/photo_cache.dart';
import 'support/ux_screenshots.dart';

const _phone = DeviceProfile(name: '360x690', size: Size(360, 690));
const _phoneLarge = DeviceProfile(
  name: '360x690 @1.3',
  size: Size(360, 690),
  textScale: 1.3,
);
const _en = Locale('en');
const _ar = Locale('ar');

Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Uint8List _refusalScenePng() => makePng(120, 120, (x, y) {
  if (y < 64) return 0xB9A58C;
  if (x >= 70 && x <= 106 && y >= 52 && y <= 104) return 0xC9573F;
  if (x >= 22 && x <= 74 && y >= 62 && y <= 102) {
    return x < 48 ? 0x3F76A0 : 0x2F5F86;
  }
  return 0x7A5A3E;
});

File _writeTempPhoto(Uint8List bytes, String name) {
  final dir = Directory.systemTemp.createTempSync('wassla-refuse-test');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return File('${dir.path}${Platform.pathSeparator}$name')
    ..writeAsBytesSync(bytes);
}

Map<String, dynamic> _dealJson({
  required bool sender,
  int? matchId = 77,
  bool openIssue = false,
}) {
  final senderId = sender ? 42 : 99;
  final travelerId = sender ? 99 : 42;
  return {
    'id': 7,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'delivery_request_id': 12,
    'journey_id': 501,
    'match_id': matchId,
    'status': 'pickup_ready',
    'activity_state': 'active',
    'is_legacy': false,
    'leg_allocations': <Object>[],
    'pickup_city': 'Paris',
    'delivery_city': 'Algiers',
    'counterparty': {
      'id': sender ? travelerId : senderId,
      'name': sender ? 'Amine' : 'Sofiane',
      'photo': null,
    },
    'parcel': {'title': 'Blue box', 'category': 'clothing', 'weight_kg': 0.5},
    'tracking_number': 'WSL-7K3M9QXD',
    'open_issue': openIssue,
    'funded_at': '2026-12-24T09:00:00Z',
    'pickup_confirmed_at': null,
    'delivery_confirmed_at': null,
    'handover': {
      'deal_status': 'pickup_ready',
      'pickup': {'exists': true, 'status': 'active', 'rotation': 1},
      'delivery': {'exists': false, 'status': null},
      'can_reveal_pickup_code': sender,
      'can_submit_pickup_code': !sender,
      'can_reveal_delivery_code': false,
      'can_submit_delivery_code': false,
      'traveler_can_view_delivery_code': false,
      'can_declare_difference': !sender,
      'can_answer_difference': false,
    },
  };
}

Map<String, dynamic> _problemsJson({
  required bool sender,
  List<String> reportableKinds = const ['pickup_refused'],
  Map<String, dynamic>? settlement,
  List<Map<String, dynamic>> results = const [],
}) => {
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'viewer_role': sender ? 'sender' : 'traveler',
  'no_show_kind': sender ? 'traveler_no_show' : 'sender_unavailable',
  'can_report_no_show': false,
  'no_show_reason': 'not_open',
  'no_show_available_at': null,
  'reportable_kinds': reportableKinds,
  'claimable_kinds': <String>[],
  'photo_kinds': const ['pickup_refused'],
  'refusal_settlement': settlement,
  'results': results,
};

Map<String, dynamic> _refusalRow({
  int id = 18,
  required bool reportedByMe,
  String reason = 'another_item',
  String note = '',
  bool hasPhoto = true,
}) => {
  'id': id,
  'kind': 'pickup_refused',
  'status': 'escalated',
  'reporter_role': 'traveler',
  'reported_by_me': reportedByMe,
  'stage': 'before_pickup',
  'refusal_reason': reason,
  'note': note,
  'has_photo': hasPhoto,
  'escalated': true,
  'created_at': '2026-12-24T15:54:00Z',
};

Map<String, dynamic> _quoteJson({
  required bool sender,
  bool allowed = true,
  int collected = 4800,
  int senderRefund = 3000,
  int travelerComp = 1000,
}) {
  final notRefunded = collected - senderRefund;
  return {
    'deal_id': 7,
    'actor_role': sender ? 'sender' : 'traveler',
    'allowed': allowed,
    'refusal_code': allowed ? '' : 'deal_not_cancellable',
    if (sender) ...{
      'collected_eur_cents': collected,
      'sender_refund_eur_cents': senderRefund,
      'not_refunded_eur_cents': notRefunded,
    } else
      'traveler_compensation_eur_cents': travelerComp,
    'is_moneyless': collected == 0,
    'is_full_refund': notRefunded == 0,
    'is_late': sender && notRefunded > 0,
  };
}

FakeBackend _backend({
  required bool sender,
  int? matchId = 77,
  bool openIssue = false,
  List<String> reportableKinds = const ['pickup_refused'],
  Map<String, dynamic>? settlement,
  List<Map<String, dynamic>> problemResults = const [],
  FakeResponse? quoteResponse,
}) => discoveryBackend()
  ..on(
    'GET',
    '/api/deals/7',
    FakeResponse(
      200,
      _dealJson(sender: sender, matchId: matchId, openIssue: openIssue),
    ),
  )
  ..on(
    'GET',
    '/api/deals/7/problems',
    FakeResponse(
      200,
      _problemsJson(
        sender: sender,
        reportableKinds: reportableKinds,
        settlement: settlement,
        results: problemResults,
      ),
    ),
  )
  ..on(
    'GET',
    '/api/deals/7/cancellation',
    quoteResponse ??
        FakeResponse(
          200,
          sender
              ? _quoteJson(sender: true)
              : _quoteJson(sender: false, senderRefund: 4800, travelerComp: 0),
        ),
  )
  ..on(
    'GET',
    '/api/deals/7/schedule-change',
    const FakeResponse(200, {'change': null}),
  );

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  FakeImagePicker? picker,
  Locale locale = _en,
  DeviceProfile device = _phone,
  double? keyboardInset,
  GlobalKey? captureBoundary,
}) async {
  final store = FakeTokenStore();
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      tokenStoreProvider.overrideWithValue(store),
      sessionCoreProvider.overrideWithValue(backend.session),
      fakeApiClient(backend),
      pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
      if (picker != null) imagePickerProvider.overrideWithValue(picker),
    ],
  );
  addTearDown(container.dispose);
  await launchPumped(tester, container);
  await pumpApp(
    tester,
    screen,
    container: container,
    locale: locale,
    device: device,
    keyboardInset: keyboardInset,
    routed: true,
    extraRoutes: discoveryMarkers(),
    captureBoundary: captureBoundary,
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  loadUxScreenshotFonts();

  group('2.1 refuse page', () {
    for (final reason in RefusalReason.values) {
      testWidgets('sends exact wire value for ${reason.wire}', (tester) async {
        final backend = _backend(sender: false)
          ..handle('POST', '/api/deals/7/problems', (req) {
            final row = _refusalRow(
              reportedByMe: true,
              reason: req.body['refusal_reason'] as String,
              note: req.body['note'] as String,
              hasPhoto: false,
            );
            return FakeResponse(201, {'problem': row, 'created': true});
          });

        await _pump(tester, const RefuseParcelScreen(dealId: 7), backend);
        final l = lookupL(_en);

        await tester.tap(
          find.widgetWithText(ChoiceChip, refusalReasonLabel(l, reason)),
        );
        await tester.pumpAndSettle();

        final submit = find.widgetWithText(AppButton, l.refuseParcelTitle);
        if (reason == RefusalReason.other) {
          expect(tester.widget<AppButton>(submit).onPressed, isNull);
          expect(find.text(l.refuseParcelOtherNeedsNote), findsOneWidget);
          await _scrollTo(tester, find.byType(TextFormField));
          await tester.enterText(find.byType(TextFormField), 'Broken seal');
          await tester.pumpAndSettle();
        }
        expect(tester.widget<AppButton>(submit).onPressed, isNotNull);
        // Without a photo, explains the compensation requirement.
        if (reason != RefusalReason.other) {
          await _scrollTo(tester, find.text(l.refuseParcelNoPhotoNote));
          expect(find.text(l.refuseParcelNoPhotoNote), findsOneWidget);
        }

        await tester.tap(submit);
        await tester.pumpAndSettle();

        final sent = backend.lastTo('POST', '/api/deals/7/problems')!;
        expect(sent.body['kind'], 'pickup_refused');
        expect(sent.body['refusal_reason'], reason.wire);
        expect(find.byType(ParcelRefusedScreen), findsOneWidget);
      });
    }

    testWidgets(
      'picks camera only (1600/85) and retries failed photo upload without re-posting report',
      (tester) async {
        final photoFile = _writeTempPhoto(_refusalScenePng(), 'refusal.png');
        final picker = FakeImagePicker(
          onPick: (_) async => XFile(photoFile.path, name: 'refusal.png'),
        );
        var uploadCalls = 0;
        final backend = _backend(sender: false)
          ..handle('POST', '/api/deals/7/problems', (req) {
            final row = _refusalRow(
              id: 18,
              reportedByMe: true,
              reason: req.body['refusal_reason'] as String,
              hasPhoto: false,
            );
            return FakeResponse(201, {'problem': row, 'created': true});
          })
          ..handle('POST', '/api/deals/7/problems/18/photo', (_) {
            uploadCalls++;
            if (uploadCalls == 1) {
              return const FakeResponse(503, {
                'code': 'problem_photo_unavailable',
                'detail': 'Try again',
              });
            }
            return FakeResponse(200, {
              'problem': _refusalRow(
                id: 18,
                reportedByMe: true,
                hasPhoto: true,
              ),
            });
          });

        await _pump(
          tester,
          const RefuseParcelScreen(dealId: 7),
          backend,
          picker: picker,
        );
        final l = lookupL(_en);

        await tester.tap(
          find.widgetWithText(ChoiceChip, l.refusalReasonForbidden),
        );
        await tester.pumpAndSettle();
        await _scrollTo(tester, find.text(l.takeDifferentTakePhoto));
        await tester.tap(find.text(l.takeDifferentTakePhoto));
        await _settleIo(tester);

        expect(picker.picks, [ImageSource.camera]);
        expect(picker.imageBounds, [(1600.0, 1600.0)]);
        expect(picker.imageQualities, [85]);

        await tester.tap(find.widgetWithText(AppButton, l.refuseParcelTitle));
        await _settleIo(tester);

        expect(backend.to('POST', '/api/deals/7/problems'), hasLength(1));
        expect(
          backend.to('POST', '/api/deals/7/problems/18/photo'),
          hasLength(1),
        );
        await _scrollTo(tester, find.text(l.problemPhotoPartial));
        expect(find.text(l.problemPhotoPartial), findsOneWidget);

        // Retry sends ONLY the photo, never a second report.
        await tester.tap(find.widgetWithText(AppButton, l.problemSendPhoto));
        await _settleIo(tester);

        expect(backend.to('POST', '/api/deals/7/problems'), hasLength(1));
        expect(
          backend.to('POST', '/api/deals/7/problems/18/photo'),
          hasLength(2),
        );
        expect(find.byType(ParcelRefusedScreen), findsOneWidget);
      },
    );
  });

  group('2.2 & 2.3 refused pages (traveler and sender)', () {
    testWidgets(
      'traveler sees compensation from refusal_settlement, never sender amounts, and quote-driven cancel copy',
      (tester) async {
        final backend = _backend(
          sender: false,
          settlement: const {'traveler_compensation_eur_cents': 1000},
          problemResults: [_refusalRow(reportedByMe: true, hasPhoto: true)],
        );

        await _pump(tester, const ParcelRefusedScreen(dealId: 7), backend);
        final l = lookupL(_en);

        expect(find.text(l.refusedTravelerTitle), findsOneWidget);
        expect(
          find.text(l.refusedTravelerBringsTitle('Sofiane')),
          findsOneWidget,
        );
        expect(find.text(l.refusedTravelerWasslaTitle), findsOneWidget);
        expect(find.textContaining('€10'), findsOneWidget);
        await _scrollTo(
          tester,
          find.text(l.refusedTravelerCancelFullRefund('Sofiane')),
        );
        expect(
          find.text(l.refusedTravelerCancelFullRefund('Sofiane')),
          findsOneWidget,
        );
        // Never any sender amounts on traveler's page.
        expect(find.text(l.refusedMoneyYouPaid), findsNothing);
        expect(find.text(l.refusedMoneyBackToYou), findsNothing);
        expect(find.byType(MoneyBreakdown), findsNothing);
        expect(
          find.widgetWithText(AppButton, l.refusedMessagePerson('Sofiane')),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(AppButton, l.refusedCancelDelivery),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'traveler omits Wassla card when compensation is zero/null and offers add-photo when no photo was sent',
      (tester) async {
        // Zero compensation with photo -> omit Wassla card.
        await _pump(
          tester,
          const ParcelRefusedScreen(dealId: 7),
          _backend(
            sender: false,
            matchId: null,
            settlement: const {'traveler_compensation_eur_cents': 0},
            problemResults: [_refusalRow(reportedByMe: true, hasPhoto: true)],
            quoteResponse: FakeResponse(
              200,
              _quoteJson(sender: false, allowed: false),
            ),
          ),
        );
        final l = lookupL(_en);
        expect(find.text(l.refusedTravelerWasslaTitle), findsNothing);
        // Message hidden without matchId; Cancel hidden when quote disallows.
        expect(
          find.widgetWithText(AppButton, l.refusedMessagePerson('Sofiane')),
          findsNothing,
        );
        expect(
          find.widgetWithText(AppButton, l.refusedCancelDelivery),
          findsNothing,
        );
        expect(find.text(l.cancelNotAllowedTitle), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());

        // No photo sent -> shows add-photo card.
        await _pump(
          tester,
          const ParcelRefusedScreen(dealId: 7),
          _backend(
            sender: false,
            settlement: const {'traveler_compensation_eur_cents': 1000},
            problemResults: [_refusalRow(reportedByMe: true, hasPhoto: false)],
          ),
        );
        expect(find.text(l.refusedTravelerNoPhotoTitle), findsOneWidget);
        expect(
          find.widgetWithText(AppButton, l.refusedAddPhotoAction),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'sender sees reason, bring parcel card, MoneyBreakdown of quote, and quote retry on error',
      (tester) async {
        var quoteCalls = 0;
        final backend =
            _backend(
              sender: true,
              problemResults: [
                _refusalRow(
                  reportedByMe: false,
                  reason: 'another_item',
                  hasPhoto: true,
                ),
              ],
            )..handle('GET', '/api/deals/7/cancellation', (_) {
              quoteCalls++;
              if (quoteCalls == 1) {
                return const FakeResponse(503, {'detail': 'Unavailable'});
              }
              return FakeResponse(200, _quoteJson(sender: true));
            });

        await _pump(tester, const ParcelRefusedScreen(dealId: 7), backend);
        final l = lookupL(_en);

        expect(find.text('Amine refused the parcel'), findsOneWidget);
        expect(
          find.text(l.refusedSenderSubtitleWithReason('another_item')),
          findsOneWidget,
        );
        expect(find.text(l.refusedSenderNoteFrom('Amine')), findsNothing);
        expect(find.text(l.refusedSenderBringTitle), findsOneWidget);
        await _scrollTo(tester, find.text(l.actionRetry));
        expect(find.text(l.actionRetry), findsOneWidget);

        // Retry loads the MoneyBreakdown with server figures.
        await tester.tap(find.text(l.actionRetry));
        await tester.pumpAndSettle();

        await _scrollTo(tester, find.byType(MoneyBreakdown));
        expect(find.byType(MoneyBreakdown), findsOneWidget);
        expect(find.text(l.refusedMoneyYouPaid), findsOneWidget);
        expect(find.text(l.moneyNotRefunded), findsOneWidget);
        expect(find.text(l.refusedMoneyBackToYou), findsOneWidget);
        expect(find.text('€48'), findsOneWidget);
        expect(find.text('€18'), findsOneWidget);
        expect(find.text('€30'), findsOneWidget);
        // No fee line and no traveler compensation shown to the sender.
        expect(find.text('€10'), findsNothing);
        expect(find.text('€8'), findsNothing);
        expect(find.textContaining('Wassla fee'), findsNothing);
        expect(find.textContaining('Amine gets'), findsNothing);
      },
    );

    test('every reason reads as its own sentence for the sender', () {
      for (final code in const ['en', 'fr', 'ar']) {
        final l = lookupL(Locale(code));
        final sentences = {
          for (final reason in RefusalReason.values)
            l.refusedSenderSubtitleWithReason(reason.wire),
        };
        expect(sentences, hasLength(RefusalReason.values.length), reason: code);
      }
    });

    testWidgets('sender reads the note of a refusal for another reason', (
      tester,
    ) async {
      await _pump(
        tester,
        const ParcelRefusedScreen(dealId: 7),
        _backend(
          sender: true,
          problemResults: [
            _refusalRow(
              reportedByMe: false,
              reason: 'other',
              note: 'The seal is broken',
              hasPhoto: true,
            ),
          ],
        ),
      );
      final l = lookupL(_en);
      expect(
        find.text(l.refusedSenderSubtitleWithReason('other')),
        findsOneWidget,
      );
      expect(find.text(l.refusedSenderNoteFrom('Amine')), findsOneWidget);
      expect(find.text('The seal is broken'), findsOneWidget);
    });

    testWidgets(
      'ProblemsSection shows "See what happens next" for both sender and traveler on live refusal',
      (tester) async {
        for (final isSender in const [true, false]) {
          final backend = _backend(
            sender: isSender,
            openIssue: true,
            problemResults: [
              _refusalRow(reportedByMe: !isSender, hasPhoto: true),
            ],
          );
          await _pump(tester, const DealScreen(dealId: 7), backend);
          final l = lookupL(_en);

          final seeNext = find.widgetWithText(
            AppButton,
            l.refusedSeeWhatHappensNext,
          );
          expect(seeNext, findsOneWidget);
          await tester.tap(seeNext);
          await tester.pumpAndSettle();
          expect(find.byType(ParcelRefusedScreen), findsOneWidget);

          await tester.pumpWidget(const SizedBox.shrink());
        }
      },
    );
  });

  group('AR 360x690 @1.3, keyboard inset & screenshots (EN + AR)', () {
    testWidgets(
      'renders every refusal screen without overflow and saves screenshots',
      (tester) async {
        final photoFile = _writeTempPhoto(
          _refusalScenePng(),
          'refuse_shot.png',
        );

        for (final locale in const [_en, _ar]) {
          final device = locale == _ar ? _phoneLarge : _phone;
          final suffix = locale.languageCode;

          // 2.1 Refuse form, keyboard closed and open
          for (final keyboard in const [0.0, 260.0]) {
            final boundary = GlobalKey();
            final picker = FakeImagePicker(
              onPick: (_) async =>
                  XFile(photoFile.path, name: 'refuse_shot.png'),
            );
            await _pump(
              tester,
              const RefuseParcelScreen(dealId: 7),
              _backend(sender: false),
              picker: picker,
              locale: locale,
              device: device,
              keyboardInset: keyboard,
              captureBoundary: boundary,
            );
            final l = lookupL(locale);
            await tester.tap(
              find.widgetWithText(ChoiceChip, l.refusalReasonAnotherItem),
            );
            await tester.pumpAndSettle();
            await _scrollTo(tester, find.text(l.takeDifferentTakePhoto));
            await tester.tap(find.text(l.takeDifferentTakePhoto));
            await _settleIo(tester);
            expect(tester.takeException(), isNull);
            if (keyboard > 0) await _scrollTo(tester, find.byType(TextField));
            await saveUxScreenshot(
              tester,
              boundary,
              'refuse-1-form${keyboard > 0 ? '-keyboard' : ''}-$suffix',
            );
            await tester.pumpWidget(const SizedBox.shrink());
          }

          // 2.2 Traveler refused outcome
          {
            final boundary = GlobalKey();
            await _pump(
              tester,
              const ParcelRefusedScreen(dealId: 7),
              _backend(
                sender: false,
                settlement: const {'traveler_compensation_eur_cents': 1000},
                problemResults: [
                  _refusalRow(reportedByMe: true, hasPhoto: true),
                ],
              ),
              locale: locale,
              device: device,
              captureBoundary: boundary,
            );
            expect(tester.takeException(), isNull);
            await saveUxScreenshot(
              tester,
              boundary,
              'refuse-2-traveler-$suffix',
            );
            await tester.pumpWidget(const SizedBox.shrink());
          }

          // 2.3 Sender refused outcome
          {
            final boundary = GlobalKey();
            await _pump(
              tester,
              const ParcelRefusedScreen(dealId: 7),
              _backend(
                sender: true,
                problemResults: [
                  _refusalRow(
                    reportedByMe: false,
                    reason: 'another_item',
                    hasPhoto: true,
                  ),
                ],
              ),
              locale: locale,
              device: device,
              captureBoundary: boundary,
            );
            expect(tester.takeException(), isNull);
            await saveUxScreenshot(tester, boundary, 'refuse-3-sender-$suffix');
            await tester.pumpWidget(const SizedBox.shrink());
          }
        }
      },
    );
  });
}
