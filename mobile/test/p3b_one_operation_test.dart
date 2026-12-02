/// Rule P-F: one photo command at a time. A second tap is refused before it
/// does anything, and only the press that owns the state ever starts it over.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/profile_photo_state.dart';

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

    testWidgets('while the picker is open the buttons are not pressable', (
      tester,
    ) async {
      final picker = FakeImagePicker();
      final rig = PhotoRig(FakeBackend(), imagePicker: picker);
      await rig.pump(tester);
      final l = rig.l(tester);
      final open = await realCompleter<XFile?>(tester);
      picker.onPick = (_) => open.future;

      await tester.tap(photoButton(l.profilePhotoChoose));
      await tester.pump();

      expect(photoButtonEnabled(tester, l.profilePhotoTake), isFalse);
      expect(photoButtonEnabled(tester, l.profilePhotoChoose), isFalse);
      expect(picker.picks, hasLength(1));
    });
  });

  // ---------------------------------------------------------------------------
  group('only the operation that owns the state starts it over', () {
    testWidgets(
      'a step of an older press cannot reset the press that followed it',
      (tester) async {
        // Press one is preparing its photo when the account changes and then
        // comes back as the same member (here: the flow is discarded). Press
        // two begins. Press one's preparation then finishes and finds itself
        // not live: it must delete its own file and leave press two alone.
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
          await _photo(rig).discard();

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
