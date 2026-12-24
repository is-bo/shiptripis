import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/core/live/live_updates.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/features/kyc/kyc_screen.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/photo_rig.dart';

const _inbox = '/api/notifications';
final _l = lookupL(const Locale('en'));

const _paymentTitle = 'Payment confirmed';
const _chatTitle = 'Amina sent you a message';

Map<String, dynamic> _row(int id, String channel) => {
  'id': id,
  'channel': channel,
  'title': switch (channel) {
    'payment.captured' => _paymentTitle,
    'chat.message.new' => _chatTitle,
    _ => 'Notice $id',
  },
  'about': '',
  'next_step': '',
  'payload': {'deal_id': 7, 'match_id': 9},
};

final _first = FakeResponse(200, {
  'count': 31,
  'next': '?page=2',
  'results': [
    for (var id = 1; id < 30; id++) _row(id, 'offer.created'),
    _row(30, 'payment.captured'),
  ],
});

final _last = FakeResponse(200, {
  'count': 31,
  'results': [_row(30, 'payment.captured'), _row(31, 'chat.message.new')],
});

class _MissingFile extends XFile {
  _MissingFile() : super('gone.jpg');

  @override
  Future<int> length() async =>
      throw const FileSystemException('Missing photo');
}

void main() {
  for (final history in [false, true]) {
    final bucket = history ? 'history' : 'active';
    testWidgets(
      '$bucket keeps page one, retries page two and deduplicates rows',
      (tester) async {
        var attempts = 0;
        final backend = discoveryBackend()
          ..handle('GET', _inbox, (r) {
            if (r.query['page'] == null) return _first;
            return ++attempts == 1 ? const FakeResponse(503) : _last;
          });
        await pumpDiscovery(
          tester,
          NotificationsScreen(history: history),
          backend,
        );
        await tester.scrollUntilVisible(find.byType(InlineFailure), 360);
        await tester.pumpAndSettle();
        expect(find.text(_paymentTitle), findsOneWidget);
        expect(attempts, 1);
        final retry = find.text(_l.actionRetry);
        await tester.ensureVisible(retry);
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(find.byType(InlineFailure), findsNothing);
        expect(find.text(_paymentTitle), findsOneWidget);
        expect(find.text(_chatTitle), findsOneWidget);
        final requests = backend.to('GET', _inbox);
        expect(requests.map((r) => r.query['bucket']), everyElement(bucket));
        expect(requests.map((r) => r.query['page']), [null, 2, 2]);
      },
    );
  }

  testWidgets('a live update cancels paging and starts again at page one', (
    tester,
  ) async {
    final second = Completer<FakeResponse>();
    var reads = 0;
    final backend = discoveryBackend()
      ..handle('GET', _inbox, (r) {
        if (r.query['page'] == 2) return second.future;
        if (++reads == 1) return _first;
        return FakeResponse(200, {
          'count': 1,
          'results': [_row(7, 'payment.captured'), _row(7, 'payment.captured')],
        });
      });
    final scope = await pumpDiscovery(
      tester,
      const NotificationsScreen(),
      backend,
    );
    await tester.scrollUntilVisible(find.text(_paymentTitle), 360);
    await tester.pump();
    final pending = backend.to('GET', _inbox).last;
    expect(pending.query['page'], 2);
    scope.read(liveUpdatesProvider)
      ..bindAccount(42)
      ..reconcileScope([const LiveResource.notifications()]);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(pending.cancelled, isTrue);
    second.complete(_last);
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text(_paymentTitle), findsOneWidget);
    expect(find.text(_chatTitle), findsNothing);
  });

  testWidgets(
    'a missing ID photo leaves the previously selected photo in place',
    (tester) async {
      final backend = FakeBackend()
        ..on(
          'GET',
          '/api/me',
          FakeResponse(200, {
            ...meFixture(),
            'kyc_status': 'unverified',
            'is_kyc_verified': false,
          }),
        );
      final picker = FakeImagePicker(
        onPick: (_) async => XFile.fromData(Uint8List(2), path: 'front.jpg'),
      );
      final rig = PhotoRig(backend, imagePicker: picker);
      await rig.start(tester);
      await pumpApp(tester, const KycScreen(), container: rig.container);
      await tester.pumpAndSettle();

      final front = find.byKey(const ValueKey('kyc-front'));
      final done = find.descendant(
        of: front,
        matching: find.text(_l.kycSlotDone),
      );
      await tester.tap(find.text(_l.photoFromLibrary));
      await tester.pumpAndSettle();
      expect(done, findsOneWidget);
      expect(picker.imageBounds.single, (2560.0, 2560.0));

      // Taking the front again with a photo that went missing.
      picker.onPick = (_) async => _MissingFile();
      await tester.tap(front);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_l.kycTakeFront));
      await tester.pumpAndSettle();
      expect(find.text(_l.profilePhotoUnreadable), findsOneWidget);
      // The first photo still counts: two are left, not three.
      expect(find.text(_l.kycPhotosLeft(2)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    },
  );
}
