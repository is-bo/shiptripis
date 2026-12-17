/// Rule P-D: what happens to a photo action when the sign-in ends or another
/// member signs in. Nothing of A's action reaches B: no request with B's
/// bearer, no state of A's on B's screen, no file of A's kept.
///
/// The app runs as `main()` runs it, inside the member boundary over the real
/// session core, router, screens and client. Member A is sign-in `sid-a` of
/// account 42; member B is sign-in `sid-b` of account 43. Every request is
/// recorded with its bearer, so "nothing of A's was sent as B" is read off the
/// wire.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shiptrip/app/app.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/profile_photo_state.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/media/pick_guard.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/session_core.dart';
import 'package:shiptrip/data/auth_repository.dart';
import 'package:shiptrip/features/profile/profile_photo_section.dart';
import 'package:shiptrip/l10n/app_localizations_en.dart';

import 'support/fake_api.dart';
import 'support/fake_image_picker.dart';
import 'support/harness.dart';
import 'support/photo_cache.dart';
import 'support/photo_rig.dart';

final _en = LEn();

const _storageDown = FakeResponse(503, {
  'code': 'profile_photo_storage_unavailable',
});

Map<String, dynamic> _accountB({String name = 'Bilal Haddad'}) => {
  ...meFixture(id: 43),
  'full_name': name,
  'email': 'bilal@example.com',
};

/// The sign-in a request was sent as, read from its bearer; null for none.
String? _sentAs(RecordedRequest request) {
  final bearer = request.headers['Authorization'];
  return bearer is String && bearer.startsWith('Bearer ')
      ? SessionCore.sidOf(bearer.substring(7))
      : null;
}

class _IdleConnection implements NotificationSocketConnection {
  final _controller = StreamController<dynamic>();

  @override
  Stream<dynamic> get stream => _controller.stream;

  @override
  Future<void> close() async {
    if (!_controller.isClosed) await _controller.close();
  }
}

/// A file whose first `open` and `exists` wait for the test, as a read that is
/// still going when the sign-in ends would; everything else is the real file.
/// With [gatesOpen] false only `exists` waits.
class _GatedFile implements File {
  _GatedFile(
    this._inner,
    Future<void> gate,
    this._reached, {
    this.gatesOpen = true,
  }) : _gate = gate;

  final File _inner;
  final Future<void> _gate;
  final Completer<void> _reached;
  final bool gatesOpen;

  void _waiting() {
    if (!_reached.isCompleted) _reached.complete();
  }

  @override
  String get path => _inner.path;

  @override
  Future<bool> exists() async {
    _waiting();
    await _gate;
    return _inner.exists();
  }

  @override
  bool existsSync() => _inner.existsSync();

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      _inner.delete(recursive: recursive);

  @override
  void deleteSync({bool recursive = false}) =>
      _inner.deleteSync(recursive: recursive);

  @override
  Future<int> length() => _inner.length();

  @override
  int lengthSync() => _inner.lengthSync();

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async {
    if (gatesOpen) {
      _waiting();
      await _gate;
    }
    return _inner.open(mode: mode);
  }

  @override
  Stream<List<int>> openRead([int? start, int? end]) =>
      _inner.openRead(start, end);

  @override
  Future<Uint8List> readAsBytes() => _inner.readAsBytes();

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} on a gated file');
}

base class _PlainIo extends IOOverrides {}

File _realFile(String path) =>
    IOOverrides.runWithIOOverrides(() => File(path), _PlainIo());

