/// Rule S-4: the member's screens end with the member's session (brief
/// S1-B). The app runs here as `main()` runs it: inside the member boundary,
/// over the real session core, router, screens, client and sockets, with the
/// server in memory.
///
/// Member A is sign-in `sid-a` of account 42; member B is sign-in `sid-b` of
/// account 43. Every request is recorded with its bearer, so "nothing of A
/// is sent as B" is read off the wire.
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/api/api_client.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/auth/social_sign_in.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/pending_pick_store.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/session_core.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/features/auth/account_gate.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/kyc/kyc_screen.dart';
import 'package:shiptrip/features/profile/dzd_setup_screen.dart';
import 'package:shiptrip/l10n/app_localizations_en.dart';

import 'phase8fh6b_payout_screens_test.dart'
    show payoutHistoryFixture, payoutMethodsFixture;
import 'support/fake_api.dart';
import 'support/fake_social_sign_in.dart';
import 'support/harness.dart';

final _en = LEn();

Map<String, dynamic> _accountA({String name = 'Amina Bouzid'}) => {
  ...meFixture(),
  'full_name': name,
};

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
  bool closed = false;

  @override
  Stream<dynamic> get stream => _controller.stream;

  @override
  Future<void> close() async {
    closed = true;
    if (!_controller.isClosed) await _controller.close();
  }
}

/// One phone: its storage, its core, the server, and how each member's
/// container is built, as `main()` builds it.
class _Phone {
  _Phone({bool member = true, Map<String, dynamic>? accountA, this.social}) {
    final a = accountA ?? _accountA();
    storage = MemoryStorage({
      if (member) SessionCore.recordKey: signedInRecord(account: a),
    });
    backend.session = coreFor(backend, storage: storage);
    backend
      ..emptyDiscovery()
      ..handle(
        'GET',
        '/api/me',
        (r) => FakeResponse(200, _sentAs(r) == 'sid-b' ? _accountB() : a),
      )
      ..on('POST', '/api/auth/sign-out', const FakeResponse(205))
      ..on('POST', '/api/auth/sign-in', signInAnswer(user: _accountB()))
      ..fallback = _memberRead;
  }

  final backend = FakeBackend();
  late final MemoryStorage storage;
  final SocialSignIn? social;
  final tokens = FakeTokenStore();
  final settings = DeviceSettings();
  final connections = <_IdleConnection>[];

  SessionCore get core => backend.session;

  ProviderContainer container() => ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(tokens),
      sessionCoreProvider.overrideWithValue(core),
      deviceSettingsProvider.overrideWithValue(settings),
      fakeApiClient(backend),
      // The pickers of the app keep their marker in the phone's storage; a
      // test runner has none.
      pendingPickStoreProvider.overrideWithValue(FakePendingPickStore()),
      if (social case final social?)
        socialSignInProvider.overrideWithValue(social),
      notificationSocketProvider.overrideWith(
        (ref) => NotificationSocket(
          connector: (_, _) async {
            final connection = _IdleConnection();
            connections.add(connection);
            return connection;
          },
        ),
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

  /// Member B signs in on the same phone, the way every sign-in control
  /// does: one attempt, then the sign-in the server issued.
  Future<void> signInB() async {
    final attempt = core.reserve();
    expect(attempt, isNotNull, reason: 'B starts from signed out');
    await core.signedIn(
      attempt!,
      signInFor(sid: 'sid-b', account: _accountB()),
    );
  }

  /// Every request sent as [sid] since the test started.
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

Future<void> _settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(AppTextField)),
  matching: find.byType(TextFormField),
);

Future<void> _open(WidgetTester tester, String location) async {
  unawaited(shownContainer(tester).read(routerProvider).push<void>(location));
  await _settle(tester);
}

/// The image picker's platform side, answering when the test says so.
class _Picker {
  _Picker() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) {
          final answer = Completer<Object?>();
          pending.add(answer);
          return answer.future;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, null),
    );
  }

  static const _channel = MethodChannel('plugins.flutter.io/image_picker');
  final pending = <Completer<Object?>>[];
}

