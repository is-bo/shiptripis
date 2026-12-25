/// Taking a different parcel at pickup: choice sheet, declaration form,
/// "can't take this one", traveler waiting + live transitions, sender
/// confirmation, "Taken as different" record, next-step/attention, live
/// notification parse/destination, Arabic 360x690 @1.3 + keyboard inset, and
/// screenshots.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/app_state.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/design/components/codes.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/deal.dart';
import 'package:shiptrip/domain/notification.dart';
import 'package:shiptrip/features/common/next_step.dart';
import 'package:shiptrip/features/deals/deal_details_screen.dart';
import 'package:shiptrip/features/deals/deal_screen.dart';
import 'package:shiptrip/features/deals/parcel_refusal.dart';
import 'package:shiptrip/features/deals/pickup_difference.dart';
import 'package:shiptrip/features/deals/pickup_difference_parts.dart';
import 'package:shiptrip/features/deals/pickup_screen.dart';
import 'package:shiptrip/features/home/home_trip.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/parcel_catalogue_fixture.dart';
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

/// Lets real dart:io file reads (length, sniff header, MultipartFile.fromFile)
/// complete before pumping Flutter's fake clock.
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

/// Draws a simple cardboard box on a table (and optionally a red bag beside it)
/// so generated photos look like real parcel pictures in screenshots.
Uint8List _parcelScenePng({bool withBag = false}) => makePng(120, 120, (x, y) {
  if (y < 66) {
    // Wall
    if (x >= 26 && x <= 78 && y >= 48) return 0x4E83AE; // blue box top
    return withBag ? 0xB9A58C : 0xCFC6B8;
  }
  // Table
  if (withBag && x >= 72 && x <= 108 && y >= 54 && y <= 104) {
    return 0xC9573F; // red bag
  }
  if (x >= 24 && x <= 76 && y >= 62 && y <= 102) {
    return x < 50 ? 0x3F76A0 : 0x2F5F86; // blue box sides
  }
  return withBag ? 0x7A5A3E : 0x8C6B4C;
});

File _writeTempPhoto(Uint8List bytes, String name) {
  final dir = Directory.systemTemp.createTempSync('wassla-diff-test');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return File('${dir.path}${Platform.pathSeparator}$name')
    ..writeAsBytesSync(bytes);
}

Map<String, dynamic> _differenceJson({
  int id = 31,
  String status = 'waiting',
  bool packagingChanged = false,
  int? items = 2,
  int? postedItems = 1,
  String? weightKg = '1.20',
  String? postedWeightKg = '0.50',
  String? category,
  Map<String, dynamic>? categoryLabels,
  bool hasPhoto = true,
  String? createdAt = '2026-12-24T15:54:00Z',
  String? closedAt,
}) => {
  'id': id,
  'status': status,
  'packaging_changed': packagingChanged,
  'items': items,
  'posted_items': postedItems,
  'weight_kg': weightKg,
  'posted_weight_kg': postedWeightKg,
  'category': category,
  'category_labels': categoryLabels,
  'has_photo': hasPhoto,
  'created_at': createdAt,
  'closed_at': closedAt,
};

Map<String, dynamic> _dealJson({
  required bool sender,
  String status = 'pickup_ready',
  bool canRevealPickup = false,
  bool canSubmitPickup = false,
  bool canDeclareDifference = false,
  bool canAnswerDifference = false,
  Map<String, dynamic>? difference,
  String? pickupConfirmedAt,
  bool recipientRecorded = true,
  int? deliveryRequestId = 12,
  bool cancellable = true,
}) {
  final senderId = sender ? 42 : 99;
  final travelerId = sender ? 99 : 42;
  return {
    'id': 7,
    'sender_id': senderId,
    'traveler_id': travelerId,
    'delivery_request_id': deliveryRequestId,
    'journey_id': 501,
    'match_id': 77,
    'status': status,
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
    'parcel': {
      'title': 'Blue box',
      'category': 'clothing',
      'weight_kg': 0.5,
      'products': [
        {
          'category': 'clothing',
          'subcategory': 'clothes',
          'quantity': 1,
          'total_weight_kg': 0.5,
          'total_value_eur_cents': 5000,
          'category_labels': {
            'en': 'Clothing',
            'fr': 'Habillement',
            'ar': 'الملابس',
          },
          'subcategory_labels': {
            'en': 'Clothes',
            'fr': 'Vêtements',
            'ar': 'ملابس',
          },
        },
      ],
    },
    'tracking_number': 'WSL-7K3M9QXD',
    'open_issue': false,
    'funded_at': '2026-12-24T09:00:00Z',
    'pickup_confirmed_at': pickupConfirmedAt,
    'delivery_confirmed_at': null,
    'recipient': recipientRecorded
        ? (sender
              ? {
                  'full_name': 'Yamina',
                  'email': 'yamina@example.invalid',
                  'revision': 1,
                }
              : {'recorded': true})
        : null,
    'cancellation': {
      'allowed': cancellable,
      'mode': 'after_funding',
      'refusal_code': '',
    },
    'handover': {
      'deal_status': status,
      'pickup_confirmed_at': pickupConfirmedAt,
      'delivery_code_available_at': null,
      'delivery_confirmed_at': null,
      'in_delivery_code_buffer': false,
      'pickup': {
        'exists': pickupConfirmedAt == null,
        'status': pickupConfirmedAt == null ? 'active' : 'used',
        'rotation': 1,
      },
      'delivery': {'exists': false, 'status': null},
      'can_reveal_pickup_code': canRevealPickup,
      'can_submit_pickup_code': canSubmitPickup,
      'can_reveal_delivery_code': false,
      'can_submit_delivery_code': false,
      'traveler_can_view_delivery_code': false,
      'can_declare_difference': canDeclareDifference,
      'can_answer_difference': canAnswerDifference,
      'difference': difference,
    },
    'terms': {
      'currency': 'EUR',
      'is_legacy': false,
      if (!sender) ...{
        'traveler_reward_minor': 3000,
        'traveler_total_minor': 3000,
      } else ...{
        'sender_total_minor': 4800,
        'sender_total_with_boost_minor': 4800,
      },
    },
  };
}

