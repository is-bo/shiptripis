/// A1: the Terms box, the Terms screen, and the one redirect that holds a
/// member there until the published Terms are accepted.
///
/// The app is booted the way `main()` runs it, over a fake server, so the
/// assertions are about the JSON that would reach Django and the route the
/// real router settles on.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/auth/social_sign_in.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/session_core.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/domain/account.dart';
import 'package:shiptrip/features/auth/sign_up_screen.dart';
import 'package:shiptrip/features/auth/terms_screen.dart';
import 'package:shiptrip/features/auth/verify_email_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';
import 'support/fake_social_sign_in.dart';
import 'support/harness.dart';

final L _en = lookupL(const Locale('en'));
final L _ar = lookupL(const Locale('ar'));

class _Store extends FakeTokenStore {
  _Store({super.locale});

  @override
  Future<String> readOrCreateInstallationId() async => 'installation';

  @override
  Future<String?> readPendingPushToken() async => null;

  @override
  Future<void> writePendingPushToken(String? token) async {}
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

/// The fake server's view of one member. [termsAccepted] moves when the
/// member accepts, as the real row does.
class _Server {
  _Server({this.termsAccepted = true}) {
    backend
      ..emptyDiscovery()
      ..handle('GET', '/api/me', (_) => FakeResponse(200, _me()))
      ..handle(
        'POST',
        '/api/auth/sign-up',
        (_) => FakeResponse(201, {
          'access': fakeToken('sid-b', 'access'),
          'refresh': fakeToken('sid-b'),
          'user': meFixture(),
        }),
      )
      ..handle(
        'POST',
        '/api/auth/oauth/google',
        (_) => signInAnswer(user: meFixture()),
      )
      ..handle(
        'POST',
        '/api/auth/oauth/apple',
        (_) => signInAnswer(user: meFixture()),
      )
      ..handle('POST', '/api/me/terms', (_) {
        termsAccepted = true;
        return FakeResponse(200, _me());
      })
      ..on('POST', '/api/auth/sign-out', const FakeResponse(200, {}))
      ..fallback = _memberRead;
  }

  final backend = FakeBackend();
  bool termsAccepted;

  Map<String, dynamic> _me() => meFixture(termsAccepted: termsAccepted);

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
    if (r.path.contains('count')) {
      return const FakeResponse(200, {'count': 0});
    }
    return const FakeResponse(200, <Object>[]);
  }

  List<RecordedRequest> posts(String path) => backend.to('POST', path);
}

Future<void> _settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Boots the real app, the way `main` does, for a guest or for a member
/// whose stored account has [storedTermsAccepted].
Future<ProviderContainer> _boot(
  WidgetTester tester,
  _Server server, {
  bool member = false,
  bool storedTermsAccepted = true,
  FakeSocialSignIn? social,
  _Store? store,
  Size size = const Size(412, 915),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final tokens = store ?? _Store();
  final settings = DeviceSettings();
  await loadDeviceSettings(settings, tokens);
  server.backend.session = coreFor(
    server.backend,
    storage: MemoryStorage({
      if (member)
        SessionCore.recordKey: signedInRecord(
          account: meFixture(termsAccepted: storedTermsAccepted),
        ),
    }),
  );
  final container = await pumpMemberApp(
    tester,
    server.backend.session,
    () => ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        deviceSettingsProvider.overrideWithValue(settings),
        sessionCoreProvider.overrideWithValue(server.backend.session),
        fakeApiClient(server.backend),
        notificationSocketProvider.overrideWithValue(
          NotificationSocket(connector: (_, _) async => _IdleConnection()),
        ),
        if (social != null) socialSignInProvider.overrideWithValue(social),
      ],
    ),
  );
  await _settle(tester);
  return container;
}

Future<void> _shutdown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await _settle(tester, 5);
}

GoRouter _router(ProviderContainer container) => container.read(routerProvider);

Uri _at(ProviderContainer container) => _router(container).state.uri;

Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute')),
    (_) {},
  );
  await _settle(tester);
}

Finder _field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(AppTextField)),
  matching: find.byType(TextFormField),
);

Finder _button(String label) => find.widgetWithText(AppButton, label);

Finder _google() => find.text(_en.socialContinueWithGoogle);

