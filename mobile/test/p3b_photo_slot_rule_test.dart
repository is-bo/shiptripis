/// Rule P-E: a Dismiss or a Remove names the photo the member was looking at
/// (its `?version=`). If another device put a different photo up meanwhile the
/// server answers 409 `profile_photo_changed`: nothing is removed, and the
/// profile is read again to show what is there.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/profile_photo_state.dart';
import 'package:shiptrip/domain/person_photo.dart';

import 'support/fake_api.dart';
import 'support/photo_cache.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

void main() {
  group('a write names the photo it saw', () {
    testWidgets('the PUT carries the version of the shown photo', (
      tester,
    ) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse(200, photoActive('v8')));
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        photo: photoActive('v7'),
      );
      await rig.pump(tester);
      final l = rig.l(tester);

      await tester.tap(photoButton(l.profilePhotoChange));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.profilePhotoTake));
      await untilReached(tester, () => backend.to('PUT', _put).isNotEmpty);

      expect(backend.lastTo('PUT', _put)!.query, {'version': 'v7'});
      await untilReached(tester, () => rig.account.photo?.version == 'v8');
    });

    testWidgets('no version is sent when the member has no photo', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse(200, photoActive('v1')));
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.pump(tester);
      final l = rig.l(tester);

      await tester.tap(photoButton(l.profilePhotoTake));
      await untilReached(tester, () => backend.to('PUT', _put).isNotEmpty);

      expect(backend.lastTo('PUT', _put)!.query, isEmpty);
    });

    testWidgets(
      'a 409 shows the current photo with its message, keeps the pick, and '
      'the retry replaces what is shown',
      (tester) async {
        var shown = photoActive('v1');
        final backend = FakeBackend()
          ..handle(
            'PUT',
            _put,
            (_) => const FakeResponse(409, {
              'code': 'profile_photo_changed',
              'detail': 'The photo changed since it was shown.',
            }),
          );
        backend.handle(
          'GET',
          '/api/me',
          (_) => FakeResponse(200, meFixture(photo: shown)),
        );
        final rig = PhotoRig(
          backend,
          picker: pickerReturning(sourceFile()),
          photo: photoActive('v1'),
        );
        await rig.pump(tester);
        final l = rig.l(tester);
        final reads = backend.to('GET', '/api/me').length;
        // Another device replaced the photo while this member was picking.
        shown = photoActive('v2');

        await tester.tap(photoButton(l.profilePhotoChange));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.profilePhotoTake));
        await untilReached(
          tester,
          () => find.text(l.profilePhotoChanged).evaluate().isNotEmpty,
        );

        expect(
          rig.container.read(profilePhotoProvider).failure,
          ProfilePhotoFailure.photoChanged,
        );
        expect(
          rig.container.read(profilePhotoProvider).picked,
          isNotNull,
          reason: 'the prepared photo stays for a retry',
        );
        expect(
          find.byType(Image),
          findsOneWidget,
          reason: 'the preview still shows the pick',
        );
        expect(
          backend.to('GET', '/api/me').length,
          greaterThan(reads),
          reason: 'the account read again',
        );
        expect(rig.account.photo?.version, 'v2', reason: 'the current one');

        // The retry replaces the photo shown now, not the one first picked.
        shown = photoActive('v3');
        backend.on('PUT', _put, FakeResponse(200, photoActive('v3')));
        await tester.tap(find.text(l.actionRetry));
        await untilReached(tester, () => backend.to('PUT', _put).length == 2);

        expect(backend.lastTo('PUT', _put)!.query, {'version': 'v2'});
        await untilReached(tester, () => rig.account.photo?.version == 'v3');
        expect(find.text(l.profilePhotoChanged), findsNothing);
      },
    );
    testWidgets('the DELETE carries the version of the notice', (tester) async {
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204));
      final rig = PhotoRig(backend, photo: photoRemoved());
      await rig.pump(tester);
      final l = rig.l(tester);

      await tester.tap(find.text(l.profilePhotoDismiss));
      await tester.pumpAndSettle();

      expect(backend.lastTo('DELETE', _put)!.query, {'version': 'v0'});
    });

    testWidgets('the DELETE of a removal carries the version of the photo', (
      tester,
    ) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204));
      final rig = PhotoRig(backend, photo: photoActive('v7'));
      await rig.pump(tester);
      final l = rig.l(tester);

      await tester.tap(photoButton(l.profilePhotoRemove));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(l.profilePhotoRemove),
        ),
      );
      await tester.pumpAndSettle();

      expect(backend.lastTo('DELETE', _put)!.query, {'version': 'v7'});
    });

    testWidgets('a notice already replaced elsewhere is not dismissed: the '
        'profile is read again and nothing is said', (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final backend = FakeBackend()
        ..on(
          'DELETE',
          _put,
          const FakeResponse(409, {
            'detail': 'The photo changed since it was shown.',
            'code': 'profile_photo_changed',
          }),
        );
      final rig = PhotoRig(backend, photo: photoRemoved());
      await rig.pump(tester);
      final l = rig.l(tester);
      // Another device put a photo up.
      backend.on(
        'GET',
        '/api/me',
        FakeResponse(200, meFixture(photo: photoActive('v2'))),
      );

      await tester.tap(find.text(l.profilePhotoDismiss));
      await untilReached(tester, () => rig.account.photo?.version == 'v2');
      await tester.pumpAndSettle();

      expect(backend.to('DELETE', _put), hasLength(1));
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text(l.profilePhotoWassla), findsNothing);
      expect(rig.account.photo?.isActive, isTrue, reason: 'the new photo');
      expect(photoButton(l.profilePhotoRemove), findsOneWidget);
    });

    test('a removed photo without a version is no photo at all', () {
      // The server always names it; a body that does not is not trusted.
      expect(
        OwnPhoto.maybe(const {
          'state': 'removed',
          'url': null,
          'removed_at': '2026-11-24T10:00:00Z',
          'reason': 'Not a photo of you.',
        }),
        isNull,
        reason: 'nothing to name in a dismissal',
      );
    });
  });
}
