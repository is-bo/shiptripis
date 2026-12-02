/// Rule P-E: a Dismiss or a Remove names the photo the member was looking at
/// (its `?version=`). If another device put a different photo up meanwhile the
/// server answers 409 `profile_photo_changed`: nothing is removed, and the
/// profile is read again to show what is there.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/domain/person_photo.dart';

import 'support/fake_api.dart';
import 'support/photo_cache.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

void main() {
  group('a write names the photo it saw', () {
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
