/// Rule P-B: preparing a picked photo, and who owns the prepared file. A
/// prepared file lives only as long as its pick, a failure keeps it only where
/// a retry can still send it, and a decoder's refusal is not a failed
/// preparation.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/profile_photo_state.dart';
import 'package:shiptrip/core/media/photo_prepare.dart';

import 'support/fake_api.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

const _storageDown = FakeResponse(503, {
  'code': 'profile_photo_storage_unavailable',
});

void main() {
  // ---------------------------------------------------------------------------
  group('a failed upload keeps its prepared file for a retry', () {
    testWidgets('is not offered for a retry', (tester) async {
      late PhotoRig rig;
      final backend = FakeBackend()
        ..handle('PUT', _put, (_) {
          // The phone clears the cache between Dio's length read and its
          // stream open: the request fails, and the file is gone.
          final path = rig.container.read(profilePhotoProvider).picked!.path;
          File(path).deleteSync();
          return const FakeResponse(503, {
            'code': 'profile_photo_storage_unavailable',
          });
        });
      rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.start(tester);

      final saved = await tester.runAsync(
        () => pickPhoto(rig.container, ImageSource.gallery),
      );

      expect(saved, isFalse);
      final state = rig.container.read(profilePhotoProvider);
      expect(state.failure, ProfilePhotoFailure.unreadable);
      expect(state.failure!.canRetry, isFalse, reason: 'pick again instead');
      expect(state.picked, isNull);
      expect(state.busy, isFalse);
    });

    testWidgets('a failure with the file still there keeps its retry', (
      tester,
    ) async {
      final backend = FakeBackend()..on('PUT', _put, _storageDown);
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.start(tester);

      await tester.runAsync(
        () => pickPhoto(rig.container, ImageSource.gallery),
      );

      final state = rig.container.read(profilePhotoProvider);
      expect(state.failure, ProfilePhotoFailure.storageUnavailable);
      expect(state.picked, isNotNull);
    });

    testWidgets('the same session may retry as often as it likes', (
      tester,
    ) async {
      var attempts = 0;
      final backend = FakeBackend()
        ..handle(
          'PUT',
          _put,
          (_) => ++attempts == 1
              ? _storageDown
              : FakeResponse(200, photoActive('v8')),
        );
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.start(tester);

      await tester.runAsync(() async {
        expect(await pickPhoto(rig.container, ImageSource.gallery), isFalse);
        expect(
          await rig.container.read(profilePhotoProvider.notifier).upload(),
          isTrue,
        );
        // The success makes the account read again; that read shows v8.
        await untilTrue(() => rig.account.photo?.version == 'v8');
      });

      expect(attempts, 2);
      expect(rig.account.photo?.version, 'v8');
    });
  });

  // ---------------------------------------------------------------------------
  group('a prepared file lasts only as long as its pick', () {
    Future<PhotoRig> failing(
      WidgetTester tester, {
      required List<String> outputs,
    }) async {
      final backend = FakeBackend()..on('PUT', _put, _storageDown);
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        preparer: preparerWriting(jpegBytes, outputs: outputs),
      );
      await rig.start(tester);
      return rig;
    }

    testWidgets('replaced by another pick', (tester) async {
      final outputs = <String>[];
      final rig = await failing(tester, outputs: outputs);

      await tester.runAsync(() async {
        await pickPhoto(rig.container, ImageSource.gallery);
        await pickPhoto(rig.container, ImageSource.gallery);
      });

      expect(outputs, hasLength(2));
      expect(File(outputs[0]).existsSync(), isFalse, reason: 'superseded');
      expect(File(outputs[1]).existsSync(), isTrue, reason: 'still pending');
    });

    testWidgets('discarded', (tester) async {
      final outputs = <String>[];
      final rig = await failing(tester, outputs: outputs);

      await tester.runAsync(() async {
        await pickPhoto(rig.container, ImageSource.gallery);
        await rig.container.read(profilePhotoProvider.notifier).discard();
      });

      expect(File(outputs.single).existsSync(), isFalse);
    });

    testWidgets('uploaded', (tester) async {
      final outputs = <String>[];
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse(200, photoActive()));
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        preparer: preparerWriting(jpegBytes, outputs: outputs),
      );
      await rig.start(tester);

      await tester.runAsync(
        () => pickPhoto(rig.container, ImageSource.gallery),
      );

      expect(File(outputs.single).existsSync(), isFalse);
    });

    testWidgets('removed with the photo, so a stale failed pick is gone too', (
      tester,
    ) async {
      final outputs = <String>[];
      final rig = await failing(tester, outputs: outputs);
      rig.backend.on('DELETE', _put, const FakeResponse(204));

      await tester.runAsync(() async {
        await pickPhoto(rig.container, ImageSource.gallery);
        await removeOwnPhoto(rig.container);
      });

      expect(File(outputs.single).existsSync(), isFalse);
    });

    testWidgets('the end of the session', (tester) async {
      final outputs = <String>[];
      final rig = await failing(tester, outputs: outputs);

      await tester.runAsync(
        () => pickPhoto(rig.container, ImageSource.gallery),
      );
      expect(File(outputs.single).existsSync(), isTrue);
      rig.container.dispose();

      expect(File(outputs.single).existsSync(), isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  group(
    'a decoder\'s refusal and a failed preparation are different messages',
    () {
      testWidgets(
        'a decoder that refuses the file says the type is not accepted',
        (tester) async {
          final rig = PhotoRig(
            FakeBackend(),
            picker: pickerReturning(sourceFile()),
            preparer: (_) async => throw const UnsupportedPhoto(),
          );
          await rig.pump(tester);
          final l = rig.l(tester);

          await choosePhotoAction(tester, l.profilePhotoChoose);
          await untilReached(
            tester,
            () => find.text(l.profilePhotoTypeNotAllowed).evaluate().isNotEmpty,
          );

          expect(find.text(l.profilePhotoPrepareFailed), findsNothing);
        },
      );

      testWidgets(
        'a failed preparation says so, and the picture is not blamed',
        (tester) async {
          final rig = PhotoRig(
            FakeBackend(),
            picker: pickerReturning(sourceFile()),
            preparer: (_) async => throw const PhotoPrepareFailed(),
          );
          await rig.pump(tester);
          final l = rig.l(tester);

          await choosePhotoAction(tester, l.profilePhotoChoose);
          await untilReached(
            tester,
            () => find.text(l.profilePhotoPrepareFailed).evaluate().isNotEmpty,
          );

          expect(find.text(l.profilePhotoTypeNotAllowed), findsNothing);
        },
      );

      testWidgets(
        'a prepared file that is not an image is a failed preparation',
        (tester) async {
          final rig = PhotoRig(
            FakeBackend(),
            picker: pickerReturning(sourceFile()),
            preparer: preparerWriting(gifBytes),
          );
          await rig.pump(tester);
          final l = rig.l(tester);

          await choosePhotoAction(tester, l.profilePhotoChoose);
          await untilReached(
            tester,
            () => find.text(l.profilePhotoPrepareFailed).evaluate().isNotEmpty,
          );
        },
      );
    },
  );
}