Map<String, dynamic> _problemsJson({
  String role = 'traveler',
  List<String> kinds = const [],
  List<Map<String, dynamic>> results = const [],
}) => {
  'deal_id': 7,
  'tracking_number': 'WSL-7K3M9QXD',
  'viewer_role': role,
  'no_show_kind': role == 'sender' ? 'traveler_no_show' : 'sender_unavailable',
  'can_report_no_show': false,
  'no_show_reason': 'not_open',
  'no_show_available_at': null,
  'reportable_kinds': kinds,
  'claimable_kinds': <String>[],
  'photo_kinds': const ['pickup_refused'],
  'refusal_settlement': null,
  'results': results,
};

Map<String, dynamic> _requestJson() => {
  'id': 12,
  'sender_id': 99,
  'status': 'matched',
  'title': 'Blue box',
  'category': 'clothing',
  'weight_kg': 0.5,
  'item_photo_media_id': 88,
  'delivery_place': {
    'id': 502,
    'name': 'Algiers',
    'display_label': 'Algiers',
    'place_type': 'locality',
    'country_code': 'DZ',
  },
};

FakeBackend _backend(
  Map<String, dynamic> deal, {
  List<String> problemKinds = const [],
  List<Map<String, dynamic>> problemResults = const [],
  String problemRole = 'traveler',
}) => discoveryBackend()
  ..on('GET', '/api/deals/7', FakeResponse(200, deal))
  ..on(
    'GET',
    '/api/deals/7/problems',
    FakeResponse(
      200,
      _problemsJson(
        role: problemRole,
        kinds: problemKinds,
        results: problemResults,
      ),
    ),
  )
  ..on('GET', '/api/parcels/12', FakeResponse(200, _requestJson()))
  ..on(
    'GET',
    '/api/parcels/12/media/88/url',
    const FakeResponse(200, {'url': 'https://media.test/posted.png'}),
  )
  ..on(
    'GET',
    '/api/deals/7/handover/difference/31/photo',
    const FakeResponse(200, {
      'url': 'https://media.test/diff31.png',
      'expires_in': 300,
    }),
  )
  ..on(
    'GET',
    '/api/parcels/categories',
    FakeResponse(200, testParcelCategories),
  )
  ..on(
    'GET',
    '/api/deals/7/cancellation',
    const FakeResponse(200, {
      'deal_id': 7,
      'actor_role': 'traveler',
      'allowed': true,
      'refusal_code': '',
      'traveler_compensation_eur_cents': 0,
      'is_moneyless': false,
      'is_full_refund': true,
      'is_late': false,
    }),
  );

