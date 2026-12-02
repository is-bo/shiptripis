/// Rule P-F: one photo command at a time. A second tap is refused before it
/// does anything, and only the press that owns the state ever starts it over.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/profile_photo_state.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/features/profile/profile_photo_section.dart';

import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

ProfilePhotoController _photo(PhotoRig rig) =>
    rig.container.read(profilePhotoProvider.notifier);

void main() {
  // ---------------------------------------------------------------------------
  group('a second tap is refused before it does anything', () {
    testWidgets(
      'a second tap cannot reserve the picker, and the first keeps its marker',
      (tester) async {
        final picks = FakePendingPickStore();
        final picker = FakeImagePicker();
        final backend = FakeBackend()
          ..on('PUT', _put, FakeResponse(200, photoActive()));
        final rig = PhotoRig(
          backend,
          pendingPicks: picks,
          imagePicker: picker,
          preparer: preparerWriting(jpegBytes),
        );
        await rig.start(tester);

        await tester.runAsync(() async {
          final open = Completer<XFile?>();
          picker.onPick = (_) => open.future;
          final first = pickPhoto(rig.container, ImageSource.gallery);
          // The same press arriving twice, before anything has been awaited.
          final second = pickPhoto(rig.container, ImageSource.camera);
          expect(await second, isFalse);

          await untilTrue(() => picker.picks.isNotEmpty);
          expect(picker.picks, [ImageSource.gallery], reason: 'opened once');
          expect(
            picks.marker,
            startsWith('profilePhoto:'),
            reason: 'the second tap did not clear the first one\'s marker',
          );
          expect(rig.container.read(profilePhotoProvider).picking, isTrue);

          open.complete(XFile(sourceFile()));
          expect(await first, isTrue);
        });

        expect(picks.marker, isNull);
        expect(picker.picks, [ImageSource.gallery]);
        expect(backend.to('PUT', _put), hasLength(1));
      },
    );

    testWidgets('while the picker is open the avatar is not pressable', (
      tester,
    ) async {
      final picker = FakeImagePicker();
      final rig = PhotoRig(FakeBackend(), imagePicker: picker);
      await rig.pump(tester);
      final l = rig.l(tester);
      final open = await realCompleter<XFile?>(tester);
      picker.onPick = (_) => open.future;

      await choosePhotoAction(tester, l.profilePhotoChoose);
      await untilReached(
        tester,
        () => picker.picks.isNotEmpty && photoSheet.evaluate().isEmpty,
      );

      expect(photoAvatarEnabled(tester), isFalse);
      expect(picker.picks, hasLength(1));

      // A press on the busy avatar opens nothing.
      await tester.tap(find.byType(ProfilePhotoAvatar));
      await tester.pump();
      expect(photoSheet, findsNothing);
    });
  });

  // ---------------------------------------------------------------------------
  group('two commands in one frame: exactly one runs', () {
    /// A picked photo whose upload failed with a retryable refusal, waiting for
    /// its retry.
    Future<PhotoRig> failedPhoto(
      WidgetTester tester, {
      required FakeBackend backend,
      required List<String> outputs,
    }) async {
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        preparer: preparerWriting(jpegBytes, outputs: outputs),
      );
      await rig.start(tester);
      await tester.runAsync(
        () => pickPhoto(rig.container, ImageSource.gallery),
      );
      expect(
        rig.container.read(profilePhotoProvider).failure?.canRetry,
        isTrue,
      );
      return rig;
    }

    testWidgets('retry, then discard: the discard is refused', (tester) async {
      final held = await realCompleter<FakeResponse>(tester);
      final outputs = <String>[];
      var failing = true;
      final backend = FakeBackend()
        ..handle(
          'PUT',
          _put,
          (_) => failing
              ? const FakeResponse(503, {
                  'code': 'profile_photo_storage_unavailable',
                })
              : held.future,
        );
      final rig = await failedPhoto(tester, backend: backend, outputs: outputs);

      await tester.runAsync(() async {
        failing = false;
        final retry = _photo(rig).upload();
        final discard = _photo(rig).discard();
        await discard;
        // The retry owns the state and its file; the discard left both alone.
        expect(rig.container.read(profilePhotoProvider).uploading, isTrue);
        expect(File(outputs.single).existsSync(), isTrue);
        await untilTrue(() => backend.to('PUT', _put).length == 2);
        held.complete(FakeResponse(200, photoActive('v1')));
        expect(await retry, isTrue);
      });

      expect(backend.to('PUT', _put), hasLength(2));
      expect(
        rig.container.read(profilePhotoProvider),
        const ProfilePhotoState(),
      );
    });

    testWidgets('discard, then retry: the retry is refused', (tester) async {
      final outputs = <String>[];
      final backend = FakeBackend()
        ..on(
          'PUT',
          _put,
          const FakeResponse(503, {
            'code': 'profile_photo_storage_unavailable',
          }),
        );
      final rig = await failedPhoto(tester, backend: backend, outputs: outputs);

      await tester.runAsync(() async {
        final discard = _photo(rig).discard();
        final retry = _photo(rig).upload();
        expect(await retry, isFalse);
        await discard;
      });

      // Only the failed pick's own upload reached the server.
      expect(backend.to('PUT', _put), hasLength(1));
      expect(rig.container.read(profilePhotoProvider).picked, isNull);
      expect(File(outputs.single).existsSync(), isFalse);
    });

    testWidgets('pick, then remove: the remove is refused', (tester) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204))
        ..handle('PUT', _put, (_) => held.future);
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        photo: photoActive('v1'),
      );
      await rig.start(tester);

      await tester.runAsync(() async {
        final pick = _photo(rig).pick(ImageSource.gallery, shownVersion: 'v1');
        final removal = _photo(rig).remove(shownVersion: 'v1');
        expect((await removal).isStale, isTrue);
        await untilTrue(() => backend.to('PUT', _put).isNotEmpty);
        held.complete(FakeResponse(200, photoActive('v2')));
        expect(await pick, isTrue);
      });

      expect(backend.to('DELETE', _put), isEmpty);
    });

    testWidgets('remove, then pick: the pick is refused', (tester) async {
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204));
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        photo: photoActive('v1'),
      );
      await rig.start(tester);

      await tester.runAsync(() async {
        final removal = _photo(rig).remove(shownVersion: 'v1');
        final pick = _photo(rig).pick(ImageSource.gallery, shownVersion: 'v1');
        expect(await pick, isFalse);
        expect((await removal).isDone, isTrue);
      });

      expect(backend.to('DELETE', _put), hasLength(1));
      expect(backend.to('PUT', _put), isEmpty);
    });

    testWidgets('remove, then dismiss: one DELETE is sent', (tester) async {
      final held = await realCompleter<FakeResponse>(tester);
      final backend = FakeBackend()..handle('DELETE', _put, (_) => held.future);
      final rig = PhotoRig(backend, photo: photoRemoved());
      await rig.start(tester);

      await tester.runAsync(() async {
        final remove = _photo(rig).remove(shownVersion: 'v0');
        final dismiss = _photo(rig).remove(shownVersion: 'v0');
        expect((await dismiss).isStale, isTrue);
        await untilTrue(() => backend.to('DELETE', _put).isNotEmpty);
        held.complete(const FakeResponse(204));
        expect((await remove).isDone, isTrue);
      });

      expect(backend.to('DELETE', _put), hasLength(1));
    });
  });

  // ---------------------------------------------------------------------------
  group('a press held across a version change does nothing', () {
    testWidgets('pointer down on Dismiss, the version changes, pointer up: '
        'no DELETE', (tester) async {
      final backend = FakeBackend()
        ..on('DELETE', _put, const FakeResponse(204));
      final rig = PhotoRig(backend, photo: photoRemoved());
      await rig.pump(tester);
      final l = rig.l(tester);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text(l.profilePhotoDismiss)),
      );
      await tester.pump();
      // The account is read again and its notice carries another version.
      backend.on(
        'GET',
        '/api/me',
        FakeResponse(
          200,
          meFixture(photo: {...photoRemoved(), 'version': 'v9'}),
        ),
      );
      await tester.runAsync(
        () => rig.container.read(sessionProvider.notifier).refreshAccount(),
      );
      await tester.pumpAndSettle();
      expect(rig.account.photo?.version, 'v9');

      await gesture.up();
      await tester.pumpAndSettle();

      expect(backend.to('DELETE', _put), isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  group('only the operation that owns the state starts it over', () {
    testWidgets(
      'a step of an older press cannot reset the press that followed it',
      (tester) async {
        // Press one is preparing its photo when the member's flow ends and a
        // fresh one starts (the provider is rebuilt, as the member's container
        // is when the flow ends). Press two begins on the new flow. Press
        // one's preparation then finishes and finds itself not live: it must
        // delete its own file and leave press two alone.
        final firstGate = await realCompleter<void>(tester);
        final secondGate = await realCompleter<void>(tester);
        final outputs = <String>[];
        final inner = preparerWriting(jpegBytes, outputs: outputs);
        var calls = 0;
        final backend = FakeBackend()
          ..on('PUT', _put, FakeResponse(200, photoActive('v5')));
        final rig = PhotoRig(
          backend,
          picker: pickerReturning(sourceFile()),
          preparer: (source) async {
            final call = ++calls;
            final out = await inner(source);
            await (call == 1 ? firstGate : secondGate).future;
            return out;
          },
        );
        await rig.start(tester);

        await tester.runAsync(() async {
          final one = pickPhoto(rig.container, ImageSource.gallery);
          await untilTrue(() => outputs.isNotEmpty);
          // A discard while it prepares is refused: the prepare owns the state.
          await _photo(rig).discard();
          expect(rig.container.read(profilePhotoProvider).busy, isTrue);
          expect(rig.container.read(profilePhotoProvider).picking, isFalse);

          // The flow ends and a fresh one starts; press two begins on it.
          rig.container.invalidate(profilePhotoProvider);
          final two = pickPhoto(rig.container, ImageSource.gallery);
          await untilTrue(() => outputs.length == 2);

          firstGate.complete();
          expect(await one, isFalse);
          expect(
            rig.container.read(profilePhotoProvider).uploading,
            isTrue,
            reason: 'press two is still preparing, untouched',
          );
          expect(File(outputs.first).existsSync(), isFalse, reason: 'its own');

          secondGate.complete();
          expect(await two, isTrue);
          // The success makes the account read again; that read shows v5.
          await untilTrue(() => rig.account.photo?.version == 'v5');
        });

        expect(backend.to('PUT', _put), hasLength(1));
        expect(rig.account.photo?.version, 'v5');
      },
    );

    testWidgets('a discard detaches the photo at once', (tester) async {
      final backend = FakeBackend()
        ..on(
          'PUT',
          _put,
          const FakeResponse(503, {
            'code': 'profile_photo_storage_unavailable',
          }),
        );
      final outputs = <String>[];
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        preparer: preparerWriting(jpegBytes, outputs: outputs),
      );
      await rig.start(tester);
      await tester.runAsync(
        () => pickPhoto(rig.container, ImageSource.gallery),
      );
      expect(rig.container.read(profilePhotoProvider).picked, isNotNull);

      Future<void>? deleting;
      await tester.runAsync(() async {
        deleting = _photo(rig).discard();
        expect(
          rig.container.read(profilePhotoProvider),
          const ProfilePhotoState(),
          reason:
              'clean before the file is gone, so a new press keeps its state',
        );
        await deleting;
      });

      expect(File(outputs.single).existsSync(), isFalse);
    });
  });
}
