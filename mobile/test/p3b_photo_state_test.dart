/// P3B second pass: what happens to a photo between the picker and the server,
/// and to everything that shows the member's own photo afterwards.
///
/// Each group is one finding of the review. The real session, repository,
/// client, interceptor, providers and screen run over a fake server, so what is
/// asserted is what would reach Django and what the member would see.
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
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/components/sheets.dart' show AppSheet;
import 'package:shiptrip/features/discovery/browse_screens.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart'
    show RequestListingCard;
import 'package:shiptrip/features/discovery/public_profile_screen.dart';
import 'package:shiptrip/features/profile/profile_photo_section.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/photo_cache.dart';
import 'support/photo_rig.dart';

const _put = photoPut;

Finder get _notice => find.byType(InfoNotice);

/// An option row of the open photo sheet.
Finder _option(String label) => find.descendant(
  of: photoSheet,
  matching: find.widgetWithText(ListTile, label),
);

Future<void> _untilNotice(WidgetTester tester) =>
    untilReached(tester, () => _notice.evaluate().isNotEmpty);

/// Presses "Choose from library" in the photo sheet and waits for the server
/// to be asked.
Future<void> _chooseAndSend(
  WidgetTester tester,
  PhotoRig rig,
  FakeBackend backend,
) async {
  await choosePhotoAction(tester, rig.l(tester).profilePhotoChoose);
  await untilReached(tester, () => backend.to('PUT', _put).isNotEmpty);
}

/// The path of the picture the avatar previews while uploading, or null when
/// none is drawn (an upload's preview is the only picture of a pick).
String? _previewPath(WidgetTester tester) {
  final images = find.descendant(
    of: find.byType(ProfilePhotoAvatar),
    matching: find.byType(Image),
  );
  if (images.evaluate().isEmpty) return null;
  var provider = tester.widget<Image>(images.first).image;
  // The preview decodes at its drawn width, so the file is wrapped.
  if (provider is ResizeImage) provider = provider.imageProvider;
  return provider is FileImage ? provider.file.path : null;
}