/// One phone: its storage, its core, the server, the picker's marker and the
/// one mock camera, and how each member's container is built, as `main()`
/// builds it. [photo] is the photo the server holds for A and [photoB] the one
/// it holds for B; [nativeLaunchGate] runs the picks through the Android
/// launch gate.
class _Phone {
  _Phone({
    Map<String, dynamic>? accountA,
    ProfilePhotoPreparer? preparer,
    Map<String, dynamic>? photo,
    Map<String, dynamic>? photoB,
    FakeTokenStore? tokens,
    bool nativeLaunchGate = false,
  }) : accountA = accountA ?? meFixture(),
       tokens = tokens ?? AppTokenStore(),
       _photo = photo,
       _photoB = photoB,
       _nativeLaunchGate = nativeLaunchGate {
    this.preparer = preparer ?? preparerWriting(jpegBytes, outputs: outputs);
    storage = MemoryStorage({
      SessionCore.recordKey: signedInRecord(account: this.accountA),
    });
    backend.session = coreFor(backend, storage: storage);
    _servePhoto();
    backend
      ..emptyDiscovery()
      ..on('POST', '/api/auth/sign-out', const FakeResponse(205))
      ..on('POST', '/api/auth/sign-in', signInAnswer(user: _accountB()))
      ..fallback = _memberRead;
    imagePicker.onPick ??= (_) async => XFile(sourceFile());
  }

  final Map<String, dynamic> accountA;
  final backend = FakeBackend();
  late final MemoryStorage storage;
  final FakeTokenStore tokens;
  final settings = DeviceSettings();
  final picks = FakePendingPickStore();
  final imagePicker = FakeImagePicker();
  final outputs = <String>[];
  late final ProfilePhotoPreparer preparer;
  final bool _nativeLaunchGate;

  SessionCore get core => backend.session;

  void _servePhoto() {
    backend
      ..handle('GET', '/api/me', (r) {
        final mine = _sentAs(r) != 'sid-b';
        return FakeResponse(200, {
          ...(mine ? accountA : _accountB()),
          'photo': mine ? _photo : _photoB,
        });
      })
      ..handle('PUT', photoPut, (r) async {
        final answer = FakeResponse(200, photoActive('v2'));
        if (_sentAs(r) == 'sid-b') {
          _photoB = answer.body as Map<String, dynamic>;
        } else {
          _photo = answer.body as Map<String, dynamic>;
        }
        return answer;
      })
      ..on('DELETE', photoPut, const FakeResponse(204));
  }

  Map<String, dynamic>? _photo;
  Map<String, dynamic>? _photoB;

  ProviderContainer container() => ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(tokens),
      sessionCoreProvider.overrideWithValue(core),
      deviceSettingsProvider.overrideWithValue(settings),
      fakeApiClient(backend),
      pendingPickStoreProvider.overrideWithValue(picks),
      imagePickerProvider.overrideWithValue(imagePicker),
      profilePhotoPreparerProvider.overrideWithValue(preparer),
      if (_nativeLaunchGate)
        pickGuardProvider.overrideWith(
          (ref) => PickGuard(
            pendingPicks: picks,
            picker: imagePicker,
            nativeLaunchGate: true,
          ),
        ),
      notificationSocketProvider.overrideWith(
        (ref) =>
            NotificationSocket(connector: (_, _) async => _IdleConnection()),
      ),
    ],
  );

  Future<void> boot(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MemberBoundary(
        session: core,
        container: container,
        child: const ShipTripApp(),
      ),
    );
    await _settle(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, 5);
    });
  }

  /// Member A's sign-in ends, as the member signing out does.
  Future<void> endA() => core.end('sid-a', EndReason.signedOut);

  /// Member B signs in on the same phone, the way every sign-in control does.
  Future<void> signInB() => _signIn('sid-b', _accountB());

  /// The same member as A signs in again: a new sign-in, new credentials.
  Future<void> signInAgain() => _signIn('sid-a2', accountA);

  Future<void> _signIn(String sid, Map<String, dynamic> account) async {
    final attempt = core.reserve();
    expect(attempt, isNotNull, reason: 'a sign-in starts from signed out');
    await core.signedIn(attempt!, signInFor(sid: sid, account: account));
  }

  /// Opens Profile and brings the photo section into being.
  Future<void> openProfile(WidgetTester tester) async {
    shownContainer(tester).read(routerProvider).goNamed(Routes.profile);
    await _settle(tester);
    await tester.scrollUntilVisible(
      find.byType(ProfilePhotoAvatar),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
  }

  /// Every request sent as [sid] to one route.
  List<RecordedRequest> sentAs(String sid, String method, String path) => [
    for (final r in backend.to(method, path))
      if (_sentAs(r) == sid) r,
  ];

  static FakeResponse _memberRead(RecordedRequest r) {
    if (r.path == '/api/notifications' || r.path == '/api/deals') {
      return const FakeResponse(200, {
        'count': 0,
        'next': null,
        'previous': null,
        'results': <Object>[],
      });
    }
    if (r.path == '/api/notifications/unread-count') {
      return const FakeResponse(200, {'unread': 0});
    }
    if (r.path == '/api/discovery/profile/me') {
      return FakeResponse(200, ownProfileFixture());
    }
    if (r.path.contains('count')) {
      return const FakeResponse(200, {'count': 0});
    }
    return const FakeResponse(200, <Object>[]);
  }
}