void main() {
  // -------------------------------------------------------------------------
  // Plan Appendix A, P3B round 8, blocker 1: pointer down on A's control, a
  // rebuild publishes B, the release runs B's callback.
  group('S-4: a gesture does not outlive its member', () {
    testWidgets('pointer down on A\'s email-language row, A ends, B signs in, '
        'pointer up: nothing runs', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      await _open(tester, '/profile/language');

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Français').last),
      );
      await phone.endA();
      await phone.signInB();
      await tester.pump();
      await gesture.up();
      await _settle(tester);

      expect(phone.backend.to('PATCH', '/api/me'), isEmpty);
    });

    testWidgets('pointer down on A\'s public-profile consent, A ends, B signs '
        'in, pointer up: nothing runs', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      await _open(tester, '/profile/public');

      final gesture = await tester.startGesture(
        tester.getCenter(find.text(_en.publicShowSwitch)),
      );
      await phone.endA();
      await phone.signInB();
      await tester.pump();
      await gesture.up();
      await _settle(tester);

      expect(phone.backend.to('PUT', '/api/discovery/profile/me'), isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  // Plan Appendix A, P3B round 8, blocker 3: the name draft and the language
  // retry take their scope when submitted.
  group('S-4: nothing of A\'s screens is in B\'s', () {
    testWidgets('a dialog, a sheet and a name draft at A\'s end: after B signs '
        'in none of them is there, and the draft is never sent', (
      tester,
    ) async {
      final phone = _Phone(accountA: _accountA(name: ''));
      await phone.boot(tester);
      await _open(tester, '/auth/name');
      await tester.enterText(find.byType(TextField), 'Draft of A');
      final context = tester.element(find.text(_en.accountNameLabel));
      unawaited(
        showModalBottomSheet<void>(
          context: context,
          builder: (_) => const Text('Sheet of A'),
        ),
      );
      await _settle(tester, 5);
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(content: Text('Dialog of A')),
        ),
      );
      await _settle(tester, 5);
      expect(find.text('Dialog of A'), findsOneWidget);

      await phone.endA();
      await phone.signInB();
      await _settle(tester);

      expect(find.text('Draft of A'), findsNothing);
      expect(find.text('Sheet of A'), findsNothing);
      expect(find.text('Dialog of A'), findsNothing);
      final continueButton = find.text(_en.actionContinue);
      if (continueButton.evaluate().isNotEmpty) {
        await tester.tap(continueButton.first);
        await _settle(tester);
      }
      expect(
        phone.backend
            .to('PATCH', '/api/me')
            .where((r) => r.body['full_name'] == 'Draft of A'),
        isEmpty,
      );
    });

    testWidgets('A\'s failed language save, A ends, B signs in: there is no '
        'Retry, and nothing is sent as B', (tester) async {
      final phone = _Phone();
      phone.backend.on(
        'PATCH',
        '/api/me',
        const FakeResponse(500, {'code': 'server_error'}),
      );
      await phone.boot(tester);
      await _open(tester, '/profile/language');
      await tester.tap(find.text('Français').last);
      await _settle(tester);
      expect(find.text(_en.actionRetry), findsOneWidget);
      expect(phone.sentAs('sid-a', 'PATCH', '/api/me'), hasLength(1));

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      final retry = find.text(_en.actionRetry);
      if (retry.evaluate().isNotEmpty) {
        await tester.tap(retry);
        await _settle(tester);
      }

      expect(phone.sentAs('sid-b', 'PATCH', '/api/me'), isEmpty);
    });

    testWidgets('the cheque photo and form of A, A ends, B signs in: the '
        'screen is gone and nothing is uploaded', (tester) async {
      final picker = _Picker();
      final phone = _Phone();
      phone.backend.on(
        'GET',
        '/api/payouts/methods',
        FakeResponse(200, payoutMethodsFixture()),
      );
      await phone.boot(tester);
      await _open(tester, '/profile/payout-methods/dzd');
      expect(find.byType(DzdSetupScreen), findsOneWidget);
      await tester.ensureVisible(find.text(_en.dzdChequeAddPhoto).first);
      await tester.tap(find.text(_en.dzdChequeAddPhoto).first);
      await _settle(tester, 5);
      await tester.tap(find.text(_en.requestItemPhotoFromGallery));
      await _settle(tester, 5);
      picker.pending.single.complete('/tmp/cheque-of-a.jpg');
      await _settle(tester, 5);

      await phone.endA();
      await phone.signInB();
      await _settle(tester);

      expect(find.byType(DzdSetupScreen), findsNothing);
      expect(
        phone.backend.requests.where(
          (r) => r.method == 'POST' && r.path.contains('payout'),
        ),
        isEmpty,
      );
    });

    testWidgets(
      'ending a sign-in removes the parcel draft before the next member posts',
      (tester) async {
        final phone = _Phone();
        await phone.boot(tester);
        final id = phone.core.current!.account.id;
        await phone.tokens.writeRequestDraft(id, 'private draft');
        await phone.endA();
        await phone.signInB();
        await _settle(tester);
        expect(await phone.tokens.readRequestDraft(id), isNull);
      },
    );

    testWidgets('a late payout page of A cannot appear in B’s payout history', (
      tester,
    ) async {
      final phone = _Phone();
      final lateA = Completer<FakeResponse>();
      final rows = payoutHistoryFixture()['results'] as List;
      phone.backend.handle('GET', '/api/payouts', (request) {
        if (_sentAs(request) == 'sid-b') {
          expect(request.query['page'], 1);
          return FakeResponse(200, {
            'results': [rows.last],
          });
        }
        expect(_sentAs(request), 'sid-a');
        return request.query['page'] == 2
            ? lateA.future
            : FakeResponse(200, {
                'next': 'https://example.test/api/payouts?page=2',
                'results': [rows.first],
              });
      });
      await phone.boot(tester);
      await _open(tester, '/profile/payouts');
      expect(find.text('€45.00'), findsOneWidget);
      await tester.tap(find.text(_en.payoutHistoryLoadMore));
      await _settle(tester, 5);
      final aPageTwo = phone.sentAs('sid-a', 'GET', '/api/payouts').last;
      expect(aPageTwo.query['page'], 2);
      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      await _open(tester, '/profile/payouts');
      // B's complete history shows the protection amount in the overview and
      // on its row; A's paid amount appears nowhere.
      expect(find.text('€30.00'), findsNWidgets(2));
      expect(find.text('€45.00'), findsNothing);
      lateA.complete(
        FakeResponse(200, {
          'results': [rows.first],
        }),
      );
      await _settle(tester);
      expect(find.text('€30.00'), findsNWidgets(2));
      expect(find.text('€45.00'), findsNothing);
      expect(aPageTwo.cancelled, true);
    });
  });

  // -------------------------------------------------------------------------
  group('S-4: what returns into a tree that has gone is dropped', () {
    testWidgets('a KYC photo the picker returns after A ended is dropped', (
      tester,
    ) async {
      final picker = _Picker();
      final phone = _Phone(
        accountA: {
          ..._accountA(),
          'is_kyc_verified': false,
          'kyc_status': 'unverified',
        },
      );
      await phone.boot(tester);
      await _open(tester, '/kyc');
      expect(find.byType(KycScreen), findsOneWidget);
      await tester.ensureVisible(find.text(_en.kycAddPhoto).first);
      await tester.tap(find.text(_en.kycAddPhoto).first);
      await _settle(tester, 5);
      expect(picker.pending, hasLength(1));

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      picker.pending.single.complete('/tmp/front-of-a.jpg');
      await _settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(KycScreen), findsNothing);
      expect(
        phone.backend.requests.where((r) => r.path.contains('kyc')),
        isEmpty,
      );
    });

    testWidgets('A\'s account deletion answered after B signed in: B stays '
        'signed in', (tester) async {
      final phone = _Phone();
      final answer = Completer<FakeResponse>();
      phone.backend
        ..on(
          'GET',
          '/api/me/deletion',
          const FakeResponse(200, {
            'blockers': <String>[],
            'password_required': false,
            'apple_authorization_required': false,
          }),
        )
        ..handle('POST', '/api/me/deletion', (_) => answer.future);
      await phone.boot(tester);
      await _open(tester, '/profile/delete-account');
      await tester.tap(find.text(_en.deleteAccountAction));
      await _settle(tester, 5);
      await tester.tap(find.text(_en.deleteAccountConfirm).last);
      await _settle(tester, 5);
      expect(phone.backend.to('POST', '/api/me/deletion'), hasLength(1));

      await phone.endA();
      await phone.signInB();
      await _settle(tester);
      answer.complete(const FakeResponse(204, <String, dynamic>{}));
      await _settle(tester);

      expect(phone.core.current?.sid, 'sid-b');
      expect(phone.core.notice, isNull);
      expect(
        shownContainer(tester).read(sessionProvider),
        isA<SessionSignedIn>(),
      );
    });

    testWidgets('A\'s controller, signing out or deleting after B signed '
        'in, ends nothing', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      final session = shownContainer(tester).read(sessionProvider.notifier);

      await phone.endA();
      await phone.signInB();
      await session.signOut();
      await session.accountDeleted();
      await _settle(tester);

      expect(phone.core.current?.sid, 'sid-b');
    });

    testWidgets('an old client and an old ref after the end get "session '
        'ended", and nothing is sent', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      final old = shownContainer(tester);
      final client = old.read(apiClientProvider);
      final sent = phone.backend.requests.length;

      await phone.endA();
      await phone.signInB();
      // Before the frame that removes A's tree, and after it.
      await expectLater(
        client.getObject('/api/one'),
        throwsA(isA<SessionEnded>()),
      );
      await expectLater(
        old.read(apiClientProvider).postVoid('/api/one'),
        throwsA(isA<SessionEnded>()),
      );
      await _settle(tester);
      await expectLater(
        client.getObject('/api/one'),
        throwsA(isA<SessionEnded>()),
      );
      expect(() => old.read(apiClientProvider), throwsStateError);

      expect(
        phone.backend.requests.skip(sent).where((r) => r.path == '/api/one'),
        isEmpty,
      );
    });

    testWidgets('an answer to A\'s request that lands after the end is '
        'dropped', (tester) async {
      final phone = _Phone();
      final answer = Completer<FakeResponse>();
      phone.backend.handle('GET', '/api/one', (_) => answer.future);
      await phone.boot(tester);
      Object? outcome;
      shownContainer(tester)
          .read(apiClientProvider)
          .getObject('/api/one')
          .then<void>(
            (_) => outcome = 'the answer',
            onError: (Object error) => outcome = error,
          );
      await _settle(tester);
      expect(phone.backend.to('GET', '/api/one'), hasLength(1));

      await phone.endA();
      answer.complete(const FakeResponse(200, {'of': 'A'}));
      await _settle(tester);
      expect(outcome, isA<SessionEnded>());
    });

    testWidgets('an open socket at A\'s end closes and does not reconnect', (
      tester,
    ) async {
      final phone = _Phone();
      await phone.boot(tester);
      expect(phone.connections, isNotEmpty);
      final opened = phone.connections.length;

      await phone.endA();
      await _settle(tester);
      // Long past every backoff.
      await tester.pump(const Duration(minutes: 2));
      await _settle(tester);

      expect(phone.connections.take(opened).every((c) => c.closed), isTrue);
      expect(phone.connections, hasLength(opened), reason: 'no reconnect');
      expect(
        shownContainer(tester).read(sessionProvider),
        isA<SessionSignedOut>(),
      );
    });
  });

  // -------------------------------------------------------------------------
  group('S-4: the boundary', () {
    testWidgets('the old container is disposed without the signed-out state '
        'being published into it', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      final old = shownContainer(tester);
      final shown = <SessionState>[];
      old.listen(sessionProvider, (_, next) => shown.add(next));

      await phone.endA();
      await _settle(tester);

      expect(shown, isEmpty);
      expect(() => old.read(sessionProvider), throwsStateError);
      expect(identical(shownContainer(tester), old), isFalse);
      expect(
        shownContainer(tester).read(sessionProvider),
        isA<SessionSignedOut>(),
      );
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('language and theme are identical on the frame before and '
        'after the reset', (tester) async {
      final phone = _Phone();
      await phone.boot(tester);
      shownContainer(
        tester,
      ).read(localeProvider.notifier).set(const Locale('ar'));
      shownContainer(
        tester,
      ).read(themeModeProvider.notifier).set(ThemeMode.dark);
      await _settle(tester, 5);
      BuildContext screen() => tester.element(find.byType(HomeScreen));
      expect(Localizations.localeOf(screen()), const Locale('ar'));
      expect(Theme.of(screen()).brightness, Brightness.dark);

      await phone.endA();
      await tester.pump();

      expect(Localizations.localeOf(screen()), const Locale('ar'));
      expect(Theme.of(screen()).brightness, Brightness.dark);
      await _settle(tester);
    });

    testWidgets('"sign in to continue" resumes only the flow that asked; a '
        'guest\'s client kept from before fails with "session ended"', (
      tester,
    ) async {
      final phone = _Phone(member: false);
      await phone.boot(tester);
      final guest = shownContainer(tester);
      final guestClient = guest.read(apiClientProvider);

      final answer = ensureAccount(
        tester.element(find.byType(HomeScreen)),
        AccountReason.postRequest,
      );
      await _settle(tester);
      await tester.tap(
        find.widgetWithText(AppButton, _en.accountGateHaveAccount),
      );
      await _settle(tester);
      await tester.enterText(_field(_en.authEmail), 'bilal@example.com');
      await tester.enterText(_field(_en.authPassword), 'correct horse battery');
      await tester.tap(find.widgetWithText(AppButton, _en.authSignIn));
      await _settle(tester);

      expect(await answer, isTrue);
      expect(
        identical(shownContainer(tester), guest),
        isTrue,
        reason: 'same tree',
      );
      expect(phone.core.current?.sid, 'sid-b');
      await expectLater(
        guestClient.getObject('/api/one'),
        throwsA(isA<SessionEnded>()),
      );
      expect(phone.backend.to('GET', '/api/one'), isEmpty);
      expect(guest.read(apiClientProvider), isNot(same(guestClient)));
    });
  });

  // -------------------------------------------------------------------------
  group('the sign-in controls read the core', () {
    Future<void> fillSignIn(WidgetTester tester) async {
      await tester.enterText(_field(_en.authEmail), 'bilal@example.com');
      await tester.enterText(_field(_en.authPassword), 'correct horse battery');
    }

    testWidgets('tokens issued and not saved: the password screen says so, '
        'translated', (tester) async {
      final phone = _Phone(member: false);
      await phone.boot(tester);
      await _open(tester, '/auth/sign-in');
      await fillSignIn(tester);
      phone.storage.writeError = Exception('keystore');

      await tester.tap(find.widgetWithText(AppButton, _en.authSignIn));
      await _settle(tester);

      expect(find.text(_en.stateSessionNotSavedBody), findsOneWidget);
      expect(phone.core.current, isNull);
      expect(phone.core.busy, isFalse);
    });

    testWidgets('one busy state: while the password sign-in waits, Google and '
        'Apple show it and start nothing', (tester) async {
      final social = FakeSocialSignIn();
      final phone = _Phone(member: false, social: social);
      final answer = Completer<FakeResponse>();
      phone.backend.handle('POST', '/api/auth/sign-in', (_) => answer.future);
      await phone.boot(tester);
      await _open(tester, '/auth/sign-in');
      await fillSignIn(tester);

      await tester.tap(find.widgetWithText(AppButton, _en.authSignIn));
      await tester.pump();
      expect(phone.core.busy, isTrue);
      expect(
        find.byWidgetPredicate(
          (w) => w is AppButton && w.label == _en.authSignIn && w.isLoading,
        ),
        findsOneWidget,
      );
      final spinners = find.byType(CircularProgressIndicator);
      expect(spinners, findsNWidgets(3), reason: 'password, Apple, Google');
      for (var i = 0; i < 3; i++) {
        await tester.tap(spinners.at(i), warnIfMissed: false);
      }
      await tester.pump();
      expect(social.googleCalls + social.appleCalls, 0);

      answer.complete(signInAnswer(user: _accountB()));
      await _settle(tester);
      expect(phone.core.current?.sid, 'sid-b');
      expect(phone.core.busy, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  group('mechanical checks', () {
    Iterable<File> libFiles() => Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));

    test(
      'no top-level GlobalKey in lib: a key lives in its member\'s tree',
      () {
        final global = RegExp(
          r'^(?:final|var|const|late)\b.*GlobalKey|\bstatic\b.*GlobalKey',
          multiLine: true,
        );
        expect([
          for (final file in libFiles())
            if (global.hasMatch(file.readAsStringSync())) file.path,
        ], isEmpty);
      },
    );

    test('no mutating call into the core without a sid', () {
      final core = File(
        'lib/core/session/session_core.dart',
      ).readAsStringSync();
      // A sign-in is changed only by naming it; a new one only by its attempt.
      for (final signature in [
        'Future<bool> replaceTokens(\n    String sid,',
        'Future<void> updateAccount(String sid,',
        'Future<void> end(String sid,',
        'Future<void> signedIn(SignInAttempt attempt,',
      ]) {
        expect(core, contains(signature));
      }
      // And the sid a caller names is its own, never "whoever is current".
      final call = RegExp(
        r'\.(?:end|updateAccount|replaceTokens)\(\s*([^,]+),',
      );
      for (final file in libFiles()) {
        if (file.path.endsWith('session_core.dart')) continue;
        for (final match in call.allMatches(file.readAsStringSync())) {
          expect(
            match[1],
            isNot(contains('current')),
            reason: '${file.path} ends or changes whoever is signed in now',
          );
        }
      }
    });
  });

  // -------------------------------------------------------------------------
  group('S-4: a socket takes its token through the client of its sign-in', () {
    test(
      'the bearer of a client is its own sign-in\'s, and none after it',
      () async {
        final backend = FakeBackend();
        await backend.session.load();
        final client = apiClientFor(backend);
        expect(client.bearer, fakeToken('sid-a', 'access'));
        await backend.session.end('sid-a', EndReason.signedOut);
        expect(client.bearer, isNull);
        expect(ApiClient(session: backend.session, sid: null).bearer, isNull);
      },
    );
  });

  group('S-4: a request cut off at the end', () {
    test('a write cut off after the end, as its container closes, fails with '
        '"session ended"', () async {
      final backend = FakeBackend()
        ..on('POST', '/api/auth/sign-out', const FakeResponse(205));
      final cut = Completer<void>();
      backend.handle('POST', '/api/one', (r) async {
        await cut.future;
        throw DioException(
          requestOptions: RequestOptions(path: r.path),
          type: DioExceptionType.connectionError,
        );
      });
      await backend.session.load();
      final write = apiClientFor(backend).postVoid('/api/one');
      while (backend.requests.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }

      await backend.session.end('sid-a', EndReason.signedOut);
      cut.complete();
      await expectLater(write, throwsA(isA<SessionEnded>()));
    });
  });
}
