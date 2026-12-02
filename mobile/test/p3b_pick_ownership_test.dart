/// Rule P-A: one pick at a time, the pending-pick marker, lost results, the
/// suspect window, picker results bound to their launch, the native launch
/// gate. A pick's file is never handed to another purpose's screen.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/profile_photo_state.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/design/components/primitives.dart' show InfoNotice;

import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/photo_rig.dart';

const _put = photoPut;
const _kPickMarker = 'wassla/pick_marker';

/// The guard over [picks] and [picker], in a container of its own.
PickGuard _guard(FakePendingPickStore picks, FakeImagePicker picker) {
  final container = ProviderContainer(
    overrides: [
      pendingPickStoreProvider.overrideWithValue(picks),
      imagePickerProvider.overrideWithValue(picker),
    ],
  );
  addTearDown(container.dispose);
  return container.read(pickGuardProvider);
}

/// A phone that ends the app while a picker is open: the picker keeps the
/// photo, the marker stays in storage, and the next launch gets a new
/// container over the same two.
Future<PhotoRig> _launch(
  WidgetTester tester,
  FakePendingPickStore picks,
  FakeImagePicker picker, {
  Map<String, dynamic>? photo,
}) async {
  final rig = PhotoRig(
    FakeBackend()..on('PUT', _put, FakeResponse(200, photoActive())),
    pendingPicks: picks,
    imagePicker: picker,
    photo: photo,
  );
  await rig.start(tester);
  return rig;
}

/// The native pick-marker store, in memory: what the Android side keeps.
class _PickMarkerDisk {
  final values = <String, String?>{};
  final calls = <String>[];
  bool refuses = false;

  void install(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel(_kPickMarker),
      (call) async {
        calls.add(call.method);
        final marker = (call.arguments as Map?)?['marker'] as String?;
        switch (call.method) {
          case 'exchange':
            if (refuses) {
              throw PlatformException(
                code: 'storage',
                message: 'commit failed',
              );
            }
            final previous = values['pick'];
            values['pick'] = marker;
            return previous;
          case 'release':
            if (values['pick'] == marker) values.remove('pick');
            return null;
          case 'read':
            return values['pick'];
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel(_kPickMarker),
        null,
      ),
    );
  }
}