/// A keystore whose optional phone-preference writes are refused, as one can.
class _PreferenceRefusingStore extends AppTokenStore {
  @override
  Future<void> writeLocale(String? tag) async =>
      throw PlatformException(code: 'storage');

  @override
  Future<void> writeThemeMode(String mode) async =>
      throw PlatformException(code: 'storage');
}

/// The Android launch gate's channel.
const _launchChannel = MethodChannel('wassla/pick_launch');

/// Answers `opened` and `closed`, holding `opened` until the test lets go.
void _holdLaunches(
  WidgetTester tester,
  List<String> log,
  Completer<void> hold,
) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    _launchChannel,
    (call) async {
      log.add(call.method);
      if (call.method == 'opened') await hold.future;
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _launchChannel,
      null,
    ),
  );
}

Future<void> _settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapChoose(WidgetTester tester) async {
  await choosePhotoAction(tester, _en.profilePhotoChoose);
}

void main() {
  setUp(() {
    // A successful upload leaves the avatar drawing its photo, and the default
    // image cache asks a phone for a platform directory a test runner has none.
    installPhotoCache(PhotoCacheBehavior.serve);
  });
  // ---------------------------------------------------------------------------
  group('an upload does not outlive its member', () {
    testWidgets('a sign-in while the prepared file is being read stops the '
        'request', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      await phone.openProfile(tester);
      final reached = await realCompleter<void>(tester);
      final go = await realCompleter<void>(tester);
      final container = shownContainer(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        await IOOverrides.runZoned(
          () async {
            pick = container
                .read(profilePhotoProvider.notifier)
                .pick(ImageSource.gallery);
            // The file is being read; another member's sign-in lands now.
            await reached.future;
          },
          createFile: (path) =>
              phone.outputs.isNotEmpty && path == phone.outputs.single
              ? _GatedFile(_realFile(path), go.future, reached)
              : _realFile(path),
        );
      });
      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        go.complete();
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(
        phone.backend.to('PUT', photoPut),
        isEmpty,
        reason: 'nothing sent',
      );
      expect(phone.sentAs('sid-b', 'PUT', photoPut), isEmpty);
      expect(File(phone.outputs.single).existsSync(), isFalse);
    });

    testWidgets('the client refuses a photo upload begun under an older '
        'sign-in', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      final client = shownContainer(tester).read(apiClientProvider);
      final file = sourceFile();
      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      Object? error;

      await tester.runAsync(() async {
        try {
          await AuthRepository(client).uploadPhoto(
            filePath: file,
            fileName: 'photo.jpg',
            contentType: 'image/jpeg',
          );
        } on Object catch (caught) {
          error = caught;
        }
      });

      expect(error, isA<ApiException>());
      expect(phone.backend.to('PUT', photoPut), isEmpty);
      expect(phone.sentAs('sid-b', 'PUT', photoPut), isEmpty);
    });

    testWidgets('a sign-in while the photo is being prepared sends nothing', (
      tester,
    ) async {
      final outputs = <String>[];
      final reached = await realCompleter<void>(tester);
      final go = await realCompleter<void>(tester);
      final inner = preparerWriting(jpegBytes, outputs: outputs);
      final phone = _Phone(
        preparer: (source) async {
          reached.complete();
          await go.future;
          return inner(source);
        },
      );
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        pick = shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery);
        await reached.future;
      });
      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        go.complete();
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(phone.backend.to('PUT', photoPut), isEmpty);
      expect(File(outputs.single).existsSync(), isFalse, reason: 'not leaked');
      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
      );
      expect(shownContainer(tester).read(accountProvider)?.id, 43);
      expect(shownContainer(tester).read(accountProvider)?.photo, isNull);
    });

    testWidgets('a sign-in while the upload is in flight leaves B alone', (
      tester,
    ) async {
      final held = await realCompleter<FakeResponse>(tester);
      final phone = _Phone();
      phone.backend.handle('PUT', photoPut, (_) => held.future);
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        pick = shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery);
      });
      await untilReached(
        tester,
        () => phone.backend.to('PUT', photoPut).isNotEmpty,
      );

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        // A's answer arrives late, with A's new photo.
        held.complete(FakeResponse(200, photoActive('a-photo')));
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(phone.backend.to('PUT', photoPut), hasLength(1));
      expect(phone.sentAs('sid-a', 'PUT', photoPut), hasLength(1));
      expect(phone.sentAs('sid-b', 'PUT', photoPut), isEmpty);
      final b = shownContainer(tester);
      expect(b.read(accountProvider)?.id, 43);
      expect(
        b.read(accountProvider)?.photo,
        isNull,
        reason: 'A\'s photo is not B\'s',
      );
      expect(b.read(profilePhotoProvider).picked, isNull);
      expect(b.read(profilePhotoProvider).failure, isNull);
      expect(b.read(profilePhotoProvider).busy, isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  group('the end of A\'s sign-in takes the files A\'s press made', () {
    testWidgets('a failed pick\'s prepared file is deleted at the end', (
      tester,
    ) async {
      final phone = _Phone();
      phone.backend.on('PUT', photoPut, _storageDown);
      await phone.boot(tester);
      await phone.openProfile(tester);

      await tester.runAsync(
        () => shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery),
      );
      expect(File(phone.outputs.single).existsSync(), isTrue);

      await phone.endA();
      await phone.signInB();
      await _settle(tester);

      expect(File(phone.outputs.single).existsSync(), isFalse);
      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
      );
    });

    testWidgets('signing out mid-upload waits for the upload to let go', (
      tester,
    ) async {
      final held = await realCompleter<FakeResponse>(tester);
      final phone = _Phone();
      phone.backend.handle('PUT', photoPut, (_) => held.future);
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        pick = shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery);
      });
      await untilReached(
        tester,
        () => phone.backend.to('PUT', photoPut).isNotEmpty,
      );

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      expect(
        File(phone.outputs.single).existsSync(),
        isTrue,
        reason: 'the request may still be reading it',
      );

      await tester.runAsync(() async {
        held.complete(FakeResponse(200, photoActive()));
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(
        File(phone.outputs.single).existsSync(),
        isFalse,
        reason: 'deleted once the upload had finished with it',
      );
    });
  });

  // ---------------------------------------------------------------------------
  group('a sign-out leaves nothing for the next member\'s pick', () {
    testWidgets('a sign-out while the pick is being given its marker opens no '
        'picker and leaves no marker', (tester) async {
      final hold = await realCompleter<void>(tester);
      final reached = await realCompleter<void>(tester);
      final phone = _Phone();
      phone.picks
        ..hold = hold
        ..reached = reached;
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        pick = shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery);
        await reached.future;
      });
      expect(phone.picks.marker, startsWith('profilePhoto:'));

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        hold.complete();
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(
        phone.imagePicker.picks,
        isEmpty,
        reason: 'no picker for a member who left',
      );
      expect(
        phone.picks.marker,
        isNull,
        reason: 'the pick released its marker',
      );
      expect(phone.backend.to('PUT', photoPut), isEmpty);
      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
        reason: 'the flow starts over, not stuck busy',
      );
    });

    testWidgets('a photo that arrives after the sign-in ended is deleted '
        'unseen', (tester) async {
      final open = await realCompleter<XFile?>(tester);
      final phone = _Phone();
      phone.imagePicker.onPick = (_) => open.future;
      await phone.boot(tester);
      await phone.openProfile(tester);

      await tester.runAsync(() async {
        unawaited(
          shownContainer(
            tester,
          ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery),
        );
        await untilTrue(() => phone.imagePicker.picks.isNotEmpty);
      });
      final file = sourceFile();

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        open.complete(XFile(file));
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await _settle(tester);

      expect(File(file).existsSync(), isFalse, reason: 'deleted unseen');
      expect(phone.backend.to('PUT', photoPut), isEmpty);
      expect(phone.picks.marker, isNull, reason: 'the pick still ended');

      // B's first pick meets nothing of A's: no marker, no suspicion.
      phone.imagePicker.onPick = (_) async => XFile(sourceFile());
      await phone.openProfile(tester);
      await _tapChoose(tester);
      await untilReached(
        tester,
        () => phone.backend.to('PUT', photoPut).isNotEmpty,
      );

      expect(phone.sentAs('sid-b', 'PUT', photoPut), hasLength(1));
      expect(find.text(_en.profilePhotoUncertain), findsNothing);
    });

    testWidgets(
      'a sign-out with no pick open leaves nothing for the next pick',
      (tester) async {
        final phone = _Phone();
        await phone.boot(tester);
        await phone.endA();
        await phone.signInB();
        await _settle(tester);
        await phone.openProfile(tester);

        await _tapChoose(tester);
        await untilReached(
          tester,
          () => phone.backend.to('PUT', photoPut).isNotEmpty,
        );

        expect(phone.sentAs('sid-b', 'PUT', photoPut), hasLength(1));
        expect(find.text(_en.profilePhotoUncertain), findsNothing);
      },
    );
  });

  // ---------------------------------------------------------------------------
  group('a wait on the picker or the file does not outlive the member', () {
    testWidgets('a sign-in while the picker is open: nothing is prepared or '
        'sent', (tester) async {
      final open = await realCompleter<XFile?>(tester);
      final phone = _Phone();
      phone.imagePicker.onPick = (_) => open.future;
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        pick = shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery);
        await untilTrue(() => phone.imagePicker.picks.isNotEmpty);
      });
      final file = sourceFile();

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        open.complete(XFile(file));
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(phone.outputs, isEmpty, reason: 'never prepared');
      expect(phone.backend.to('PUT', photoPut), isEmpty, reason: 'never sent');
      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
        reason: 'the flow starts over, not stuck busy',
      );
    });

    testWidgets('a sign-in while the photo is being prepared: the file goes, '
        'nothing is sent', (tester) async {
      final outputs = <String>[];
      final reached = await realCompleter<void>(tester);
      final go = await realCompleter<void>(tester);
      final phone = _Phone(
        preparer: (source) async {
          reached.complete();
          await go.future;
          return preparerWriting(jpegBytes, outputs: outputs)(source);
        },
      );
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        pick = shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery);
        await reached.future;
      });
      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        go.complete();
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(outputs, hasLength(1));
      expect(File(outputs.single).existsSync(), isFalse, reason: 'deleted');
      expect(phone.backend.to('PUT', photoPut), isEmpty);
      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
      );
    });

    testWidgets('a pick after the member signs in again works as usual', (
      tester,
    ) async {
      final phone = _Phone();
      await phone.boot(tester);
      await phone.endA();
      await phone.signInAgain();
      await _settle(tester);
      await phone.openProfile(tester);

      await _tapChoose(tester);
      await untilReached(
        tester,
        () => phone.backend.to('PUT', photoPut).isNotEmpty,
      );
      await untilReached(
        tester,
        () => shownContainer(tester).read(accountProvider)?.photo != null,
      );

      expect(phone.sentAs('sid-a2', 'PUT', photoPut), hasLength(1));
      expect(phone.sentAs('sid-a', 'PUT', photoPut), isEmpty);
    });

    testWidgets('a failed upload whose file check is overtaken by a sign-in '
        'writes nothing', (tester) async {
      final reached = await realCompleter<void>(tester);
      final go = await realCompleter<void>(tester);
      final phone = _Phone();
      phone.backend.on('PUT', photoPut, _storageDown);
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        await IOOverrides.runZoned(
          () async {
            pick = shownContainer(
              tester,
            ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery);
            // The server refused with a retryable answer; the flow is now
            // asking whether the file is still there.
            await untilTrue(() => phone.backend.to('PUT', photoPut).isNotEmpty);
            await reached.future;
          },
          createFile: (path) =>
              phone.outputs.isNotEmpty && path == phone.outputs.single
              ? _GatedFile(
                  _realFile(path),
                  go.future,
                  reached,
                  gatesOpen: false,
                )
              : _realFile(path),
        );
      });
      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        go.complete();
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
        reason: 'no retry notice for a flow that is no longer the member\'s',
      );
      expect(File(phone.outputs.single).existsSync(), isFalse);
      expect(
        phone.backend.to('PUT', photoPut),
        hasLength(1),
        reason: 'sent once',
      );
    });
  });

  // ---------------------------------------------------------------------------
  group('a retry belongs to the sign-in that prepared the photo', () {
    Future<_Phone> failingPhone(WidgetTester tester) async {
      final phone = _Phone();
      phone.backend.on('PUT', photoPut, _storageDown);
      await phone.boot(tester);
      await phone.openProfile(tester);
      await tester.runAsync(
        () => shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery),
      );
      expect(
        shownContainer(tester).read(profilePhotoProvider).failure,
        ProfilePhotoFailure.storageUnavailable,
      );
      expect(phone.backend.to('PUT', photoPut), hasLength(1));
      return phone;
    }

    testWidgets(
      'B\'s sign-in: A\'s file is not offered and nothing is re-sent',
      (tester) async {
        final phone = await failingPhone(tester);
        await phone.endA();
        await phone.signInB();
        await _settle(tester);
        await phone.openProfile(tester);

        expect(find.text(_en.actionRetry), findsNothing);
        expect(
          shownContainer(tester).read(profilePhotoProvider).picked,
          isNull,
        );
        expect(
          File(phone.outputs.single).existsSync(),
          isFalse,
          reason: 'A\'s prepared file is deleted',
        );
        expect(
          phone.backend.to('PUT', photoPut),
          hasLength(1),
          reason: 'never re-sent',
        );
        expect(phone.sentAs('sid-b', 'PUT', photoPut), isEmpty);
      },
    );

    testWidgets('the same member\'s new sign-in: the retry is gone too', (
      tester,
    ) async {
      final phone = await failingPhone(tester);
      await phone.endA();
      await phone.signInAgain();
      await _settle(tester);
      await phone.openProfile(tester);

      expect(find.text(_en.actionRetry), findsNothing);
      expect(shownContainer(tester).read(profilePhotoProvider).picked, isNull);
      expect(File(phone.outputs.single).existsSync(), isFalse);
      expect(phone.backend.to('PUT', photoPut), hasLength(1));
    });
  });

  // ---------------------------------------------------------------------------
  group('a press does not outlive its member', () {
    testWidgets('a press while A is being replaced by B opens no picker and '
        'sends nothing', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      await phone.openProfile(tester);
      await openPhotoSheet(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.descendant(
            of: photoSheet,
            matching: find.text(_en.profilePhotoChoose),
          ),
        ),
      );

      await phone.endA();
      await phone.signInB();
      await tester.pump();
      await gesture.up();
      await _settle(tester);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await _settle(tester);

      expect(
        phone.imagePicker.picks,
        isEmpty,
        reason: 'no picker for A under B\'s sign-in',
      );
      expect(phone.backend.to('PUT', photoPut), isEmpty);
    });

    testWidgets('a press on A\'s Dismiss after A\'s sign-in ended removes '
        'nothing', (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final phone = _Phone(
        accountA: {...meFixture(), 'photo': photoRemoved()},
        photo: photoRemoved(),
        photoB: photoActive('v-b'),
      );
      await phone.boot(tester);
      await phone.openProfile(tester);
      await tester.ensureVisible(find.text(_en.profilePhotoDismiss));
      await tester.pump();
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(_en.profilePhotoDismiss)),
      );

      await phone.endA();
      await phone.signInB();
      await tester.pump();
      await gesture.up();
      await _settle(tester);

      expect(phone.backend.to('DELETE', photoPut), isEmpty);
      expect(phone.sentAs('sid-b', 'DELETE', photoPut), isEmpty);
      final b = shownContainer(tester);
      expect(b.read(accountProvider)?.id, 43);
      expect(
        b.read(accountProvider)?.photo?.version,
        'v-b',
        reason: 'B kept their photo',
      );
      expect(find.text(_en.profilePhotoWassla), findsNothing);
    });

    testWidgets('a press on A\'s Remove after A\'s sign-in ended opens no '
        'dialog and removes nothing', (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final phone = _Phone(
        accountA: {...meFixture(), 'photo': photoActive('v-a')},
        photo: photoActive('v-a'),
        photoB: photoActive('v-b'),
      );
      await phone.boot(tester);
      await phone.openProfile(tester);
      await openPhotoSheet(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(
          find.descendant(
            of: photoSheet,
            matching: find.text(_en.profilePhotoRemove),
          ),
        ),
      );

      await phone.endA();
      await phone.signInB();
      await tester.pump();
      await gesture.up();
      await _settle(tester);

      expect(find.byType(AlertDialog), findsNothing);
      expect(phone.backend.to('DELETE', photoPut), isEmpty);
      expect(
        shownContainer(tester).read(accountProvider)?.photo?.version,
        'v-b',
      );
    });
  });

  // ---------------------------------------------------------------------------
  group('a dialog or a sheet does not outlive its member', () {
    testWidgets('a removal confirmed after A\'s sign-in ended removes nothing '
        'and is not a success', (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final phone = _Phone(
        accountA: {...meFixture(), 'photo': photoActive('v-a')},
        photo: photoActive('v-a'),
      );
      await phone.boot(tester);
      await phone.openProfile(tester);
      await choosePhotoAction(tester, _en.profilePhotoRemove);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget, reason: 'A\'s dialog');

      await phone.endA();
      await phone.signInB();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(_en.profilePhotoRemove),
        ),
      );
      await tester.pump();
      await _settle(tester);

      expect(
        phone.backend.to('DELETE', photoPut),
        isEmpty,
        reason: 'nothing was sent',
      );
      expect(
        find.text(_en.profilePhotoRemoved),
        findsNothing,
        reason: 'and the screen does not claim a removal',
      );
    });

    testWidgets('a source sheet open at the end of A\'s sign-in opens no '
        'picker and throws nothing', (tester) async {
      installPhotoCache(PhotoCacheBehavior.serve);
      final phone = _Phone(
        accountA: {...meFixture(), 'photo': photoActive('v-a')},
        photo: photoActive('v-a'),
      );
      await phone.boot(tester);
      await phone.openProfile(tester);
      await openPhotoSheet(tester);
      expect(
        find.descendant(
          of: photoSheet,
          matching: find.text(_en.profilePhotoChoose),
        ),
        findsOneWidget,
        reason: 'sheet',
      );

      await phone.endA();
      await phone.signInB();
      await _settle(tester);

      expect(tester.takeException(), isNull);
      expect(phone.imagePicker.picks, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  group('a pick or a removal in flight when the member leaves', () {
    testWidgets('a sign-out while the opening is announced opens no picker', (
      tester,
    ) async {
      final log = <String>[];
      final hold = await realCompleter<void>(tester);
      _holdLaunches(tester, log, hold);
      final phone = _Phone(nativeLaunchGate: true);
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<bool> pick;

      await tester.runAsync(() async {
        pick = pickPhoto(shownContainer(tester), ImageSource.gallery);
        await untilTrue(() => log.contains('opened'));
      });

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        hold.complete();
        expect(await pick, isFalse);
      });
      await _settle(tester);

      expect(log, ['opened', 'closed'], reason: 'the launch was ended');
      expect(
        phone.imagePicker.picks,
        isEmpty,
        reason: 'no picker for a member who left',
      );
      expect(phone.picks.marker, isNull, reason: 'the marker was released');
      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
      );
    });

    testWidgets('a removal in flight at the end of A\'s sign-in leaves B\'s '
        'controls usable', (tester) async {
      final held = await realCompleter<FakeResponse>(tester);
      final phone = _Phone();
      phone.backend.handle('DELETE', photoPut, (_) => held.future);
      await phone.boot(tester);
      await phone.openProfile(tester);
      late Future<ProfilePhotoRemoval> removal;
      await tester.runAsync(() async {
        removal = removeOwnPhoto(shownContainer(tester));
      });
      await untilReached(
        tester,
        () => phone.backend.to('DELETE', photoPut).isNotEmpty,
      );

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await tester.runAsync(() async {
        held.complete(const FakeResponse(204));
        final answer = await removal;
        expect(answer.isStale, isTrue);
        expect(answer.isDone, isFalse);
      });
      await _settle(tester);

      expect(phone.backend.to('DELETE', photoPut), hasLength(1));
      expect(phone.sentAs('sid-b', 'DELETE', photoPut), isEmpty);
      final b = shownContainer(tester).read(profilePhotoProvider);
      expect(b.busy, isFalse, reason: 'the controls are usable again');
      expect(b.removing, isFalse);
    });
  });

  // ---------------------------------------------------------------------------
  group('the member who follows', () {
    testWidgets('B can use the photo flow once the sign-in settled', (
      tester,
    ) async {
      final phone = _Phone();
      await phone.boot(tester);
      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await phone.openProfile(tester);

      await _tapChoose(tester);
      await untilReached(
        tester,
        () => phone.backend.to('PUT', photoPut).isNotEmpty,
      );

      expect(phone.sentAs('sid-b', 'PUT', photoPut), hasLength(1));
      expect(phone.sentAs('sid-a', 'PUT', photoPut), isEmpty);
    });

    testWidgets('signing in as someone else starts from nothing', (
      tester,
    ) async {
      final phone = _Phone();
      phone.backend.on('PUT', photoPut, _storageDown);
      await phone.boot(tester);
      await phone.openProfile(tester);
      await tester.runAsync(
        () => shownContainer(
          tester,
        ).read(profilePhotoProvider.notifier).pick(ImageSource.gallery),
      );
      expect(
        shownContainer(tester).read(profilePhotoProvider).picked,
        isNotNull,
      );

      await phone.endA();
      await phone.signInB();
      await _settle(tester);

      expect(
        shownContainer(tester).read(profilePhotoProvider),
        const ProfilePhotoState(),
        reason: 'picked and failure of A are not B\'s',
      );
    });

    testWidgets('a refused phone-preference write does not undo the sign-in', (
      tester,
    ) async {
      final phone = _Phone(tokens: _PreferenceRefusingStore());
      await phone.boot(tester);
      await phone.endA();
      await _settle(tester);

      // The guest signs in the way the sign-in screen does.
      unawaited(
        shownContainer(tester)
            .read(sessionProvider.notifier)
            .signIn(email: 'b@example.test', password: 'password-b'),
      );
      await _settle(tester);
      await phone.openProfile(tester);
      await _tapChoose(tester);
      await untilReached(
        tester,
        () => phone.backend.to('PUT', photoPut).isNotEmpty,
      );

      expect(phone.core.current?.sid, 'sid-b');
      expect(shownContainer(tester).read(accountProvider)?.id, 43);
      expect(phone.sentAs('sid-b', 'PUT', photoPut), hasLength(1));
    });
  });
}
