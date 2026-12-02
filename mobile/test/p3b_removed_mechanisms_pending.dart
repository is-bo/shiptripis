/// P3B tests of mechanisms that no longer exist, moved here unchanged.
///
/// The photo feature was brought onto the S1 session core (commit a23f207):
/// `MemberScope`, `beginAction`, `photoWrites`, the token store's identity
/// generation, the account-change listener inside the photo controller and
/// `Account.withPhoto` are gone. Each test below exercised one of them; it is
/// kept verbatim so the lead can decide whether its scenario belongs to a
/// current file (as the same scenario through the real member boundary) or is
/// already covered by S1's tests.
///
/// The file has no `_test` suffix, so it never runs, and it is not expected to
/// compile while the mechanisms it names stay removed.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/discovery_state.dart';
import 'package:shiptrip/app/profile_photo_state.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/domain/account.dart';

import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/photo_cache.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

void main() {
  // ---------------------------------------------------------------------------
  // From p3b_photo_state_test.dart, group 7 ("a late /api/me read never
  // overwrites a newer photo"): these call `SessionController.uploadPhoto` and
  // `.removePhoto`, the photoWrites mechanism that no longer exists. Rule R9
  // replaced it: the account's one read of /api/me owns the photo shown.
  // ---------------------------------------------------------------------------
  group('7. a late /api/me read never overwrites a newer photo', () {
    /// A signed-in session showing photo v1, whose next `/api/me` read is held
    /// back by the returned gate (and will answer with the photo as it was).
    Future<(PhotoRig, FakeBackend, Completer<FakeResponse>)> rigWithGate(
      WidgetTester tester,
    ) async {
      // Made on real time: a completer born in a test's fake-async zone is
      // completed from the zone that scheduled it, and so never from outside.
      final gate = (await tester.runAsync(
        () async => Completer<FakeResponse>(),
      ))!;
      final backend = FakeBackend();
      final rig = PhotoRig(backend, photo: photoActive('v1'));
      await rig.start(tester);
      backend.handle('GET', '/api/me', (_) => gate.future);
      return (rig, backend, gate);
    }

    // From p3b_photo_state_test.dart, "a refresh begun before a completed PUT".
    testWidgets('a refresh begun before a completed PUT', (tester) async {
      final (rig, backend, gate) = await rigWithGate(tester);
      backend.on('PUT', _put, FakeResponse(200, photoActive('v2')));
      final file = sourceFile();

      await tester.runAsync(() async {
        final session = rig.container.read(sessionProvider.notifier);
        final refresh = session.refreshAccount();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await session.uploadPhoto(
          filePath: file,
          fileName: 'photo.jpg',
          contentType: 'image/jpeg',
          scope: rig.container.read(sessionProvider.notifier).beginAction()!,
        );
        // The older answer arrives last: it says v1.
        gate.complete(FakeResponse(200, meFixture(photo: photoActive('v1'))));
        await refresh;
      });

      expect(rig.account.photo?.version, 'v2');
    });

    // From p3b_photo_state_test.dart, "a refresh begun before a completed
    // DELETE".
    testWidgets('a refresh begun before a completed DELETE', (tester) async {
      final (rig, backend, gate) = await rigWithGate(tester);
      backend.on('DELETE', _put, const FakeResponse(204));

      await tester.runAsync(() async {
        final session = rig.container.read(sessionProvider.notifier);
        final refresh = session.refreshAccount();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await session.removePhoto(
          scope: rig.container.read(sessionProvider.notifier).beginAction()!,
          shownVersion: 'v1',
        );
        gate.complete(FakeResponse(200, meFixture(photo: photoActive('v1'))));
        await refresh;
      });

      expect(rig.account.photo, isNull);
    });

    // From p3b_photo_state_test.dart, "the rest of a late read still applies".
    testWidgets('the rest of a late read still applies', (tester) async {
      final (rig, backend, gate) = await rigWithGate(tester);
      backend.on('DELETE', _put, const FakeResponse(204));

      await tester.runAsync(() async {
        final session = rig.container.read(sessionProvider.notifier);
        final refresh = session.refreshAccount();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await session.removePhoto(
          scope: rig.container.read(sessionProvider.notifier).beginAction()!,
          shownVersion: 'v1',
        );
        gate.complete(
          FakeResponse(200, {
            ...meFixture(photo: photoActive('v1')),
            'full_name': 'Amina B.',
          }),
        );
        await refresh;
      });

      expect(
        rig.account.fullName,
        'Amina B.',
        reason: 'only the photo is kept',
      );
      expect(rig.account.photo, isNull);
    });

    // From p3b_photo_state_test.dart, "a refresh begun after the write is
    // believed".
    testWidgets('a refresh begun after the write is believed', (tester) async {
      final (rig, backend, gate) = await rigWithGate(tester);
      backend.on('DELETE', _put, const FakeResponse(204));
      gate.complete(FakeResponse(200, meFixture(photo: photoActive('v3'))));

      await tester.runAsync(() async {
        final session = rig.container.read(sessionProvider.notifier);
        await session.removePhoto(
          scope: rig.container.read(sessionProvider.notifier).beginAction()!,
          shownVersion: 'v1',
        );
        await session.refreshAccount();
      });

      expect(rig.account.photo?.version, 'v3');
    });
  });

  // ---------------------------------------------------------------------------
  // From p3b_photo_state_test.dart, group 8 ("the upload outlives its
  // widget"): the controller reset on an account change, which was its own
  // listener. On the session core the member boundary disposes the whole
  // container at the end of the sign-in (rule S-4).
  // ---------------------------------------------------------------------------
  // From p3b_photo_state_test.dart, "signing in as someone else starts from
  // nothing".
  testWidgets('signing in as someone else starts from nothing', (tester) async {
    final backend = FakeBackend()
      ..on(
        'PUT',
        _put,
        const FakeResponse(503, {'code': 'profile_photo_storage_unavailable'}),
      );
    final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
    await rig.start(tester);
    await tester.runAsync(() => pickPhoto(rig.container, ImageSource.gallery));
    expect(rig.container.read(profilePhotoProvider).picked, isNotNull);

    // The member signs out (another may sign in on this phone).
    await tester.runAsync(
      () => rig.container.read(sessionProvider.notifier).signOut(),
    );

    expect(rig.container.read(profilePhotoProvider).picked, isNull);
    expect(rig.container.read(profilePhotoProvider).failure, isNull);
  });

  // ---------------------------------------------------------------------------
  // From contract_test.dart, "/api/me carries the own photo, or null; the
  // snapshot holds none": the last assertion tested `Account.withPhoto`, which
  // existed only for the controller's photoWrites merge (rule R9 replaced it).
  // The rest of that test still runs in contract_test.dart.
  // ---------------------------------------------------------------------------
  // From contract_test.dart, "/api/me carries the own photo, or null; the
  // snapshot holds none": its last assertion, on `Account.withPhoto`.
  test('the account with a replaced photo, through Account.withPhoto', () {
    const me = {
      'id': 1,
      'email': 'a@example.com',
      'full_name': 'Amina Bouzid',
      'role': 'both',
    };
    final withPhoto = Account.fromJson({
      ...me,
      'photo': {
        'state': 'active',
        'url': 'https://media.test/p.jpg?sig=1',
        'version': 'v1',
        'removed_at': null,
        'reason': null,
      },
    });
    expect(withPhoto.withPhoto(null).photo, isNull);
  });
}