void main() {
  setUp(() => imageCache.clear());

  // ---------------------------------------------------------------------------
  group('3. an active photo the server could not sign', () {
    testWidgets('is still the member\'s photo: initials, change and remove', (
      tester,
    ) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final rig = PhotoRig(FakeBackend(), photo: photoActiveUnsigned());
      await rig.pump(tester);
      final l = rig.l(tester);

      expect(find.text('AB'), findsOneWidget);
      expect(find.byType(RawImage), findsNothing, reason: 'nothing to draw');
      await openPhotoSheet(tester);
      expect(find.textContaining(l.profilePhotoHelpActive), findsOneWidget);
      expect(_option(l.profilePhotoTake), findsOneWidget);
      expect(_option(l.profilePhotoRemove), findsOneWidget);
      expect(
        _option(l.profilePhotoView),
        findsNothing,
        reason: 'no address to show',
      );
    });

    testWidgets('a PUT answered with no address is a success', (tester) async {
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse(200, photoActiveUnsigned('v7')));
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.pump(tester);
      final l = rig.l(tester);

      await _chooseAndSend(tester, rig, backend);
      await untilReached(
        tester,
        () => find.text(l.profilePhotoUpdated).evaluate().isNotEmpty,
      );
      // The account's own photo comes from its /api/me read, not the PUT.
      await untilReached(tester, () => rig.account.photo != null);

      expect(rig.account.photo?.version, 'v7');
      expect(rig.account.photo?.photo, isNull);
      expect(_notice, findsNothing, reason: 'not a malformed answer');
      await openPhotoSheet(tester);
      expect(_option(l.profilePhotoRemove), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  group('4. a 401 on the photo PUT', () {
    testWidgets('refreshes the token but never sends the file again', (
      tester,
    ) async {
      var puts = 0;
      final backend = FakeBackend()
        ..handle('PUT', _put, (_) {
          puts++;
          return puts == 1
              ? const FakeResponse(401, {'detail': 'Token expired.'})
              : FakeResponse(200, photoActive());
        })
        ..on(
          'POST',
          '/api/auth/refresh',
          const FakeResponse(200, {'access': 'fresh-access'}),
        );
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.pump(tester);
      final l = rig.l(tester);

      await _chooseAndSend(tester, rig, backend);
      await _untilNotice(tester);

      // The token was refreshed, and that is all that happened.
      expect(backend.to('POST', '/api/auth/refresh'), hasLength(1));
      expect(backend.to('PUT', _put), hasLength(1));
      expect(find.text(l.profilePhotoFailed), findsOneWidget);
      expect(find.text(l.actionRetry), findsOneWidget);

      // Time passing never sends it.
      await tester.pump(const Duration(minutes: 5));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(backend.to('PUT', _put), hasLength(1));

      // The member's next press does, with the refreshed token.
      await tester.tap(find.text(l.actionRetry));
      await untilReached(tester, () => rig.account.photo != null);
      expect(backend.to('PUT', _put), hasLength(2));
    });

    testWidgets('a read that meets a 401 is still replayed', (tester) async {
      // Only the upload is exempt: the rule must not break ordinary reads.
      var reads = 0;
      final backend = FakeBackend()
        ..handle('GET', '/api/support', (_) {
          reads++;
          return reads == 1
              ? const FakeResponse(401, {'detail': 'Token expired.'})
              : const FakeResponse(200, {'email': 'help@example.test'});
        })
        ..on(
          'POST',
          '/api/auth/refresh',
          const FakeResponse(200, {'access': 'fresh-access'}),
        );
      final rig = PhotoRig(backend);
      await rig.start(tester);

      final answer = await tester.runAsync(
        () => rig.container.read(apiClientProvider).getObject('/api/support'),
      );

      expect(answer?['email'], 'help@example.test');
      expect(reads, 2);
    });
  });

  // ---------------------------------------------------------------------------
  group('5. a refusal is read by its status, not by its body', () {
    for (final (label, body) in [
      ('HTML', '<html><body>413 Request Entity Too Large</body></html>'),
      ('broken JSON', '{"code": "profile_photo_too_l'),
      ('an empty body', ''),
      ('JSON of another shape', '["too","large"]'),
    ]) {
      testWidgets('a 413 with $label is too large', (tester) async {
        final backend = FakeBackend()
          ..on('PUT', _put, FakeResponse.raw(413, body));
        final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
        await rig.pump(tester);
        final l = rig.l(tester);

        await _chooseAndSend(tester, rig, backend);
        await _untilNotice(tester);

        expect(find.text(l.profilePhotoTooLarge), findsOneWidget);
        expect(find.text(l.actionRetry), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a 502 from the proxy is a general failure with a retry', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse.raw(502, '<html>Bad gateway</html>'));
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.pump(tester);
      final l = rig.l(tester);

      await _chooseAndSend(tester, rig, backend);
      await _untilNotice(tester);

      expect(find.text(l.profilePhotoFailed), findsOneWidget);
      expect(find.text(l.actionRetry), findsOneWidget);
    });

    testWidgets('a 200 that is not JSON is a failure, not a photo', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse.raw(200, '<html>captive portal</html>'));
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.pump(tester);

      await _chooseAndSend(tester, rig, backend);
      await _untilNotice(tester);

      expect(rig.account.photo, isNull);
      expect(find.text(rig.l(tester).profilePhotoFailed), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  group('6. the member\'s own photo in other screens', () {
    Map<String, dynamic> ownProfile(Map<String, dynamic>? photo) => {
      ...ownProfileFixture(state: 'visible', discoverable: true),
      'card': profileCardFixture(id: 'me', name: 'Amina', photo: photo),
    };

    testWidgets('removing it refreshes the own profile read Home keeps', (
      tester,
    ) async {
      Map<String, dynamic>? shown = photoFixture('v1');
      final backend = FakeBackend()
        ..emptyDiscovery()
        ..handle(
          'GET',
          '/api/discovery/profile/me',
          (_) => FakeResponse(200, ownProfile(shown)),
        )
        ..handle('DELETE', _put, (_) {
          shown = null;
          return const FakeResponse(204);
        });
      final rig = PhotoRig(backend, photo: photoActive());
      await rig.start(tester);
      // Home keeps this read alive while the member visits Profile.
      final before = await tester.runAsync(() async {
        final keep = rig.container.listen(ownProfileProvider, (_, _) {});
        addTearDown(keep.close);
        return rig.container.read(ownProfileProvider.future);
      });
      expect(before!.card.person.photo?.version, 'v1');

      await tester.runAsync(() => removeOwnPhoto(rig.container));
      final after = await tester.runAsync(
        () => rig.container.read(ownProfileProvider.future),
      );

      expect(after!.card.person.photo, isNull);
    });

    testWidgets('Home, then Profile removes, then Home: no stale picture', (
      tester,
    ) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      Map<String, dynamic>? shown = photoFixture('v1');
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/me',
          FakeResponse(200, meFixture(photo: photoActive())),
        )
        ..handle(
          'GET',
          '/api/discovery/profile/me',
          (_) => FakeResponse(200, ownProfile(shown)),
        )
        ..handle('DELETE', _put, (_) {
          shown = null;
          return const FakeResponse(204);
        });
      final container = await pumpDiscovery(
        tester,
        const PublicProfileScreen(),
        backend,
        // Tall, so the preview at the foot of the page is built.
        device: const DeviceProfile(name: 'tall', size: Size(412, 2400)),
      );
      await settlePhotos(tester);
      Finder pictures() => find.descendant(
        of: find.byType(AppAvatar),
        matching: find.byType(RawImage),
      );
      expect(pictures(), findsOneWidget, reason: 'the warm cache paints it');

      // The member removes their photo from Profile.
      await tester.runAsync(() => removeOwnPhoto(container));
      await untilReached(tester, () => pictures().evaluate().isEmpty);

      expect(pictures(), findsNothing);
      expect(
        find.text('A'),
        findsWidgets,
        reason: 'initials, not the old photo',
      );
    });
  });

  // ---------------------------------------------------------------------------
  group('8. the upload outlives its widget', () {
    final tall = <Widget>[const SizedBox(height: 3000)];

    Future<void> scrollAway(WidgetTester tester) async {
      await tester.drag(find.byType(ListView), const Offset(0, -2500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ProfilePhotoAvatar), findsNothing);
    }

    Future<void> scrollBack(WidgetTester tester) async {
      await tester.drag(find.byType(ListView), const Offset(0, 2500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ProfilePhotoAvatar), findsOneWidget);
    }

    testWidgets('scrolling away and back does not offer a second upload', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final gate = Completer<FakeResponse>();
      final backend = FakeBackend()..handle('PUT', _put, (_) => gate.future);
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.pump(tester, below: tall);
      final l = rig.l(tester);

      await _chooseAndSend(tester, rig, backend);
      await scrollAway(tester);
      await scrollBack(tester);

      expect(
        tester.getSemantics(find.byType(ProfilePhotoAvatar)).label,
        l.profilePhotoUploading,
      );
      expect(photoAvatarEnabled(tester), isFalse);
      expect(backend.to('PUT', _put), hasLength(1));

      gate.complete(FakeResponse(200, photoActive()));
      await untilReached(tester, () => rig.account.photo != null);
      expect(backend.to('PUT', _put), hasLength(1));
      semantics.dispose();
    });

    testWidgets('a failure that happens while scrolled away is still shown', (
      tester,
    ) async {
      final gate = Completer<FakeResponse>();
      final backend = FakeBackend()..handle('PUT', _put, (_) => gate.future);
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.pump(tester, below: tall);
      final l = rig.l(tester);

      await _chooseAndSend(tester, rig, backend);
      await scrollAway(tester);
      gate.complete(
        const FakeResponse(503, {
          'code': 'profile_photo_storage_unavailable',
          'detail': 'Down.',
        }),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await scrollBack(tester);
      await untilReached(
        tester,
        () => find.text(l.profilePhotoStorageUnavailable).evaluate().isNotEmpty,
      );

      expect(find.text(l.profilePhotoStorageUnavailable), findsOneWidget);
      expect(find.text(l.actionRetry), findsOneWidget);
      expect(
        photoButton(l.profilePhotoDiscard),
        findsOneWidget,
        reason: 'the pick is kept',
      );
      expect(photoAvatarEnabled(tester), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  group('9. the picked file is gone', () {
    testWidgets('before it is prepared: pick again, and nothing is stuck', (
      tester,
    ) async {
      final backend = FakeBackend();
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(sourceFile()),
        preparer: (path) async =>
            throw FileSystemException('The temp file is gone', path),
      );
      await rig.pump(tester);
      final l = rig.l(tester);

      await choosePhotoAction(tester, l.profilePhotoChoose);
      await _untilNotice(tester);

      expect(find.text(l.profilePhotoUnreadable), findsOneWidget);
      expect(photoAvatarEnabled(tester), isTrue);
      expect(find.text(l.actionRetry), findsNothing, reason: 'pick again');
      expect(rig.container.read(profilePhotoProvider).picked, isNull);
      expect(backend.to('PUT', _put), isEmpty);
    });

    testWidgets('after a failed upload, when "Try again" finds it gone', (
      tester,
    ) async {
      // Without a preview on screen: Windows keeps a file open while a picture
      // of it is drawn, and this is about the state, not the picture.
      final backend = FakeBackend()
        ..on(
          'PUT',
          _put,
          const FakeResponse(503, {
            'code': 'profile_photo_storage_unavailable',
          }),
        );
      final rig = PhotoRig(backend, picker: pickerReturning(sourceFile()));
      await rig.start(tester);
      final first = await tester.runAsync(
        () => pickPhoto(rig.container, ImageSource.gallery),
      );
      expect(first, isFalse);
      final kept = rig.container.read(profilePhotoProvider);
      expect(kept.failure, ProfilePhotoFailure.storageUnavailable);
      expect(kept.picked, isNotNull);
      File(kept.picked!.path).deleteSync();

      final again = await tester.runAsync(
        rig.container.read(profilePhotoProvider.notifier).upload,
      );

      expect(again, isFalse);
      final after = rig.container.read(profilePhotoProvider);
      expect(after.failure, ProfilePhotoFailure.unreadable);
      expect(after.picked, isNull, reason: 'the selection is cleared');
      expect(after.busy, isFalse, reason: 'the buttons are usable again');
      expect(backend.to('PUT', _put), hasLength(1), reason: 'nothing was sent');
    });

    testWidgets('a picker that answers with a missing file is the same', (
      tester,
    ) async {
      final backend = FakeBackend();
      final rig = PhotoRig(
        backend,
        picker: (_) async => XFile(
          '${Directory.systemTemp.path}${Platform.pathSeparator}vanished.jpg',
        ),
        preparer: (path) async {
          if (!File(path).existsSync()) {
            throw FileSystemException('The picked photo is gone', path);
          }
          return path;
        },
      );
      await rig.pump(tester);

      await choosePhotoAction(tester, rig.l(tester).profilePhotoTake);
      await _untilNotice(tester);

      expect(find.text(rig.l(tester).profilePhotoUnreadable), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  group('11. a new pick is never previewed as the old one', () {
    testWidgets('two picks of the same name draw their own files', (
      tester,
    ) async {
      const storageDown = FakeResponse(503, {
        'code': 'profile_photo_storage_unavailable',
      });
      // Each upload is held while it is in flight: the preview is drawn then.
      final gates = <Completer<FakeResponse>>[];
      final backend = FakeBackend()
        ..handle('PUT', _put, (_) {
          final gate = Completer<FakeResponse>();
          gates.add(gate);
          return gate.future;
        });
      // The same source path both times, as a camera that reuses its name does.
      final source = sourceFile(name: 'IMG_0001.jpg');
      final rig = PhotoRig(
        backend,
        picker: pickerReturning(source),
        preparer: preparerWriting(jpegBytes, name: 'scaled_IMG_0001.jpg'),
      );
      await rig.pump(tester);
      final l = rig.l(tester);

      await _chooseAndSend(tester, rig, backend);
      await untilReached(tester, () => gates.isNotEmpty);
      await untilReached(tester, () => _previewPath(tester) != null);
      final first = rig.container.read(profilePhotoProvider).picked!.path;
      expect(_previewPath(tester), first);

      gates.first.complete(storageDown);
      await _untilNotice(tester);

      await choosePhotoAction(tester, l.profilePhotoChoose);
      await untilReached(tester, () => gates.length == 2);
      await untilReached(
        tester,
        () => rig.container.read(profilePhotoProvider).picked?.path != first,
      );
      final second = rig.container.read(profilePhotoProvider).picked!.path;
      await untilReached(tester, () => _previewPath(tester) == second);

      expect(second, isNot(first));
      expect(_previewPath(tester), second, reason: 'not the first photo');
      gates.last.complete(storageDown);
      await _untilNotice(tester);
    });
  });

  // ---------------------------------------------------------------------------
  group('12. a failed replacement', () {
    PhotoRig failingReplacement(FakeBackend backend) => PhotoRig(
      backend,
      picker: pickerReturning(sourceFile()),
      photo: photoActive(),
    );

    Future<void> failOnce(WidgetTester tester, PhotoRig rig) async {
      await choosePhotoAction(tester, rig.l(tester).profilePhotoChoose);
      await _untilNotice(tester);
    }

    testWidgets('can be discarded, and "Remove photo" stays available', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on(
          'PUT',
          _put,
          const FakeResponse(503, {
            'code': 'profile_photo_storage_unavailable',
          }),
        );
      final rig = failingReplacement(backend);
      await rig.pump(tester);
      final l = rig.l(tester);

      await failOnce(tester, rig);

      expect(find.text(l.profilePhotoStorageUnavailable), findsOneWidget);
      expect(photoAvatarEnabled(tester), isTrue);
      expect(photoButton(l.profilePhotoDiscard), findsOneWidget);

      await tester.tap(photoButton(l.profilePhotoDiscard));
      await untilReached(tester, () => _notice.evaluate().isEmpty);

      expect(_previewPath(tester), isNull);
      expect(photoButton(l.profilePhotoDiscard), findsNothing);
      expect(
        rig.account.photo?.version,
        'v1',
        reason: 'the photo is untouched',
      );
      expect(backend.to('DELETE', _put), isEmpty);
      await openPhotoSheet(tester);
      expect(_option(l.profilePhotoRemove), findsOneWidget);
    });

    testWidgets('removing the photo clears the obsolete error', (tester) async {
      final backend = FakeBackend()
        ..on(
          'PUT',
          _put,
          const FakeResponse(503, {
            'code': 'profile_photo_storage_unavailable',
          }),
        )
        ..on('DELETE', _put, const FakeResponse(204));
      final rig = failingReplacement(backend);
      await rig.pump(tester);
      final l = rig.l(tester);

      await failOnce(tester, rig);
      await choosePhotoAction(tester, l.profilePhotoRemove);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(l.profilePhotoRemove),
        ),
      );
      await untilReached(tester, () => rig.account.photo == null);
      await untilReached(
        tester,
        () => find.text(l.profilePhotoStorageUnavailable).evaluate().isEmpty,
      );

      expect(backend.to('DELETE', _put), hasLength(1));
      expect(_previewPath(tester), isNull);
      expect(find.text(l.actionRetry), findsNothing);
      expect(find.byType(ProfilePhotoAvatar), findsOneWidget);
      expect(rig.container.read(profilePhotoProvider).picked, isNull);
    });

    testWidgets('a removal that fails keeps the pick and says so', (
      tester,
    ) async {
      final backend = FakeBackend()
        ..on(
          'PUT',
          _put,
          const FakeResponse(503, {
            'code': 'profile_photo_storage_unavailable',
          }),
        )
        ..on('DELETE', _put, const FakeResponse(500, {'detail': 'boom'}));
      final rig = failingReplacement(backend);
      await rig.pump(tester);
      final l = rig.l(tester);

      await failOnce(tester, rig);
      await choosePhotoAction(tester, l.profilePhotoRemove);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(l.profilePhotoRemove),
        ),
      );
      await untilReached(
        tester,
        () => find.byType(SnackBar).evaluate().isNotEmpty,
      );

      expect(rig.account.photo?.version, 'v1');
      expect(find.text(l.profilePhotoStorageUnavailable), findsOneWidget);
      await openPhotoSheet(tester);
      expect(_option(l.profilePhotoRemove), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------------
  group('13. the request preview sheet', () {
    testWidgets('shows the sender\'s photo beside "From", to a guest too', (
      tester,
    ) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final backend = discoveryBackend()
        ..on(
          'GET',
          '/api/discovery/requests',
          discoveryPage([requestCardFixture(5, photo: photoFixture('b'))]),
        );
      backend.session = coreFor(backend, signedIn: false);
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          tokenStoreProvider.overrideWithValue(FakeTokenStore()),
          sessionCoreProvider.overrideWithValue(backend.session),
          fakeApiClient(backend),
        ],
      );
      addTearDown(container.dispose);
      await tester.runAsync(() => launch(container));
      await pumpApp(
        tester,
        const BrowseRequestsScreen(),
        container: container,
        routed: true,
        extraRoutes: discoveryMarkers(),
      );
      await tester.pumpAndSettle();
      await settlePhotos(tester);
      final onTheCard = find.byType(AppAvatar).evaluate().length;

      await tester.tap(find.byType(RequestListingCard));
      await tester.pumpAndSettle();
      await settlePhotos(tester);

      expect(find.byType(AppAvatar), findsNWidgets(onTheCard + 1));
      final sheet = find.descendant(
        of: find.byType(AppSheet),
        matching: find.byType(AppAvatar),
      );
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.byType(RawImage)),
        findsOneWidget,
        reason: 'the photo, not initials, in the sheet',
      );
      expect(
        find.descendant(
          of: find.byType(AppSheet),
          matching: find.text('From Yacine'),
        ),
        findsOneWidget,
      );
    });
  });

  // ---------------------------------------------------------------------------
  group('14. the phone ended the app while the picker was open', () {
    // The profile photo never recovers a photo the phone lost: the picker keeps
    // one lost result for every kind of pick, so a recovered file could be an
    // identity document. A pick that may have been answered by another one is
    // refused instead.
    const stale = 'identityDocument:abc';

    testWidgets('a photo the phone lost is never offered, shown or sent', (
      tester,
    ) async {
      final backend = FakeBackend();
      final picker = FakeImagePicker(lost: XFile(sourceFile(name: 'lost.jpg')));
      final rig = PhotoRig(
        backend,
        pendingPicks: FakePendingPickStore(marker: 'profilePhoto:abc'),
        imagePicker: picker,
      );
      await rig.pump(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pump();

      expect(_notice, findsNothing);
      expect(_previewPath(tester), isNull);
      expect(backend.to('PUT', _put), isEmpty);
      expect(picker.lostReads, 0, reason: 'nothing here asks for it');
      expect(find.byType(ProfilePhotoAvatar), findsOneWidget);
    });

    testWidgets(
      'a restored identity file that answers a new profile pick is refused',
      (tester) async {
        // The phone ended the app while the identity check's picker was open;
        // its copy of the file finishes late and answers the next pick.
        final idFile = sourceFile(name: 'id-document.jpg');
        final backend = FakeBackend();
        final pendingPicks = FakePendingPickStore(marker: stale);
        final rig = PhotoRig(
          backend,
          pendingPicks: pendingPicks,
          picker: (_) async => XFile(idFile),
        );
        await rig.pump(tester);
        final l = rig.l(tester);

        await choosePhotoAction(tester, l.profilePhotoChoose);
        await _untilNotice(tester);

        expect(find.text(l.profilePhotoUncertain), findsOneWidget);
        expect(backend.to('PUT', _put), isEmpty, reason: 'never sent');
        expect(_previewPath(tester), isNull, reason: 'never shown');
        expect(File(idFile).existsSync(), isFalse, reason: 'never kept');
        expect(pendingPicks.marker, isNull, reason: 'the pick still ended');
      },
    );

    testWidgets('a lost result found when a pick begins taints that pick', (
      tester,
    ) async {
      final lostFile = sourceFile(name: 'lost.jpg');
      final answer = sourceFile(name: 'answer.jpg');
      final picker = FakeImagePicker(lost: XFile(lostFile))
        ..onPick = (_) async => XFile(answer);
      final backend = FakeBackend();
      final rig = PhotoRig(backend, imagePicker: picker);
      await rig.pump(tester);
      final l = rig.l(tester);

      await choosePhotoAction(tester, l.profilePhotoChoose);
      await _untilNotice(tester);

      expect(picker.lostReads, 1);
      expect(File(lostFile).existsSync(), isFalse, reason: 'consumed, deleted');
      expect(File(answer).existsSync(), isFalse);
      expect(find.text(l.profilePhotoUncertain), findsOneWidget);
      expect(backend.to('PUT', _put), isEmpty);
    });

    testWidgets('the suspicion lasts a window, then a pick is believed', (
      tester,
    ) async {
      var now = DateTime(2026, 11, 26, 12);
      final first = sourceFile(name: 'first.jpg');
      final second = sourceFile(name: 'second.jpg');
      final third = sourceFile(name: 'third.jpg');
      final answers = [first, second, third];
      final backend = FakeBackend()
        ..on('PUT', _put, FakeResponse(200, photoActive('v9')));
      final rig = PhotoRig(
        backend,
        pendingPicks: FakePendingPickStore(marker: stale),
        clock: () => now,
        picker: (_) async => XFile(answers.removeAt(0)),
      );
      await rig.pump(tester);
      final l = rig.l(tester);

      Future<void> pickAndSettle() async {
        await choosePhotoAction(tester, l.profilePhotoChoose);
        await untilReached(
          tester,
          () =>
              find.text(l.profilePhotoUncertain).evaluate().isNotEmpty ||
              backend.to('PUT', _put).isNotEmpty,
        );
      }

      await pickAndSettle();
      expect(backend.to('PUT', _put), isEmpty, reason: 'the stale marker');

      now = now.add(const Duration(seconds: 10));
      await pickAndSettle();
      expect(backend.to('PUT', _put), isEmpty, reason: 'still in the window');
      expect(File(second).existsSync(), isFalse);

      now = now.add(PickGuard.suspectWindow);
      await pickAndSettle();
      await untilReached(tester, () => rig.account.photo != null);
      expect(backend.to('PUT', _put), hasLength(1), reason: 'after it');
      expect(rig.account.photo?.version, 'v9');
    });

    testWidgets('a pick that could not be given an owner opens no picker', (
      tester,
    ) async {
      final picker = FakeImagePicker();
      final rig = PhotoRig(
        FakeBackend(),
        pendingPicks: FakePendingPickStore(exchangeThrows: true),
        imagePicker: picker,
      );
      await rig.pump(tester);
      final l = rig.l(tester);

      await choosePhotoAction(tester, l.profilePhotoChoose);
      await _untilNotice(tester);

      expect(picker.picks, isEmpty, reason: 'no marker, no picker');
      expect(picker.lostReads, 0);
      expect(find.text(l.photoPickBlocked), findsOneWidget);
      expect(photoAvatarEnabled(tester), isTrue);
    });

    testWidgets(
      'opening the picker marks the pick, and a normal answer clears it',
      (tester) async {
        final pendingPicks = FakePendingPickStore();
        String? whileOpen;
        final backend = FakeBackend()
          ..on('PUT', _put, FakeResponse(200, photoActive()));
        final rig = PhotoRig(
          backend,
          pendingPicks: pendingPicks,
          picker: (source) async {
            whileOpen = pendingPicks.marker;
            return XFile(sourceFile());
          },
        );
        await rig.pump(tester);

        await choosePhotoAction(tester, rig.l(tester).profilePhotoChoose);
        await untilReached(tester, () => rig.account.photo != null);

        expect(whileOpen, startsWith('profilePhoto:'));
        expect(pendingPicks.marker, isNull);
      },
    );

    testWidgets('a refused picker clears the marker too', (tester) async {
      final pendingPicks = FakePendingPickStore();
      final rig = PhotoRig(
        FakeBackend(),
        pendingPicks: pendingPicks,
        picker: (_) async =>
            throw PlatformException(code: 'camera_access_denied'),
      );
      await rig.pump(tester);

      await choosePhotoAction(tester, rig.l(tester).profilePhotoTake);
      await _untilNotice(tester);

      expect(pendingPicks.marker, isNull);
    });
  });
}