/// Ticks the (one) Terms box on the screen, scrolling to it when a form is
/// long enough that the list has not built it yet.
Future<void> _acceptTerms(WidgetTester tester) async {
  final box = find.byType(Checkbox);
  if (box.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      box,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(box);
  await _settle(tester, 3);
  await tester.tap(box);
  await _settle(tester, 3);
}

void main() {
  test('a payload without terms_accepted means not accepted', () {
    final withoutKey = {...meFixture()}..remove('terms_accepted');

    expect(Account.fromJson(withoutKey).termsAccepted, isFalse);
    expect(
      Account.fromJson(meFixture(termsAccepted: false)).termsAccepted,
      isFalse,
    );
    expect(
      Account.fromJson(meFixture(termsAccepted: true)).termsAccepted,
      isTrue,
    );
    expect(
      Account.fromJson(meFixture()).toSnapshotJson()['terms_accepted'],
      isTrue,
    );
  });

  group('sign-up', () {
    testWidgets('the form refuses to submit until the box is ticked, and '
        'then sends accept_terms', (tester) async {
      final server = _Server();
      final container = await _boot(tester, server);
      _router(container).go('/auth/sign-up');
      await _settle(tester);

      await tester.enterText(_field(_en.authFullName), 'Amina Bouzid');
      await tester.enterText(_field(_en.authEmail), 'sender@example.com');
      await tester.enterText(_field(_en.authPassword), 'correct horse battery');
      await tester.enterText(_field(_en.authPhone), '+213555000111');
      await tester.tap(_button(_en.authSignUp));
      await _settle(tester);

      expect(server.posts('/api/auth/sign-up'), isEmpty);
      expect(find.text(_en.authTermsRequired), findsOneWidget);
      expect(find.byType(VerifyEmailScreen), findsNothing);

      await _acceptTerms(tester);
      await tester.tap(_button(_en.authSignUp));
      await _settle(tester);

      expect(
        server.posts('/api/auth/sign-up').single.body['accept_terms'],
        isTrue,
      );
      expect(find.byType(SignUpScreen), findsNothing);
      expect(find.byType(VerifyEmailScreen), findsOneWidget);

      await _shutdown(tester);
    });

    testWidgets('an unticked Google sign-up sends no accept_terms', (
      tester,
    ) async {
      final server = _Server();
      final container = await _boot(
        tester,
        server,
        social: FakeSocialSignIn(offersApple: false),
      );
      _router(container).go('/auth/sign-up');
      await _settle(tester);

      await tester.tap(_google());
      await _settle(tester);

      final body = server.posts('/api/auth/oauth/google').single.body;
      expect(body.containsKey('accept_terms'), isFalse);

      await _shutdown(tester);
    });

    testWidgets('a ticked Google sign-up sends accept_terms', (tester) async {
      final server = _Server();
      final container = await _boot(
        tester,
        server,
        social: FakeSocialSignIn(offersApple: false),
      );
      _router(container).go('/auth/sign-up');
      await _settle(tester);

      await _acceptTerms(tester);
      await tester.tap(_google());
      await _settle(tester);

      expect(
        server.posts('/api/auth/oauth/google').single.body['accept_terms'],
        isTrue,
      );

      await _shutdown(tester);
    });

    testWidgets('sign-in sends nothing about the Terms', (tester) async {
      final server = _Server();
      final container = await _boot(
        tester,
        server,
        social: FakeSocialSignIn(offersApple: false),
      );
      _router(container).go('/auth/sign-in');
      await _settle(tester);

      await tester.tap(_google());
      await _settle(tester);

      final body = server.posts('/api/auth/oauth/google').single.body;
      expect(body.containsKey('accept_terms'), isFalse);

      await _shutdown(tester);
    });
  });

  group('the one redirect', () {
    testWidgets('an account without the Terms is held on /auth/terms, and '
        'carries where it was going', (tester) async {
      final server = _Server(termsAccepted: false);
      final container = await _boot(
        tester,
        server,
        member: true,
        storedTermsAccepted: false,
      );

      expect(_at(container).path, '/auth/terms');
      expect(find.byType(TermsScreen), findsOneWidget);

      _router(container).go('/notifications');
      await _settle(tester);

      expect(_at(container).path, '/auth/terms');
      expect(_at(container).queryParameters['next'], '/notifications');

      await _shutdown(tester);
    });

    testWidgets('an account with the Terms goes where it asked', (
      tester,
    ) async {
      final server = _Server();
      final container = await _boot(tester, server, member: true);

      expect(_at(container).path, '/home');
      expect(find.byType(TermsScreen), findsNothing);

      _router(container).go('/notifications');
      await _settle(tester);

      expect(_at(container).path, '/notifications');
      expect(find.byType(TermsScreen), findsNothing);

      await _shutdown(tester);
    });

    testWidgets('the guest payment link is not held', (tester) async {
      final server = _Server(termsAccepted: false);
      final container = await _boot(
        tester,
        server,
        member: true,
        storedTermsAccepted: false,
      );
      server.backend.on(
        'GET',
        '/pay/guest/token',
        const FakeResponse(404, {'code': 'guest_link_invalid'}),
      );

      _router(container).go('/guest/pay/token');
      await _settle(tester);

      expect(_at(container).path, '/guest/pay/token');
      expect(find.byType(TermsScreen), findsNothing);

      await _shutdown(tester);
    });
  });

  group('the Terms screen', () {
    testWidgets('accepting records it, updates the account and lets the '
        'member go on', (tester) async {
      final server = _Server(termsAccepted: false);
      final container = await _boot(
        tester,
        server,
        member: true,
        storedTermsAccepted: false,
      );
      expect(_at(container).path, '/auth/terms');

      await _acceptTerms(tester);
      await tester.tap(_button(_en.authTermsAccept));
      await _settle(tester);

      expect(server.posts('/api/me/terms').single.body, {'accept_terms': true});
      expect(container.read(accountProvider)?.termsAccepted, isTrue);
      expect(_at(container).path, '/home');
      expect(find.byType(TermsScreen), findsNothing);

      await _shutdown(tester);
    });

    testWidgets('a refused acceptance says so and keeps the screen', (
      tester,
    ) async {
      final server = _Server(termsAccepted: false);
      server.backend.on(
        'POST',
        '/api/me/terms',
        const FakeResponse(503, {'detail': 'Unavailable.'}),
      );
      final container = await _boot(
        tester,
        server,
        member: true,
        storedTermsAccepted: false,
      );

      await _acceptTerms(tester);
      await tester.tap(_button(_en.authTermsAccept));
      await _settle(tester);

      expect(_at(container).path, '/auth/terms');
      expect(find.byType(TermsScreen), findsOneWidget);
      expect(find.text(_en.stateServerErrorBody), findsOneWidget);
      expect(container.read(accountProvider)?.termsAccepted, isFalse);

      await _shutdown(tester);
    });

    testWidgets('signing out leaves the screen for Home as a guest', (
      tester,
    ) async {
      final server = _Server(termsAccepted: false);
      await _boot(tester, server, member: true, storedTermsAccepted: false);

      await tester.tap(_button(_en.authSignOut));
      await _settle(tester);

      final next = shownContainer(tester);
      expect(next.read(sessionProvider), isA<SessionSignedOut>());
      expect(_at(next).path, '/home');

      await _shutdown(tester);
    });

    testWidgets('Back does not skip it', (tester) async {
      final server = _Server(termsAccepted: false);
      final container = await _boot(
        tester,
        server,
        member: true,
        storedTermsAccepted: false,
      );

      await _systemBack(tester);

      expect(_at(container).path, '/auth/terms');
      expect(find.byType(TermsScreen), findsOneWidget);

      await _shutdown(tester);
    });

    testWidgets('fits 320 px at 1.6x text in Arabic, with the iPhone inset', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final server = _Server(termsAccepted: false);
      await _boot(
        tester,
        server,
        member: true,
        storedTermsAccepted: false,
        store: _Store(locale: 'ar'),
        size: const Size(320, 640),
      );

      expect(
        Directionality.of(tester.element(find.byType(TermsScreen))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);

      final accept = _button(_ar.authTermsAccept);
      expect(accept, findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(tester.getBottomLeft(accept).dy, lessThanOrEqualTo(640 - 34));
      expect(tester.getTopLeft(accept).dy, greaterThanOrEqualTo(47));

      await _shutdown(tester);
    });
  });

  group('a refused action', () {
    testWidgets('a terms_required answer reads the account again and opens '
        'the Terms screen', (tester) async {
      final server = _Server();
      var reads = 0;
      server.backend.handle(
        'GET',
        '/api/me',
        (_) => FakeResponse(200, meFixture(termsAccepted: ++reads < 2)),
      );
      server.backend.on(
        'POST',
        '/api/gated',
        const FakeResponse(403, {
          'code': 'terms_required',
          'detail': 'Accept the Terms first.',
        }),
      );
      final container = await _boot(tester, server, member: true);
      expect(reads, 1);
      expect(_at(container).path, '/home');

      // Started, then pumped: the refusal and the account read it schedules
      // both complete under the test clock.
      Object? refusal;
      unawaited(
        container
            .read(apiClientProvider)
            .postVoid('/api/gated')
            .then<void>((_) {}, onError: (Object error) => refusal = error),
      );
      await _settle(tester);

      expect(
        refusal,
        isA<ApiException>().having(
          (error) => error.code.raw,
          'code',
          'terms_required',
        ),
      );
      expect(reads, 2, reason: 'the account was read again');
      expect(_at(container).path, '/auth/terms');
      expect(find.byType(TermsScreen), findsOneWidget);
      expect(container.read(accountProvider)?.termsAccepted, isFalse);

      await _shutdown(tester);
    });
  });
}
