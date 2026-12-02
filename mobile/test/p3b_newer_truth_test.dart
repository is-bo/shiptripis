/// Rule P-G: a newer truth wins. The member's own photo is shown from the one
/// read of `/api/me` (rule R9): a write makes it read again, and an older
/// answer never replaces a newer one, whatever it carries.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/discovery_state.dart';
import 'package:shiptrip/app/profile_photo_state.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/session_core.dart';

import 'support/fake_api.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

Map<String, dynamic> _ownProfile(Map<String, dynamic>? photo) => {
  ...ownProfileFixture(state: 'visible', discoverable: true),
  'card': profileCardFixture(id: 'me', name: 'Amina', photo: photo),
};

/// A phone whose stored account has [fullName] and [photo], as a launch would
/// find it.
void _store(
  PhotoRig rig,
  FakeBackend backend, {
  String fullName = 'Amina Bouzid',
  Map<String, dynamic>? photo,
}) {
  backend.session = coreFor(
    backend,
    storage: MemoryStorage({
      SessionCore.recordKey: signedInRecord(
        account: {
          ...meFixture(photo: photo),
          'full_name': fullName,
        },
      ),
    }),
  );
}

void main() {
  // ---------------------------------------------------------------------------
  group('the member\'s own public profile', () {
    testWidgets('does not put the old photo back after a removal', (
      tester,
    ) async {
      final held = await realCompleter<FakeResponse>(tester);
      Map<String, dynamic>? shown = photoFixture('v1');
      final backend = FakeBackend()
        ..emptyDiscovery()
        ..handle(
          'GET',
          '/api/discovery/profile/me',
          (_) => FakeResponse(200, _ownProfile(shown)),
        )
        // The write's answer is held back, and carries the photo as it was.
        ..handle('PUT', '/api/discovery/profile/me', (_) => held.future)
        ..handle('DELETE', _put, (_) {
          shown = null;
          return const FakeResponse(204);
        });
      final rig = PhotoRig(backend, photo: photoActive());
      await rig.start(tester);

      final after = await tester.runAsync(() async {
        final keep = rig.container.listen(ownProfileProvider, (_, _) {});
        addTearDown(keep.close);
        await rig.container.read(ownProfileProvider.future);
        final write = rig.container
            .read(ownProfileProvider.notifier)
            .setDiscoverable(true);
        await untilTrue(
          () => backend.to('PUT', '/api/discovery/profile/me').isNotEmpty,
        );
        await removeOwnPhoto(rig.container);
        held.complete(FakeResponse(200, _ownProfile(photoFixture('v1'))));
        // The removal rebuilt the read; the older write's answer has nowhere
        // to land.
        try {
          await write;
        } on Object {
          // A provider rebuilt while its write was in flight drops it.
        }
        return rig.container.read(ownProfileProvider.future);
      });

      expect(after!.card.person.photo, isNull);
    });

    testWidgets(
      'with no photo change meanwhile, its answer is used as it was',
      (tester) async {
        final backend = FakeBackend()
          ..emptyDiscovery()
          ..on(
            'PUT',
            '/api/discovery/profile/me',
            FakeResponse(200, _ownProfile(photoFixture('v1'))),
          );
        final rig = PhotoRig(backend);
        await rig.start(tester);

        final reads = backend.to('GET', '/api/discovery/profile/me').length;
        await tester.runAsync(() async {
          final keep = rig.container.listen(ownProfileProvider, (_, _) {});
          addTearDown(keep.close);
          await rig.container.read(ownProfileProvider.future);
          await rig.container
              .read(ownProfileProvider.notifier)
              .setDiscoverable(true);
        });

        expect(
          backend.to('GET', '/api/discovery/profile/me').length,
          reads + 1,
          reason: 'one read to open it; the write\'s answer needs no second',
        );
      },
    );
  });

  // ---------------------------------------------------------------------------
  group('the launch confirmation', () {
    testWidgets('does not overwrite a photo changed while it was in flight', (
      tester,
    ) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse(200, photoActive('v2')));
      var reads = 0;
      backend.handle('GET', '/api/me', (_) {
        // The launch's read is held; the read the photo write makes answers
        // with the photo as it is now.
        return ++reads == 1
            ? held.future
            : FakeResponse(200, {
                ...meFixture(photo: photoActive('v2')),
                'full_name': 'Amina Bouzid',
              });
      });
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      _store(rig, backend, fullName: 'Amina (saved)');
      // Not restored: the launch is the test, and its /api/me is held.
      await rig.start(tester, restore: false);

      await tester.runAsync(() async {
        // The app enters on the snapshot while /api/me is still being asked.
        await untilTrue(() => rig.container.read(accountProvider) != null);
        expect(rig.account.fullName, 'Amina (saved)');
        expect(await pickPhoto(rig.container, ImageSource.gallery), isTrue);
        await untilTrue(() => rig.account.photo?.version == 'v2');
        // The confirmation lands last, and says there is no photo.
        held.complete(
          FakeResponse(200, {
            ...meFixture(photo: null),
            'full_name': 'Amina (saved)',
          }),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });

      expect(rig.account.photo?.version, 'v2', reason: 'the newer photo stays');
      expect(
        rig.account.fullName,
        'Amina Bouzid',
        reason: 'the older read is dropped whole, not just its photo',
      );
    });

    testWidgets('with no photo change meanwhile, the server\'s photo is used', (
      tester,
    ) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..handle('GET', '/api/me', (_) => held.future);
      final rig = PhotoRig(backend);
      await rig.start(tester, restore: false);

      await tester.runAsync(() async {
        await untilTrue(() => rig.container.read(accountProvider) != null);
        held.complete(FakeResponse(200, meFixture(photo: photoActive('v7'))));
        await untilTrue(() => rig.account.photo != null);
      });

      expect(rig.account.photo?.version, 'v7');
    });
  });

  // ---------------------------------------------------------------------------
  group('the launch confirmation after a failed photo write', () {
    testWidgets('still carries the server\'s photo and removal notice', (
      tester,
    ) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..handle('GET', '/api/me', (_) => held.future)
        ..on('PUT', _put, const FakeResponse(500, {'code': 'server_error'}));
      final rig = PhotoRig(backend);
      _store(rig, backend, fullName: 'Amina (saved)');
      await rig.start(tester, restore: false);
      final file = sourceFile();
      Object? failure;

      await tester.runAsync(() async {
        await untilTrue(() => rig.container.read(accountProvider) != null);
        expect(rig.account.photo, isNull, reason: 'the snapshot has no photo');
        try {
          await rig.container
              .read(authRepositoryProvider)
              .uploadPhoto(
                filePath: file,
                fileName: 'photo.jpg',
                contentType: 'image/jpeg',
              );
        } on ApiException catch (error) {
          failure = error;
        }
        // The confirmation lands after the failed write: the server has a photo.
        held.complete(
          FakeResponse(200, {
            ...meFixture(photo: photoActive('v7')),
            'full_name': 'Amina Bouzid',
          }),
        );
        await untilTrue(() => rig.account.fullName == 'Amina Bouzid');
      });

      expect(failure, isA<ApiException>());
      expect(
        rig.account.photo?.version,
        'v7',
        reason: 'a write that failed changed nothing, so it decides nothing',
      );
    });

    testWidgets(
      'a removal notice from the server survives a failed write too',
      (tester) async {
        final held = await realCompleter<FakeResponse>(tester);
        final backend = FakeBackend()
          ..handle('GET', '/api/me', (_) => held.future)
          ..on(
            'DELETE',
            _put,
            const FakeResponse(500, {'code': 'server_error'}),
          );
        final rig = PhotoRig(backend);
        await rig.start(tester, restore: false);

        await tester.runAsync(() async {
          await untilTrue(() => rig.container.read(accountProvider) != null);
          try {
            await rig.container
                .read(authRepositoryProvider)
                .removePhoto(shownVersion: 'v1');
          } on ApiException {
            // The server refused.
          }
          held.complete(
            FakeResponse(
              200,
              meFixture(photo: photoRemoved(reason: 'Not a face')),
            ),
          );
          await untilTrue(() => rig.account.photo != null);
        });

        expect(rig.account.photo?.isRemoved, isTrue);
      },
    );
  });

  // ---------------------------------------------------------------------------
  // Rule R9: the one read of `/api/me` owns the photo shown. A read that began
  // before a photo write and answers after it is older truth: it is dropped,
  // whole, and never puts the old photo back.
  group('a read that answers after a photo write', () {
    /// A signed-in phone showing [photo], with `/api/me` answered by [answer]:
    /// the launch confirmation first, then each read the test causes.
    Future<PhotoRig> started(
      WidgetTester tester,
      FakeBackend backend,
      Map<String, dynamic> photo,
      FakeHandler answer, {
      ProfilePhotoPicker? picker,
    }) async {
      final rig = PhotoRig(backend, picker: picker);
      _store(rig, backend, photo: photo);
      backend.handle('GET', '/api/me', answer);
      await rig.start(tester, restore: false);
      await tester.runAsync(() async {
        await untilTrue(() => rig.account.photo?.version == photo['version']);
        // The launch confirmation read; the test's reads follow it.
        await untilTrue(() => backend.to('GET', '/api/me').isNotEmpty);
      });
      return rig;
    }

    testWidgets('a refresh begun before a completed PUT does not put the old '
        'photo back', (tester) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse(200, photoActive('v2')));
      var reads = 0;
      final rig = await started(
        tester,
        backend,
        photoActive('v1'),
        (_) => switch (++reads) {
          1 => FakeResponse(200, meFixture(photo: photoActive('v1'))),
          2 => held.future,
          _ => FakeResponse(200, meFixture(photo: photoActive('v2'))),
        },
        picker: pickerReturning(sourceFile()),
      );

      await tester.runAsync(() async {
        final older = rig.container
            .read(sessionProvider.notifier)
            .refreshAccount();
        await untilTrue(() => reads == 2);
        expect(await pickPhoto(rig.container, ImageSource.gallery), isTrue);
        await untilTrue(() => rig.account.photo?.version == 'v2');
        // The older answer arrives last: it says v1.
        held.complete(FakeResponse(200, meFixture(photo: photoActive('v1'))));
        await older;
      });

      expect(rig.account.photo?.version, 'v2');
    });

    testWidgets('a refresh begun before a completed DELETE does not put the '
        'old photo back', (tester) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204));
      var reads = 0;
      final rig = await started(
        tester,
        backend,
        photoActive('v1'),
        (_) => switch (++reads) {
          1 => FakeResponse(200, meFixture(photo: photoActive('v1'))),
          2 => held.future,
          _ => FakeResponse(200, meFixture()),
        },
      );

      await tester.runAsync(() async {
        final older = rig.container
            .read(sessionProvider.notifier)
            .refreshAccount();
        await untilTrue(() => reads == 2);
        final removal = await removeOwnPhoto(rig.container);
        expect(removal.isDone, isTrue);
        await untilTrue(() => rig.account.photo == null);
        held.complete(FakeResponse(200, meFixture(photo: photoActive('v1'))));
        await older;
      });

      expect(rig.account.photo, isNull);
    });

    testWidgets('a late read answered after the write is dropped whole, name '
        'and all', (tester) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204));
      var reads = 0;
      final rig = await started(
        tester,
        backend,
        photoActive('v1'),
        (_) => switch (++reads) {
          1 => FakeResponse(200, meFixture(photo: photoActive('v1'))),
          2 => held.future,
          _ => FakeResponse(200, {...meFixture(), 'full_name': 'Amina (new)'}),
        },
      );

      await tester.runAsync(() async {
        final older = rig.container
            .read(sessionProvider.notifier)
            .refreshAccount();
        await untilTrue(() => reads == 2);
        await removeOwnPhoto(rig.container);
        await untilTrue(() => rig.account.fullName == 'Amina (new)');
        held.complete(
          FakeResponse(200, {
            ...meFixture(photo: photoActive('v1')),
            'full_name': 'Amina (late)',
          }),
        );
        await older;
      });

      expect(rig.account.photo, isNull, reason: 'the old photo is not back');
      expect(
        rig.account.fullName,
        'Amina (new)',
        reason: 'the older read is dropped whole, not just its photo',
      );
    });

    testWidgets('a refresh begun after the write is believed', (tester) async {
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204));
      var reads = 0;
      final rig = await started(
        tester,
        backend,
        photoActive('v1'),
        (_) => ++reads == 1
            ? FakeResponse(200, meFixture(photo: photoActive('v1')))
            : FakeResponse(200, meFixture(photo: photoActive('v3'))),
      );

      await tester.runAsync(() async {
        await removeOwnPhoto(rig.container);
        await rig.container.read(sessionProvider.notifier).refreshAccount();
        await untilTrue(() => rig.account.photo?.version == 'v3');
      });

      expect(rig.account.photo?.version, 'v3');
    });

    testWidgets('a 409 makes the owner read again, and an older read that '
        'answers after it is dropped', (tester) async {
      final older = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..handle(
          'PUT',
          _put,
          (_) => const FakeResponse(409, {
            'code': 'profile_photo_changed',
            'detail': 'The photo changed since it was shown.',
          }),
        );
      var reads = 0;
      final rig = await started(tester, backend, photoActive('v1'), (_) {
        final read = ++reads;
        if (read == 1) {
          return FakeResponse(200, meFixture(photo: photoActive('v1')));
        }
        if (read == 2) return older.future;
        return FakeResponse(200, meFixture(photo: photoActive('v2')));
      }, picker: pickerReturning(sourceFile()));

      await tester.runAsync(() async {
        final olderRead = rig.container
            .read(sessionProvider.notifier)
            .refreshAccount();
        await untilTrue(() => reads == 2);
        // Another device changed it: the upload is refused.
        expect(
          await pickPhoto(
            rig.container,
            ImageSource.gallery,
            shownVersion: 'v1',
          ),
          isFalse,
        );
        await untilTrue(() => rig.account.photo?.version == 'v2');
        // The older read lands last and says v1.
        older.complete(FakeResponse(200, meFixture(photo: photoActive('v1'))));
        await olderRead;
      });

      expect(rig.account.photo?.version, 'v2');
    });

    testWidgets('a kept own-profile preview shows the new photo after a 409', (
      tester,
    ) async {
      var shown = photoActive('v1');
      final backend = FakeBackend()
        ..emptyDiscovery()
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
        '/api/discovery/profile/me',
        (_) => FakeResponse(200, _ownProfile(shown)),
      );
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        photo: photoActive('v1'),
      );
      await rig.start(tester);

      await tester.runAsync(() async {
        // Listened to on real time: a provider first listened to in the test's
        // fake-async zone would never answer an await made here.
        final keep = rig.container.listen(ownProfileProvider, (_, _) {});
        addTearDown(keep.close);
        final before = await rig.container.read(ownProfileProvider.future);
        expect(before.card.person.photo?.version, 'v1');
        // Another device replaced the photo while this member was picking.
        shown = photoActive('v2');
        expect(
          await pickPhoto(
            rig.container,
            ImageSource.gallery,
            shownVersion: 'v1',
          ),
          isFalse,
        );
        final after = await rig.container.read(ownProfileProvider.future);
        expect(after.card.person.photo?.version, 'v2');
      });
    });
  });
}