Future<ProviderContainer> _pumpWithPicker(
  WidgetTester tester,
  Widget screen,
  FakeBackend backend, {
  FakeImagePicker? picker,
  Locale locale = _en,
  DeviceProfile device = _phone,
  double? keyboardInset,
  GlobalKey? captureBoundary,
  bool settle = true,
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
  if (settle) await tester.pumpAndSettle();
  return container;
}

void main() {
  loadUxScreenshotFonts();

  late BaseCacheManager originalCache;
  setUp(() {
    originalCache = CachedNetworkImageProvider.defaultCacheManager;
    installPhotoCache(
      PhotoCacheBehavior.serve,
      bytes: _parcelScenePng(withBag: true),
    );
  });
  tearDown(() {
    CachedNetworkImageProvider.defaultCacheManager = originalCache;
  });

  group('1.1 choice sheet ("No, it\'s different")', () {
    testWidgets('shows both options when both are allowed', (tester) async {
      final backend = _backend(
        _dealJson(
          sender: false,
          canSubmitPickup: true,
          canDeclareDifference: true,
        ),
        problemKinds: const ['pickup_refused'],
      );
      await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await tester.tap(find.widgetWithText(AppButton, l.collectNo));
      await tester.pumpAndSettle();

      expect(find.text(l.differentParcelSheetTitle), findsOneWidget);
      expect(find.text(l.differentParcelTakeTitle), findsOneWidget);
      expect(
        find.text(l.differentParcelTakeSubtitle('Sofiane')),
        findsOneWidget,
      );
      expect(find.text(l.differentParcelRefuseTitle), findsOneWidget);
      expect(
        find.text(l.differentParcelRefuseSubtitle('Sofiane')),
        findsOneWidget,
      );
      expect(find.text(l.differentParcelWarning), findsOneWidget);
    });

    testWidgets('shows only "Take it anyway" when refusal is not reportable', (
      tester,
    ) async {
      final backend = _backend(
        _dealJson(
          sender: false,
          canSubmitPickup: true,
          canDeclareDifference: true,
        ),
        problemKinds: const [],
      );
      await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await tester.tap(find.widgetWithText(AppButton, l.collectNo));
      await tester.pumpAndSettle();

      expect(find.text(l.differentParcelTakeTitle), findsOneWidget);
      expect(find.text(l.differentParcelRefuseTitle), findsNothing);
    });

    testWidgets('shows only "Refuse it" when can_declare_difference is false', (
      tester,
    ) async {
      final backend = _backend(
        _dealJson(
          sender: false,
          canSubmitPickup: true,
          canDeclareDifference: false,
        ),
        problemKinds: const ['pickup_refused'],
      );
      await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await tester.tap(find.widgetWithText(AppButton, l.collectNo));
      await tester.pumpAndSettle();

      expect(find.text(l.differentParcelTakeTitle), findsNothing);
      expect(find.text(l.differentParcelRefuseTitle), findsOneWidget);
    });

    testWidgets('opens delivery help when neither option is allowed', (
      tester,
    ) async {
      final backend = _backend(
        _dealJson(
          sender: false,
          canSubmitPickup: true,
          canDeclareDifference: false,
        ),
        problemKinds: const [],
      );
      await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
      final l = lookupL(_en);

      await tester.tap(find.widgetWithText(AppButton, l.collectNo));
      await tester.pumpAndSettle();

      expect(find.text(l.deliveryHelpWhatHappened), findsOneWidget);
      expect(find.text(l.differentParcelSheetTitle), findsNothing);
    });
  });

  group('1.2 "What are you taking?" & 1.6 "You can\'t take this one"', () {
    testWidgets(
      'gates submit with missing hint, asks camera with 1600/85, sends exact multipart, guards double tap',
      (tester) async {
        final photoFile = _writeTempPhoto(
          _parcelScenePng(withBag: true),
          'new_parcel.png',
        );
        final picker = FakeImagePicker(
          onPick: (_) async => XFile(photoFile.path, name: 'new_parcel.png'),
        );
        final gate = Completer<void>();
        final backend =
            _backend(
              _dealJson(
                sender: false,
                canSubmitPickup: true,
                canDeclareDifference: true,
              ),
            )..handle('POST', '/api/deals/7/handover/difference', (req) async {
              await gate.future;
              return FakeResponse(201, {
                'difference': _differenceJson(
                  items: 2,
                  weightKg: '1.20',
                  packagingChanged: true,
                  category: 'phones',
                ),
              });
            });

        await _pumpWithPicker(
          tester,
          const TakeDifferentParcelScreen(dealId: 7),
          backend,
          picker: picker,
        );
        final l = lookupL(_en);

        // No chip preselected, button disabled with clear missing photo line.
        for (final chip in tester.widgetList<FilterChip>(
          find.byType(FilterChip),
        )) {
          expect(chip.selected, isFalse);
        }
        expect(find.text(l.takeDifferentMissingPhoto), findsOneWidget);
        final submitFinder = find.widgetWithText(
          AppButton,
          l.takeDifferentSubmit('Sofiane'),
        );
        expect(tester.widget<AppButton>(submitFinder).onPressed, isNull);

        // Take a photo: camera only, 1600x1600, quality 85.
        await tester.tap(find.text(l.takeDifferentTakePhoto));
        await _settleIo(tester);
        expect(picker.picks, [ImageSource.camera]);
        expect(picker.imageBounds, [(1600.0, 1600.0)]);
        expect(picker.imageQualities, [85]);

        // Now missing a chip.
        expect(find.text(l.takeDifferentMissingChange), findsOneWidget);

        // Select Packaging, Number of items, Weight, Another item.
        for (final label in [
          l.takeDifferentChipPackaging,
          l.takeDifferentChipItems,
          l.takeDifferentChipWeight,
          l.takeDifferentChipAnotherItem,
        ]) {
          final chip = find.widgetWithText(FilterChip, label);
          await _scrollTo(tester, chip);
          await tester.tap(chip);
          await tester.pumpAndSettle();
        }

        expect(find.text(l.takeDifferentMissingItems), findsOneWidget);

        // Fill items and weight.
        await _scrollTo(tester, find.byType(TextFormField).first);
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), '2');
        await tester.enterText(fields.at(1), '1.2');
        await tester.pumpAndSettle();

        expect(find.text(l.takeDifferentMissingCategory), findsOneWidget);

        // Pick category "Electronics · Phones".
        await _scrollTo(tester, find.text(l.takeDifferentCategoryPlaceholder));
        await tester.tap(find.text(l.takeDifferentCategoryPlaceholder));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Electronics · Phones'));
        await tester.pumpAndSettle();

        // Now missing agreement tick.
        expect(find.text(l.takeDifferentMissingAgree), findsOneWidget);
        await _scrollTo(tester, find.byType(AppCheckTile));
        await tester.tap(find.byType(AppCheckTile));
        await tester.pumpAndSettle();

        expect(tester.widget<AppButton>(submitFinder).onPressed, isNotNull);

        // Double tap sends once (both immediately and while in flight).
        final footerButton = find.byType(AppButton).last;
        await tester.tap(submitFinder);
        await tester.tap(footerButton);
        for (var i = 0; i < 25; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          if (backend
              .to('POST', '/api/deals/7/handover/difference')
              .isNotEmpty) {
            break;
          }
        }
        await tester.tap(footerButton);
        await tester.pump();
        expect(
          backend.to('POST', '/api/deals/7/handover/difference'),
          hasLength(1),
        );

        gate.complete();
        await _settleIo(tester);

        final sent = backend.lastTo(
          'POST',
          '/api/deals/7/handover/difference',
        )!;
        expect(sent.body['packaging'], 'true');
        expect(sent.body['items'], '2');
        expect(sent.body['weight_kg'], '1.20');
        expect(sent.body['category'], 'electronics');
        expect(sent.body['subcategory'], 'phones');
        expect(sent.body['agreed'], 'true');
        expect(sent.body['photo__filename'], 'new_parcel.png');
        expect(sent.body['photo__content_type'], 'image/png');
      },
    );

    testWidgets('typing and ticking never rebuild the page or its photos', (
      tester,
    ) async {
      final photoFile = _writeTempPhoto(_parcelScenePng(), 'smooth.png');
      await _pumpWithPicker(
        tester,
        const TakeDifferentParcelScreen(dealId: 7),
        _backend(_dealJson(sender: false, canDeclareDifference: true)),
        picker: FakeImagePicker(
          onPick: (_) async => XFile(photoFile.path, name: 'smooth.png'),
        ),
      );
      final l = lookupL(_en);
      await tester.tap(find.text(l.takeDifferentTakePhoto));
      await _settleIo(tester);
      await tester.tap(
        find.widgetWithText(FilterChip, l.takeDifferentChipItems),
      );
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byType(TextField).first);
      await tester.pumpAndSettle();

      final rebuilt = <Type>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add(element.widget.runtimeType);
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      tester.testTextInput.enterText('12');
      await tester.pump();
      await tester.tap(
        find.widgetWithText(FilterChip, l.takeDifferentChipPackaging),
      );
      await tester.pump();
      debugOnRebuildDirtyWidget = null;

      expect(rebuilt, contains(ListenableBuilder));
      expect(
        rebuilt.intersection({
          TakeDifferentParcelScreen,
          PostedPhotoTile,
          CameraPhotoTile,
          Image,
          CachedNetworkImage,
        }),
        isEmpty,
      );
    });

    testWidgets('after sending, pickup goes straight to waiting', (
      tester,
    ) async {
      final photoFile = _writeTempPhoto(_parcelScenePng(), 'sent.png');
      final reread = Completer<void>();
      var sent = false;
      final backend =
          _backend(
              _dealJson(sender: false),
              problemKinds: const ['pickup_refused'],
            )
            ..handle('GET', '/api/deals/7', (_) async {
              final answer = FakeResponse(
                200,
                _dealJson(
                  sender: false,
                  canSubmitPickup: !sent,
                  canDeclareDifference: true,
                  difference: sent ? _differenceJson() : null,
                ),
              );
              if (sent) await reread.future;
              return answer;
            })
            ..handle('POST', '/api/deals/7/handover/difference', (_) {
              sent = true;
              return FakeResponse(201, {'difference': _differenceJson()});
            });
      await _pumpWithPicker(
        tester,
        const PickupScreen(dealId: 7),
        backend,
        picker: FakeImagePicker(
          onPick: (_) async => XFile(photoFile.path, name: 'sent.png'),
        ),
      );
      final l = lookupL(_en);
      await tester.tap(find.widgetWithText(AppButton, l.collectNo));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.differentParcelTakeTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.takeDifferentTakePhoto));
      await _settleIo(tester);
      await tester.tap(
        find.widgetWithText(FilterChip, l.takeDifferentChipPackaging),
      );
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.byType(AppCheckTile));
      await tester.tap(find.byType(AppCheckTile));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(AppButton, l.takeDifferentSubmit('Sofiane')),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }

      // The delivery has not been read again yet.
      expect(reread.isCompleted, isFalse);
      expect(find.text(l.waitingForPerson('Sofiane')), findsOneWidget);
      expect(find.text(l.collectYes), findsNothing);

      reread.complete();
      await _settleIo(tester);
      expect(find.text(l.waitingForPerson('Sofiane')), findsOneWidget);
    });

    testWidgets('omits unchanged fields in multipart payload', (tester) async {
      final photoFile = _writeTempPhoto(
        _parcelScenePng(withBag: true),
        'wrap.png',
      );
      final picker = FakeImagePicker(
        onPick: (_) async => XFile(photoFile.path, name: 'wrap.png'),
      );
      final backend =
          _backend(
            _dealJson(
              sender: false,
              canSubmitPickup: true,
              canDeclareDifference: true,
            ),
          )..on(
            'POST',
            '/api/deals/7/handover/difference',
            FakeResponse(201, {
              'difference': _differenceJson(packagingChanged: true),
            }),
          );

      await _pumpWithPicker(
        tester,
        const TakeDifferentParcelScreen(dealId: 7),
        backend,
        picker: picker,
      );
      final l = lookupL(_en);

      await tester.tap(find.text(l.takeDifferentTakePhoto));
      await _settleIo(tester);
      await tester.tap(
        find.widgetWithText(FilterChip, l.takeDifferentChipPackaging),
      );
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.byType(AppCheckTile));
      await tester.tap(find.byType(AppCheckTile));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(AppButton, l.takeDifferentSubmit('Sofiane')),
      );
      await _settleIo(tester);

      final sent = backend.lastTo('POST', '/api/deals/7/handover/difference')!;
      expect(sent.body['packaging'], 'true');
      expect(sent.body['agreed'], 'true');
      expect(sent.body.containsKey('items'), isFalse);
      expect(sent.body.containsKey('weight_kg'), isFalse);
      expect(sent.body.containsKey('category'), isFalse);
      expect(sent.body.containsKey('subcategory'), isFalse);
    });

    for (final (reason, extra) in const [
      ('needs_approval', <String, dynamic>{}),
      ('category_unavailable', <String, dynamic>{}),
      ('too_heavy', <String, dynamic>{'max_weight_kg': '1.50'}),
    ]) {
      testWidgets('opens "You can\'t take this one" for reason=$reason', (
        tester,
      ) async {
        final photoFile = _writeTempPhoto(
          _parcelScenePng(withBag: true),
          'blocked.png',
        );
        final picker = FakeImagePicker(
          onPick: (_) async => XFile(photoFile.path, name: 'blocked.png'),
        );
        final backend =
            _backend(
              _dealJson(
                sender: false,
                canSubmitPickup: true,
                canDeclareDifference: true,
              ),
            )..on(
              'POST',
              '/api/deals/7/handover/difference',
              FakeResponse(409, {
                'code': 'pickup_difference_not_allowed',
                'detail': 'Not allowed',
                'reason': reason,
                ...extra,
              }),
            );

        await _pumpWithPicker(
          tester,
          const TakeDifferentParcelScreen(dealId: 7),
          backend,
          picker: picker,
        );
        final l = lookupL(_en);

        await tester.tap(find.text(l.takeDifferentTakePhoto));
        await _settleIo(tester);
        await tester.tap(
          find.widgetWithText(FilterChip, l.takeDifferentChipPackaging),
        );
        await tester.pumpAndSettle();
        await _scrollTo(tester, find.byType(AppCheckTile));
        await tester.tap(find.byType(AppCheckTile));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(AppButton, l.takeDifferentSubmit('Sofiane')),
        );
        await _settleIo(tester);

        expect(find.text(l.cannotTakeTitle), findsOneWidget);
        expect(find.text(l.cannotTakeRuleForbidden), findsOneWidget);
        expect(find.text(l.cannotTakeRuleApproval), findsOneWidget);
        expect(find.text(l.cannotTakeRuleWeight), findsOneWidget);
        final expectedSubtitle = switch (reason) {
          'needs_approval' => l.cannotTakeNeedsApproval('Sofiane'),
          'category_unavailable' => l.cannotTakeUnavailable('Sofiane'),
          'too_heavy' => l.cannotTakeTooHeavy('1.5 kg', 'Sofiane'),
          _ => '',
        };
        expect(find.text(expectedSubtitle), findsOneWidget);

        // "Refuse the parcel" navigates to RefuseParcelScreen.
        await tester.tap(
          find.widgetWithText(AppButton, l.cannotTakeRefuseAction),
        );
        await tester.pumpAndSettle();
        expect(find.byType(RefuseParcelScreen), findsOneWidget);
      });
    }

    testWidgets('retry after 503 keeps photo and typed values', (tester) async {
      final photoFile = _writeTempPhoto(
        _parcelScenePng(withBag: true),
        'retry.png',
      );
      final picker = FakeImagePicker(
        onPick: (_) async => XFile(photoFile.path, name: 'retry.png'),
      );
      var attempt = 0;
      final backend =
          _backend(
            _dealJson(
              sender: false,
              canSubmitPickup: true,
              canDeclareDifference: true,
            ),
          )..handle('POST', '/api/deals/7/handover/difference', (_) {
            attempt++;
            if (attempt == 1) {
              return const FakeResponse(503, {
                'code': 'problem_photo_unavailable',
                'detail': 'Storage unavailable',
              });
            }
            return FakeResponse(201, {'difference': _differenceJson()});
          });

      await _pumpWithPicker(
        tester,
        const TakeDifferentParcelScreen(dealId: 7),
        backend,
        picker: picker,
      );
      final l = lookupL(_en);

      await tester.tap(find.text(l.takeDifferentTakePhoto));
      await _settleIo(tester);
      await tester.tap(
        find.widgetWithText(FilterChip, l.takeDifferentChipItems),
      );
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.byType(TextFormField).first);
      await tester.enterText(find.byType(TextFormField).first, '3');
      await _scrollTo(tester, find.byType(AppCheckTile));
      await tester.tap(find.byType(AppCheckTile));
      await tester.pumpAndSettle();

      final submit = find.widgetWithText(
        AppButton,
        l.takeDifferentSubmit('Sofiane'),
      );
      await tester.tap(submit);
      await _settleIo(tester);

      await _scrollTo(tester, find.text(l.takeDifferentErrorPhotoUnavailable));
      expect(find.text(l.takeDifferentErrorPhotoUnavailable), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text(l.takeDifferentTakePhoto), findsNothing);

      // Retry succeeds with the same fields.
      await tester.tap(submit);
      await _settleIo(tester);
      expect(
        backend.to('POST', '/api/deals/7/handover/difference'),
        hasLength(2),
      );
      expect(
        backend
            .lastTo('POST', '/api/deals/7/handover/difference')!
            .body['items'],
        '3',
      );
    });
  });

  group('1.4 traveler waiting & transitions', () {
    testWidgets(
      'waiting -> confirmed opens code page directly and Back leaves pickup',
      (tester) async {
        var diffStatus = 'waiting';
        final backend = _backend(_dealJson(sender: false))
          ..handle(
            'GET',
            '/api/deals/7',
            (_) => FakeResponse(
              200,
              _dealJson(
                sender: false,
                canSubmitPickup: diffStatus != 'waiting',
                canDeclareDifference: true,
                difference: _differenceJson(status: diffStatus),
              ),
            ),
          );

        final container = await _pumpWithPicker(
          tester,
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PickupScreen(dealId: 7),
                  ),
                ),
                child: const Text('open-pickup'),
              ),
            ),
          ),
          backend,
        );
        await tester.tap(find.text('open-pickup'));
        await tester.pumpAndSettle();
        final l = lookupL(_en);

        expect(find.text(l.waitingForPerson('Sofiane')), findsOneWidget);
        expect(find.text(l.waitingCodeLockedNote('Sofiane')), findsOneWidget);
        // Traveler never sees sender's confirm buttons.
        expect(find.text(l.confirmDifferenceYes), findsNothing);
        expect(find.text(l.confirmDifferenceNo), findsNothing);

        // Live deal.updated arrives with status confirmed.
        diffStatus = 'confirmed';
        container.read(liveUpdatesProvider).bindAccount(42);
        container.read(liveUpdatesProvider).ingest({
          'type': 'deal.updated',
          'deal_id': 7,
        }, source: LiveEventSource.websocket);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();

        expect(find.byType(CodeEntryField), findsOneWidget);
        expect(find.text(l.collectYes), findsNothing);

        // Back leaves pickup completely rather than returning to comparison.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('open-pickup'), findsOneWidget);
      },
    );

    testWidgets('waiting -> declined returns to comparison with notice', (
      tester,
    ) async {
      var diffStatus = 'waiting';
      final backend = _backend(_dealJson(sender: false))
        ..handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _dealJson(
              sender: false,
              canSubmitPickup: diffStatus != 'waiting',
              canDeclareDifference: true,
              difference: _differenceJson(status: diffStatus),
            ),
          ),
        );

      final container = await _pumpWithPicker(
        tester,
        const PickupScreen(dealId: 7),
        backend,
      );
      final l = lookupL(_en);
      expect(find.text(l.waitingForPerson('Sofiane')), findsOneWidget);

      diffStatus = 'declined';
      container.invalidate(dealDetailProvider(7));
      await tester.pumpAndSettle();
      await settlePhotos(tester);

      expect(find.text(l.collectYes), findsOneWidget);
      await _scrollTo(tester, find.text(l.differenceDeclinedNotice('Sofiane')));
      expect(find.text(l.differenceDeclinedNotice('Sofiane')), findsOneWidget);
    });

    testWidgets('foreground resume re-reads the deal while waiting', (
      tester,
    ) async {
      final backend = _backend(
        _dealJson(
          sender: false,
          canDeclareDifference: true,
          difference: _differenceJson(status: 'waiting'),
        ),
      );
      await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
      await settlePhotos(tester);
      final before = backend.to('GET', '/api/deals/7').length;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(backend.to('GET', '/api/deals/7').length, greaterThan(before));
    });

    testWidgets(
      'Refuse it instead without live refusal opens RefuseParcelScreen without withdraw',
      (tester) async {
        final backend = _backend(
          _dealJson(
            sender: false,
            canDeclareDifference: true,
            difference: _differenceJson(status: 'waiting'),
          ),
          problemKinds: const ['pickup_refused'],
        );
        await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
        final l = lookupL(_en);

        await tester.tap(
          find.widgetWithText(AppButton, l.waitingRefuseInstead),
        );
        await tester.pumpAndSettle();

        expect(
          backend.to('POST', '/api/deals/7/handover/difference/31/withdraw'),
          isEmpty,
        );
        expect(find.byType(RefuseParcelScreen), findsOneWidget);
      },
    );

    testWidgets(
      'Refuse it instead WITH live refusal calls withdraw and opens ParcelRefusedScreen',
      (tester) async {
        final backend =
            _backend(
              _dealJson(
                sender: false,
                canDeclareDifference: true,
                difference: _differenceJson(status: 'waiting'),
              ),
              problemResults: const [
                {
                  'id': 91,
                  'kind': 'pickup_refused',
                  'status': 'escalated',
                  'reporter_role': 'traveler',
                  'reported_by_me': true,
                  'refusal_reason': 'another_item',
                  'note': '',
                  'has_photo': true,
                },
              ],
            )..on(
              'POST',
              '/api/deals/7/handover/difference/31/withdraw',
              FakeResponse(200, {
                'difference': _differenceJson(status: 'withdrawn'),
              }),
            );

        await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
        final l = lookupL(_en);

        await tester.tap(
          find.widgetWithText(AppButton, l.waitingRefuseInstead),
        );
        await tester.pumpAndSettle();

        expect(
          backend.to('POST', '/api/deals/7/handover/difference/31/withdraw'),
          hasLength(1),
        );
        expect(find.byType(ParcelRefusedScreen), findsOneWidget);
      },
    );
  });

  group('1.3 sender confirms different parcel', () {
    testWidgets(
      'Yes stays disabled until new photo loads, then answers confirm:true and reveals code',
      (tester) async {
        final cache = installPhotoCache(
          PhotoCacheBehavior.stall,
          bytes: _parcelScenePng(withBag: true),
        );
        var answered = false;
        final backend = _backend(_dealJson(sender: true), problemRole: 'sender')
          ..handle(
            'GET',
            '/api/deals/7',
            (_) => FakeResponse(
              200,
              _dealJson(
                sender: true,
                canAnswerDifference: !answered,
                canRevealPickup: answered,
                difference: _differenceJson(
                  status: answered ? 'confirmed' : 'waiting',
                ),
              ),
            ),
          )
          ..handle('POST', '/api/deals/7/handover/difference/31/answer', (req) {
            expect(req.body, {'confirm': true});
            answered = true;
            return FakeResponse(200, {
              'difference': _differenceJson(status: 'confirmed'),
            });
          })
          ..on(
            'GET',
            '/api/deals/7/handover/pickup-code',
            const FakeResponse(200, {
              'code': 'ABCD1234',
              'formatted': 'ABCD-1234',
              'kind': 'pickup',
              'available_at': null,
              'rotation': 1,
            }),
          );

        await _pumpWithPicker(
          tester,
          const PickupScreen(dealId: 7),
          backend,
          settle: false,
        );
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (cache.stalled.containsKey('https://media.test/diff31.png')) break;
        }
        final l = lookupL(_en);

        expect(find.text(l.confirmDifferenceTitle), findsOneWidget);
        // Sender never sees traveler's waiting or refusal-instead buttons.
        expect(find.text(l.waitingRefuseInstead), findsNothing);
        expect(find.text(l.collectYes), findsNothing);

        final yesButton = find.widgetWithText(
          AppButton,
          l.confirmDifferenceYes,
        );
        expect(tester.widget<AppButton>(yesButton).onPressed, isNull);

        // Fail the stalled photo load -> retry appears, Yes stays disabled.
        expect(cache.stalled, contains('https://media.test/diff31.png'));
        cache.stalled['https://media.test/diff31.png']!
          ..addError(const SocketException('offline'))
          ..close();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump();
        expect(find.text(l.actionRetry), findsOneWidget);
        expect(tester.widget<AppButton>(yesButton).onPressed, isNull);

        // Now allow photo to load and tap retry.
        installPhotoCache(
          PhotoCacheBehavior.serve,
          bytes: _parcelScenePng(withBag: true),
        );
        await tester.tap(find.text(l.actionRetry));
        await settlePhotos(tester);
        await tester.pumpAndSettle();

        expect(tester.widget<AppButton>(yesButton).onPressed, isNotNull);

        // Tap Yes -> answers confirm:true and reveals code.
        await tester.tap(yesButton);
        await tester.pumpAndSettle();

        expect(
          backend.to('POST', '/api/deals/7/handover/difference/31/answer'),
          hasLength(1),
        );
        expect(
          backend.to('GET', '/api/deals/7/handover/pickup-code'),
          hasLength(1),
        );
        expect(find.byType(CodeDisplay), findsOneWidget);
        expect(
          tester.widget<CodeDisplay>(find.byType(CodeDisplay)).formatted,
          'ABCD-1234',
        );
      },
    );

    testWidgets('No answers confirm:false and explains next steps', (
      tester,
    ) async {
      var declined = false;
      final backend = _backend(_dealJson(sender: true), problemRole: 'sender')
        ..handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _dealJson(
              sender: true,
              canAnswerDifference: !declined,
              canRevealPickup: declined,
              difference: _differenceJson(
                status: declined ? 'declined' : 'waiting',
              ),
            ),
          ),
        )
        ..handle('POST', '/api/deals/7/handover/difference/31/answer', (req) {
          expect(req.body, {'confirm': false});
          declined = true;
          return FakeResponse(200, {
            'difference': _differenceJson(status: 'declined'),
          });
        });

      await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
      await settlePhotos(tester);
      final l = lookupL(_en);

      await tester.tap(find.widgetWithText(AppButton, l.confirmDifferenceNo));
      await tester.pumpAndSettle();

      expect(
        find.text(l.confirmDifferenceDeclinedTitle('Amine')),
        findsOneWidget,
      );
      expect(find.text(l.confirmDifferenceDeclinedBody), findsOneWidget);
    });

    testWidgets('409 pickup_difference_closed refreshes and shows new state', (
      tester,
    ) async {
      var closed = false;
      final backend = _backend(_dealJson(sender: true), problemRole: 'sender')
        ..handle(
          'GET',
          '/api/deals/7',
          (_) => FakeResponse(
            200,
            _dealJson(
              sender: true,
              canAnswerDifference: !closed,
              canRevealPickup: closed,
              difference: closed ? null : _differenceJson(status: 'waiting'),
            ),
          ),
        )
        ..handle('POST', '/api/deals/7/handover/difference/31/answer', (_) {
          closed = true;
          return const FakeResponse(409, {
            'code': 'pickup_difference_closed',
            'detail': 'The traveler changed this.',
          });
        });

      await _pumpWithPicker(tester, const PickupScreen(dealId: 7), backend);
      await settlePhotos(tester);
      final l = lookupL(_en);

      await tester.tap(find.widgetWithText(AppButton, l.confirmDifferenceNo));
      await tester.pumpAndSettle();

      expect(find.text(l.pickupShowTo('Amine')), findsOneWidget);
    });
  });

  group('1.5 "Taken as different" row and page', () {
    testWidgets(
      'opens from deal details and shows changes, times, and photo gone',
      (tester) async {
        final backend =
            _backend(
              _dealJson(
                sender: true,
                status: 'picked_up',
                pickupConfirmedAt: '2026-12-24T15:57:00Z',
                difference: _differenceJson(
                  status: 'confirmed',
                  hasPhoto: false,
                  closedAt: '2026-12-24T15:56:00Z',
                ),
              ),
              problemRole: 'sender',
            )..on(
              'GET',
              '/api/deals/7/schedule-change',
              const FakeResponse(200, {'change': null}),
            );

        await _pumpWithPicker(
          tester,
          const DealDetailsScreen(dealId: 7),
          backend,
        );
        final l = lookupL(_en);

        await _scrollTo(tester, find.text(l.takenAsDifferentTitle));
        expect(find.text(l.takenAsDifferentTitle), findsOneWidget);
        await tester.tap(find.text(l.takenAsDifferentTitle));
        await tester.pumpAndSettle();

        expect(find.byType(TakenAsDifferentScreen), findsOneWidget);
        expect(find.text(l.photoNoLongerKept), findsOneWidget);
        expect(
          find.text(l.takenAsDifferentTravelerAgreed('Amine')),
          findsOneWidget,
        );
        expect(find.text(l.takenAsDifferentYouConfirmed), findsOneWidget);
        expect(find.text(l.takenAsDifferentPickupEntered), findsOneWidget);
        await _scrollTo(tester, find.text(l.takenAsDifferentStaffNote));
        expect(find.text(l.takenAsDifferentStaffNote), findsOneWidget);
        // Should not call difference photo URL when has_photo is false.
        expect(
          backend.to('GET', '/api/deals/7/handover/difference/31/photo'),
          isEmpty,
        );
      },
    );

    testWidgets('shows photo gone when server answers 410 media_expired', (
      tester,
    ) async {
      final backend =
          _backend(
            _dealJson(
              sender: false,
              status: 'picked_up',
              pickupConfirmedAt: '2026-12-24T15:57:00Z',
              difference: _differenceJson(
                status: 'confirmed',
                hasPhoto: true,
                closedAt: '2026-12-24T15:56:00Z',
              ),
            ),
          )..on(
            'GET',
            '/api/deals/7/handover/difference/31/photo',
            const FakeResponse(410, {
              'code': 'media_expired',
              'detail': 'This photo has expired.',
            }),
          );

      await _pumpWithPicker(
        tester,
        const TakenAsDifferentScreen(dealId: 7),
        backend,
      );
      final l = lookupL(_en);

      expect(find.text(l.photoNoLongerKept), findsOneWidget);
      expect(find.text(l.takenAsDifferentYouAgreed), findsOneWidget);
      expect(
        find.text(l.takenAsDifferentSenderConfirmed('Sofiane')),
        findsOneWidget,
      );
    });
  });

  group('next step, attention & notification', () {
    test(
      'next step for waiting difference (sender and traveler) and funded guard',
      () {
        final l = lookupL(_en);

        // Sender waiting to answer -> NextAction.checkNewPhoto, situation "{name} took a new photo".
        final senderDeal = Deal.fromJson({
          ..._dealJson(
            sender: true,
            status: 'funded',
            recipientRecorded: false,
            canAnswerDifference: true,
            difference: _differenceJson(status: 'waiting'),
          ),
          'attention': {
            'can_reveal_pickup_code': false,
            'can_submit_pickup_code': false,
            'can_declare_difference': false,
            'can_answer_difference': true,
            'can_rate': false,
          },
        });
        final senderStep = dealNextStep(senderDeal, 42);
        expect(senderStep.stage, DeliveryStage.toCollect);
        expect(senderStep.action, NextAction.checkNewPhoto);
        expect(
          nextActionLabel(l, senderStep.action!),
          l.nextActionCheckNewPhoto,
        );
        expect(
          dealSituation(l, senderDeal, senderStep),
          'Amine took a new photo',
        );

        // Traveler waiting -> stays toCollect with confirmCollection back to waiting page.
        final travelerDeal = Deal.fromJson({
          ..._dealJson(
            sender: false,
            status: 'funded',
            canDeclareDifference: true,
            difference: _differenceJson(status: 'waiting'),
          ),
          'attention': {
            'can_reveal_pickup_code': false,
            'can_submit_pickup_code': false,
            'can_declare_difference': true,
            'can_answer_difference': false,
            'can_rate': false,
          },
        });
        final travelerStep = dealNextStep(travelerDeal, 42);
        expect(travelerStep.stage, DeliveryStage.toCollect);
        expect(travelerStep.action, NextAction.confirmCollection);
      },
    );

    testWidgets('the delivery page leads the sender to the new photo', (
      tester,
    ) async {
      final l = lookupL(_en);
      for (final openIssue in [false, true]) {
        await _pumpWithPicker(
          tester,
          const DealScreen(dealId: 7),
          _backend({
            ..._dealJson(
              sender: true,
              canAnswerDifference: true,
              difference: _differenceJson(status: 'waiting'),
            ),
            'match_id': 55,
            'open_issue': openIssue,
          }, problemRole: 'sender'),
        );

        if (openIssue) {
          expect(
            find.widgetWithText(AppRow, l.nextActionCheckNewPhoto),
            findsOneWidget,
          );
          expect(find.text(l.nextActionShowPickupCode), findsNothing);
        } else {
          expect(find.text('Amine took a new photo'), findsOneWidget);
          final check = find.widgetWithText(
            AppButton,
            l.nextActionCheckNewPhoto,
          );
          expect(find.text(l.readyWithSender('Amine')), findsNothing);
          expect(
            tester.getTopLeft(check).dy,
            lessThan(
              tester
                  .getTopLeft(
                    find.widgetWithText(AppButton, l.chatWith('Amine')),
                  )
                  .dy,
            ),
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('the Home card tells the sender about the new photo', (
      tester,
    ) async {
      final l = lookupL(_en);
      final deal = _dealJson(
        sender: true,
        canAnswerDifference: true,
        difference: _differenceJson(status: 'waiting'),
      );
      await _pumpWithPicker(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: HomeParcelTrip(deal: Deal.fromJson(deal)),
          ),
        ),
        _backend(deal, problemRole: 'sender'),
      );

      expect(find.text('Amine took a new photo'), findsOneWidget);
      expect(find.text(l.homeAgreeATime), findsNothing);
    });

    test(
      'attentionProvider surfaces answerPickupDifference without falling into recipientRequired',
      () async {
        final backend = discoveryBackend()
          ..on(
            'GET',
            '/api/deals',
            FakeResponse(200, [
              {
                ..._dealJson(
                  sender: true,
                  status: 'funded',
                  recipientRecorded: false,
                  canAnswerDifference: true,
                ),
                'attention': {
                  'can_reveal_pickup_code': false,
                  'can_submit_pickup_code': false,
                  'can_declare_difference': false,
                  'can_answer_difference': true,
                  'can_rate': false,
                },
              },
            ]),
          );
        final container = discoveryContainer(backend);
        addTearDown(container.dispose);
        await launch(container);
        final sub = container.listen(attentionProvider, (_, _) {});
        addTearDown(sub.close);
        // Let the currentDealsProvider future settle.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final items = sub.read();
        expect(
          items.map((i) => i.reason),
          contains(AttentionReason.answerPickupDifference),
        );
        expect(
          items.map((i) => i.reason),
          isNot(contains(AttentionReason.recipientRequired)),
        );
      },
    );

    test(
      'handover.pickup_difference notification parse, destination, push & live resources',
      () {
        final n = AppNotification.fromJson({
          'id': 55,
          'channel': 'handover.pickup_difference',
          'payload': {'deal_id': 7, 'tracking_number': 'WSL-7K3M9QXD'},
        });
        expect(n.channel, NotificationChannel.pickupDifference);
        expect(n.destination, isA<OpenPickup>());
        expect((n.destination! as OpenPickup).dealId, 7);
        expect(
          pushLocation({
            'channel': 'handover.pickup_difference',
            'deal_id': '7',
          }),
          '/deals/7/pickup',
        );
        expect(
          resourcesForLiveEvent('handover.pickup_difference', {'deal_id': 7}),
          containsAll([const LiveResource.deals(), const LiveResource.deal(7)]),
        );
      },
    );
  });

  group('AR 360x690 @1.3, keyboard inset & screenshots (EN + AR)', () {
    testWidgets(
      'renders every pickup difference screen without overflow and saves screenshots',
      (tester) async {
        final photoFile = _writeTempPhoto(
          _parcelScenePng(withBag: true),
          'shot.png',
        );

        for (final locale in const [_en, _ar]) {
          final device = locale == _ar ? _phoneLarge : _phone;
          final suffix = locale.languageCode;

          // 1.1 Choice sheet
          {
            final boundary = GlobalKey();
            await _pumpWithPicker(
              tester,
              const PickupScreen(dealId: 7),
              _backend(
                _dealJson(
                  sender: false,
                  canSubmitPickup: true,
                  canDeclareDifference: true,
                ),
                problemKinds: const ['pickup_refused'],
              ),
              locale: locale,
              device: device,
              captureBoundary: boundary,
            );
            await settlePhotos(tester);
            await tester.tap(
              find.widgetWithText(AppButton, lookupL(locale).collectNo),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await saveUxScreenshot(tester, boundary, 'diff-1-sheet-$suffix');
            await tester.pumpWidget(const SizedBox.shrink());
          }

          // 1.2 Take different parcel, keyboard closed and open
          for (final keyboard in const [0.0, 260.0]) {
            final boundary = GlobalKey();
            final picker = FakeImagePicker(
              onPick: (_) async => XFile(photoFile.path, name: 'shot.png'),
            );
            await _pumpWithPicker(
              tester,
              const TakeDifferentParcelScreen(dealId: 7),
              _backend(
                _dealJson(
                  sender: false,
                  canSubmitPickup: true,
                  canDeclareDifference: true,
                ),
              ),
              picker: picker,
              locale: locale,
              device: device,
              keyboardInset: keyboard,
              captureBoundary: boundary,
            );
            await settlePhotos(tester);
            final l = lookupL(locale);
            await _scrollTo(tester, find.text(l.takeDifferentTakePhoto));
            await tester.tap(find.text(l.takeDifferentTakePhoto));
            await _settleIo(tester);
            await _scrollTo(
              tester,
              find.widgetWithText(FilterChip, l.takeDifferentChipItems),
            );
            await tester.tap(
              find.widgetWithText(FilterChip, l.takeDifferentChipItems),
            );
            await _scrollTo(
              tester,
              find.widgetWithText(FilterChip, l.takeDifferentChipWeight),
            );
            await tester.tap(
              find.widgetWithText(FilterChip, l.takeDifferentChipWeight),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            if (keyboard > 0) {
              await _scrollTo(tester, find.byType(TextField).last);
            }
            await saveUxScreenshot(
              tester,
              boundary,
              'diff-2-take${keyboard > 0 ? '-keyboard' : ''}-$suffix',
            );
            await tester.pumpWidget(const SizedBox.shrink());
          }

          // 1.3 Sender confirms
          {
            final boundary = GlobalKey();
            await _pumpWithPicker(
              tester,
              const PickupScreen(dealId: 7),
              _backend(
                _dealJson(
                  sender: true,
                  canAnswerDifference: true,
                  difference: _differenceJson(status: 'waiting'),
                ),
                problemRole: 'sender',
              ),
              locale: locale,
              device: device,
              captureBoundary: boundary,
            );
            await settlePhotos(tester);
            expect(tester.takeException(), isNull);
            await saveUxScreenshot(tester, boundary, 'diff-3-confirm-$suffix');
            await tester.pumpWidget(const SizedBox.shrink());
          }

          // 1.4 Traveler waiting
          {
            final boundary = GlobalKey();
            await _pumpWithPicker(
              tester,
              const PickupScreen(dealId: 7),
              _backend(
                _dealJson(
                  sender: false,
                  canDeclareDifference: true,
                  difference: _differenceJson(status: 'waiting'),
                ),
              ),
              locale: locale,
              device: device,
              captureBoundary: boundary,
            );
            await settlePhotos(tester);
            expect(tester.takeException(), isNull);
            await saveUxScreenshot(tester, boundary, 'diff-4-waiting-$suffix');
            await tester.pumpWidget(const SizedBox.shrink());
          }

          // 1.5 Taken as different
          {
            final boundary = GlobalKey();
            await _pumpWithPicker(
              tester,
              const TakenAsDifferentScreen(dealId: 7),
              _backend(
                _dealJson(
                  sender: true,
                  status: 'picked_up',
                  pickupConfirmedAt: '2026-12-24T15:57:00Z',
                  difference: _differenceJson(
                    status: 'confirmed',
                    closedAt: '2026-12-24T15:56:00Z',
                  ),
                ),
                problemRole: 'sender',
              ),
              locale: locale,
              device: device,
              captureBoundary: boundary,
            );
            await settlePhotos(tester);
            expect(tester.takeException(), isNull);
            await saveUxScreenshot(tester, boundary, 'diff-5-taken-$suffix');
            await tester.pumpWidget(const SizedBox.shrink());
          }

          // 1.6 Cannot take this one
          {
            final boundary = GlobalKey();
            await _pumpWithPicker(
              tester,
              const CannotTakeParcelScreen(dealId: 7, reason: 'needs_approval'),
              _backend(_dealJson(sender: false, canDeclareDifference: true)),
              locale: locale,
              device: device,
              captureBoundary: boundary,
            );
            expect(tester.takeException(), isNull);
            await saveUxScreenshot(tester, boundary, 'diff-6-cannot-$suffix');
            await tester.pumpWidget(const SizedBox.shrink());
          }
        }
      },
    );
  });
}