void main() {
  // ---------------------------------------------------------------------------
  group('a lost result is never offered to another purpose', () {
    testWidgets(
      'Profile, restart, KYC, restart: the ID photo never reaches Profile',
      (tester) async {
        final picks = FakePendingPickStore();
        final picker = FakeImagePicker();
        final profileFile = sourceFile(name: 'profile.jpg');
        final idFile = sourceFile(name: 'id-document.jpg');

        // Launch 1: the member is choosing a profile photo; the phone ends the
        // app with the picture saved by the picker.
        picker.onPick = (_) async {
          picker.lost = XFile(profileFile);
          return Completer<XFile?>().future;
        };
        final first = await _launch(tester, picks, picker);
        await tester.runAsync(() async {
          unawaited(pickPhoto(first.container, ImageSource.gallery));
          await untilTrue(() => picker.lost != null);
        });
        expect(picks.marker, startsWith('profilePhoto:'));
        expect(picker.lost, isNotNull);

        // Launch 2: before Profile is opened, the identity check opens its
        // picker (a selfie); the phone ends the app again.
        picker.onPick = (_) async {
          picker.lost = XFile(idFile);
          return Completer<XFile?>().future;
        };
        final second = await _launch(tester, picks, picker);
        await tester.runAsync(() async {
          unawaited(
            second.container
                .read(pickGuardProvider)
                .pickImage(
                  PickPurpose.identityDocument,
                  source: ImageSource.camera,
                ),
          );
          await untilTrue(
            () => picks.marker?.startsWith('identityDocument:') ?? false,
          );
          // The picker is open once it has saved the ID photo.
          await untilTrue(() => picker.lost?.path == idFile);
        });
        expect(
          File(profileFile).existsSync(),
          isFalse,
          reason: 'the profile photo was consumed and deleted first',
        );
        expect(picker.lost?.path, idFile);

        // Launch 3: Profile opens. Nothing is offered: the profile photo does
        // not recover a lost result at all.
        final backend = FakeBackend()
          ..on('PUT', _put, FakeResponse(200, photoActive()));
        final third = PhotoRig(
          backend,
          pendingPicks: picks,
          imagePicker: picker,
          picker: (_) async => XFile(idFile),
        );
        await third.pump(tester);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        expect(find.byType(InfoNotice), findsNothing);
        expect(third.container.read(profilePhotoProvider).picked, isNull);
        expect(backend.to('PUT', _put), isEmpty);

        // The member now picks a profile photo, and the ID file's late copy
        // is what answers: it is refused and deleted, never kept or sent.
        await tester.tap(photoButton(third.l(tester).profilePhotoChoose));
        await untilReached(
          tester,
          () => find
              .text(third.l(tester).profilePhotoUncertain)
              .evaluate()
              .isNotEmpty,
        );
        expect(backend.to('PUT', _put), isEmpty);
        expect(File(idFile).existsSync(), isFalse);
        expect(third.container.read(profilePhotoProvider).picked, isNull);
        expect(picker.lost, isNull, reason: 'consumed, deleted');
        expect(picks.marker, isNull);
      },
    );

    testWidgets('Profile, restart, Profile: the photo is not offered', (
      tester,
    ) async {
      final picks = FakePendingPickStore();
      final picker = FakeImagePicker();
      final profileFile = sourceFile(name: 'profile.jpg');
      picker.onPick = (_) async {
        picker.lost = XFile(profileFile);
        return Completer<XFile?>().future;
      };
      final first = await _launch(tester, picks, picker);
      await tester.runAsync(() async {
        unawaited(pickPhoto(first.container, ImageSource.gallery));
        await untilTrue(() => picker.lost != null);
      });

      final backend = FakeBackend();
      final second = PhotoRig(
        backend,
        pendingPicks: picks,
        imagePicker: picker,
      );
      await second.pump(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 120)),
      );
      await tester.pump();

      expect(find.byType(InfoNotice), findsNothing);
      expect(second.container.read(profilePhotoProvider).picked, isNull);
      expect(backend.to('PUT', _put), isEmpty);
    });

    testWidgets(
      'a pick of any purpose throws away an older lost result first',
      (tester) async {
        final picks = FakePendingPickStore(marker: 'ticketProof:42:abc');
        final picker = FakeImagePicker(lost: XFile(sourceFile()));
        picker.onPick = (_) async => null;
        final rig = await _launch(tester, picks, picker);

        await tester.runAsync(
          () => rig.container
              .read(pickGuardProvider)
              .pickImage(PickPurpose.itemPhoto, source: ImageSource.gallery),
        );

        expect(picker.lost, isNull);
        expect(picker.lostReads, greaterThanOrEqualTo(1));
        expect(
          picks.marker,
          isNull,
          reason: 'cleared by the pick that wrote it',
        );
      },
    );

    testWidgets('a second pick while one is open does nothing at all', (
      tester,
    ) async {
      // The first pick's picker is open. A second pick (of any purpose) finds
      // the guard taken: it opens nothing and, above all, leaves the first
      // pick's marker where it is.
      final picks = FakePendingPickStore();
      final picker = FakeImagePicker();
      final rig = await _launch(tester, picks, picker);
      final guard = rig.container.read(pickGuardProvider);

      await tester.runAsync(() async {
        final open = Completer<XFile?>();
        picker.onPick = (_) => open.future;
        final first = guard.pickImage(
          PickPurpose.identityDocument,
          source: ImageSource.gallery,
        );
        await untilTrue(() => picker.picks.isNotEmpty);
        final firstMarker = picks.marker;
        expect(firstMarker, startsWith('identityDocument:'));

        final second = await guard.pickImage(
          PickPurpose.itemPhoto,
          source: ImageSource.camera,
        );

        expect(second, isNull);
        expect(picker.picks, hasLength(1), reason: 'no second picker');
        expect(picks.marker, firstMarker, reason: 'owner untouched');
        open.complete(null);
        await first;
        expect(picks.marker, isNull, reason: 'the owner cleared it');
      });
    });

    testWidgets('every purpose is a different marker', (tester) async {
      final picks = FakePendingPickStore();
      final rig = await _launch(tester, picks, FakeImagePicker());
      final guard = rig.container.read(pickGuardProvider);
      final seen = <String>{};

      await tester.runAsync(() async {
        for (final purpose in PickPurpose.values) {
          await guard.run(purpose, () async {
            seen.add(picks.marker!.split(':').first);
            return null;
          });
        }
      });

      expect(seen, PickPurpose.values.map((p) => p.name).toSet());
    });
  });

  // ---------------------------------------------------------------------------
  group('one pick at a time, whatever its purpose', () {
    testWidgets(
      'two identity-check taps while the first awaits storage open one picker',
      (tester) async {
        final hold = await realCompleter<void>(tester);
        final reached = await realCompleter<void>(tester);
        final picks = FakePendingPickStore()
          ..hold = hold
          ..reached = reached;
        final picker = FakeImagePicker();
        final guard = _guard(picks, picker);
        final open = await realCompleter<XFile?>(tester);
        picker.onPick = (_) => open.future;

        await tester.runAsync(() async {
          final first = guard.pickImage(
            PickPurpose.identityDocument,
            source: ImageSource.gallery,
          );
          await reached.future;
          final firstMarker = picks.marker;
          expect(firstMarker, startsWith('identityDocument:'));

          // The second tap arrives while the first is still being given its
          // marker. It finds the guard taken: no storage, no picker.
          final second = await guard.pickImage(
            PickPurpose.identityDocument,
            source: ImageSource.camera,
          );
          expect(second, isNull);
          expect(picks.exchanges, 1, reason: 'the marker was not replaced');
          expect(picks.marker, firstMarker, reason: 'owner untouched');

          hold.complete();
          await untilTrue(() => picker.picks.isNotEmpty);
          expect(picker.picks, [ImageSource.gallery], reason: 'one picker');
          expect(
            picks.marker,
            firstMarker,
            reason: 'the first pick still owns the open picker',
          );

          open.complete(null);
          await first;
          expect(picks.marker, isNull, reason: 'the owner cleared it');
        });
      },
    );

    testWidgets(
      'a pick of another purpose waits for nobody and opens nothing',
      (tester) async {
        final picks = FakePendingPickStore();
        final picker = FakeImagePicker();
        final guard = _guard(picks, picker);
        final open = await realCompleter<XFile?>(tester);
        picker.onPick = (_) => open.future;

        await tester.runAsync(() async {
          final first = guard.pickVideo(
            PickPurpose.disputeEvidence,
            source: ImageSource.gallery,
          );
          await untilTrue(() => picker.picks.isNotEmpty);
          expect(guard.busy, isTrue);

          final profile = await guard.run(
            PickPurpose.profilePhoto,
            () async => throw StateError('must not open'),
          );

          expect(profile, isNull);
          expect(picker.picks, hasLength(1));
          open.complete(null);
          await first;
          expect(guard.busy, isFalse, reason: 'free again');
        });
      },
    );

    testWidgets('a pick that fails frees the guard', (tester) async {
      final picks = FakePendingPickStore(exchangeThrows: true);
      final guard = _guard(picks, FakeImagePicker());

      await tester.runAsync(() async {
        await expectLater(
          guard.pickImage(PickPurpose.itemPhoto, source: ImageSource.gallery),
          throwsA(isA<PickBlockedException>()),
        );
        expect(guard.busy, isFalse);
        picks.exchangeThrows = false;
        expect(
          await guard.pickImage(
            PickPurpose.itemPhoto,
            source: ImageSource.gallery,
          ),
          isNull,
          reason: 'the next pick runs (and the member closed the picker)',
        );
      });
    });
  });

  // ---------------------------------------------------------------------------
  group('a result that may belong to another pick is never returned', () {
    for (final purpose in [
      PickPurpose.itemPhoto,
      PickPurpose.ticketProof,
      PickPurpose.payoutCheque,
      PickPurpose.identityDocument,
    ]) {
      testWidgets('${purpose.name}: a stale marker means no file', (
        tester,
      ) async {
        final file = sourceFile(name: 'restored-id.jpg');
        final picks = FakePendingPickStore(marker: 'identityDocument:old');
        final picker = FakeImagePicker()..onPick = (_) async => XFile(file);
        final guard = _guard(picks, picker);

        await tester.runAsync(() async {
          await expectLater(
            guard.pickImage(purpose, source: ImageSource.gallery),
            throwsA(
              isA<PickBlockedException>().having(
                (e) => e.uncertain,
                'uncertain',
                isTrue,
              ),
            ),
          );
        });

        expect(File(file).existsSync(), isFalse, reason: 'thrown away');
        expect(picks.marker, isNull, reason: 'the pick still ended');
      });
    }

    testWidgets('a video is held to the same rule', (tester) async {
      final file = sourceFile(name: 'restored.mp4');
      final picks = FakePendingPickStore(marker: 'ticketProof:old');
      final picker = FakeImagePicker()..onPick = (_) async => XFile(file);
      final guard = _guard(picks, picker);

      await tester.runAsync(
        () => expectLater(
          guard.pickVideo(
            PickPurpose.disputeEvidence,
            source: ImageSource.gallery,
          ),
          throwsA(isA<PickBlockedException>()),
        ),
      );

      expect(File(file).existsSync(), isFalse);
    });

    testWidgets('a lost result found at the start taints the pick', (
      tester,
    ) async {
      final lost = sourceFile(name: 'lost.jpg');
      final answer = sourceFile(name: 'answer.jpg');
      final picker = FakeImagePicker(lost: XFile(lost))
        ..onPick = (_) async => XFile(answer);
      final guard = _guard(FakePendingPickStore(), picker);

      await tester.runAsync(
        () => expectLater(
          guard.pickImage(PickPurpose.itemPhoto, source: ImageSource.gallery),
          throwsA(isA<PickBlockedException>()),
        ),
      );

      expect(File(lost).existsSync(), isFalse, reason: 'consumed, deleted');
      expect(File(answer).existsSync(), isFalse);
    });

    testWidgets('a clean pick returns its file', (tester) async {
      final file = sourceFile();
      final picker = FakeImagePicker()..onPick = (_) async => XFile(file);
      final guard = _guard(FakePendingPickStore(), picker);

      final picked = await tester.runAsync(
        () =>
            guard.pickImage(PickPurpose.itemPhoto, source: ImageSource.gallery),
      );

      expect(picked?.path, file);
      expect(File(file).existsSync(), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  group('the marker a pick writes', () {
    test(
      'exchange answers the marker it replaced; release is conditional',
      () async {
        final store = SecurePendingPickStore(MemoryStorage());

        expect(await store.exchange('ticketProof:a'), isNull);
        expect(await store.exchange('profilePhoto:b'), 'ticketProof:a');
        await store.release('ticketProof:a');
        expect(
          await store.read(),
          'profilePhoto:b',
          reason: 'not that pick\'s',
        );
        await store.release('profilePhoto:b');

        expect(await store.read(), isNull);
      },
    );

    testWidgets(
      'storage that refuses a write opens no picker and reads nothing',
      (tester) async {
        final picker = FakeImagePicker(lost: XFile('/never/read.jpg'));
        final container = ProviderContainer(
          overrides: [
            pendingPickStoreProvider.overrideWithValue(
              FakePendingPickStore(exchangeThrows: true),
            ),
            imagePickerProvider.overrideWithValue(picker),
          ],
        );
        addTearDown(container.dispose);

        await expectLater(
          container
              .read(pickGuardProvider)
              .run(PickPurpose.profilePhoto, () async => XFile('/never.jpg')),
          throwsA(isA<PickBlockedException>()),
        );
        await expectLater(
          container
              .read(pickGuardProvider)
              .pickImage(
                PickPurpose.identityDocument,
                source: ImageSource.camera,
              ),
          throwsA(isA<PickBlockedException>()),
        );

        expect(picker.picks, isEmpty, reason: 'no marker, no picker');
        expect(picker.lostReads, 0);
        expect(picker.lost, isNotNull);
      },
    );

    testWidgets('the committed store exchanges and releases', (tester) async {
      final disk = _PickMarkerDisk()..install(tester);
      const store = CommittedPendingPickStore();

      expect(await store.exchange('profilePhoto:a'), isNull);
      expect(await store.exchange('itemPhoto:b'), 'profilePhoto:a');
      await store.release('profilePhoto:a');
      expect(await store.read(), 'itemPhoto:b', reason: 'not that pick\'s');
      await store.release('itemPhoto:b');
      expect(await store.read(), isNull);
      expect(disk.calls, [
        'exchange',
        'exchange',
        'release',
        'read',
        'release',
        'read',
      ]);
    });

    testWidgets('a write the disk refused opens no picker', (tester) async {
      final disk = _PickMarkerDisk()..install(tester);
      disk.refuses = true;
      final picker = FakeImagePicker(lost: XFile('/never/read.jpg'));
      final container = ProviderContainer(
        overrides: [
          pendingPickStoreProvider.overrideWithValue(
            const CommittedPendingPickStore(),
          ),
          imagePickerProvider.overrideWithValue(picker),
        ],
      );
      addTearDown(container.dispose);

      await tester.runAsync(
        () => expectLater(
          container
              .read(pickGuardProvider)
              .pickImage(PickPurpose.profilePhoto, source: ImageSource.camera),
          throwsA(
            isA<PickBlockedException>().having(
              (e) => e.uncertain,
              'uncertain',
              isFalse,
            ),
          ),
        ),
      );

      expect(picker.picks, isEmpty, reason: 'no marker on disk, no picker');
      expect(picker.lostReads, 0);
      expect(disk.values, isEmpty);
    });
  });
}
