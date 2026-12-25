/// Part C of the email, guest and social plan: guest mode.
///
/// The real app is booted over a fake server, so the router, the shell, the
/// session and every provider are the production ones. These tests hold:
///
/// * **the guard**: one list of places a guest may be, Home first, and
///   sign-in in front of every other place, which it then returns to;
/// * **no private request**: a guest who looks everywhere reads only the
///   public listings, reviews, support and the place catalogue;
/// * **the account moment**: an account-only action asks for an account and,
///   once made, goes ahead on the screen it was asked from, with what the
///   guest had chosen; closing or leaving the account screen does nothing;
/// * **session expiry**: on a public screen the person stays as a guest and
///   is told; on a private screen they get sign-in, which takes them back;
/// * **the layout**: every guest surface fits a 320 px phone at 1.6x text in
///   Arabic, with nothing under the bottom navigation.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/app.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/api/api_exception.dart';
import 'package:shiptrip/core/api/error_codes.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/session_core.dart';
import 'package:shiptrip/domain/account.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/design/components/codes.dart';
import 'package:shiptrip/design/components/feedback.dart';
import 'package:shiptrip/design/components/forms.dart';
import 'package:shiptrip/design/components/navigation.dart';
import 'package:shiptrip/design/components/primitives.dart';
import 'package:shiptrip/design/identity.dart';
import 'package:shiptrip/features/auth/account_gate.dart';
import 'package:shiptrip/features/discovery/discovery_widgets.dart';
import 'package:shiptrip/features/auth/forgot_password_screen.dart';
import 'package:shiptrip/features/auth/guest_states.dart';
import 'package:shiptrip/features/auth/sign_in_screen.dart';
import 'package:shiptrip/features/auth/sign_up_screen.dart';
import 'package:shiptrip/features/auth/verify_email_screen.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/journeys/journey_create_screen.dart';
import 'package:shiptrip/features/notifications/notifications_screen.dart';
import 'package:shiptrip/features/onboarding/benefits_screen.dart';
import 'package:shiptrip/features/profile/profile_screen.dart';
import 'package:shiptrip/features/requests/request_create_screen.dart';
import 'package:shiptrip/features/shell/app_shell.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/discovery_harness.dart' show cityPlace;
import 'support/fake_api.dart';
import 'support/harness.dart';
import 'support/request_form_walk.dart';
import 'support/parcel_catalogue_fixture.dart';

final L _en = lookupL(const Locale('en'));
final L _ar = lookupL(const Locale('ar'));

/// The phone's own keys. A widget test has no keystore to answer for the
/// installation id or a pending push token, so this one does.
class _Store extends FakeTokenStore {
  _Store({super.locale});

  @override
  Future<String> readOrCreateInstallationId() async => 'installation';

  @override
  Future<String?> readPendingPushToken() async => null;

  @override
  Future<void> writePendingPushToken(String? token) async {}
}

/// The server refuses the current sign-in's refresh token: the one exit a
/// session that expired takes.
void _expire(ProviderContainer container) {
  final core = container.read(sessionCoreProvider);
  unawaited(core.end(core.current!.sid, EndReason.refused));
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

const _personId = 'p-1';

Map<String, dynamic> _personCard() => profileCardFixture(
  id: _personId,
  name: 'Nadia',
  routes: [usualRouteFixture()],
);

/// A server with something to look at, and the member's own reads answered
/// calmly for once the guest has made an account.
class _Server {
  _Server({this.journeys = const [], this.role = 'both'}) {
    backend
      ..emptyDiscovery()
      ..on(
        'GET',
        '/api/discovery/trips',
        discoveryPage([tripCardFixture(11, name: 'Samira')]),
      )
      ..on(
        'GET',
        '/api/discovery/requests',
        discoveryPage([requestCardFixture(31, title: 'Passport photos')]),
      )
      ..on('GET', '/api/discovery/people', discoveryPage([_personCard()]))
      ..on(
        'GET',
        '/api/parcels/categories',
        FakeResponse(200, testParcelCategories),
      )
      ..on(
        'GET',
        '/api/discovery/people/$_personId',
        FakeResponse(200, {
          'state': 'results',
          'profile': _personCard(),
          'trips': <Object>[],
          'requests': <Object>[],
        }),
      )
      ..on(
        'GET',
        '/api/discovery/people/$_personId/reviews',
        const FakeResponse(200, {
          'state': 'results',
          'rating': {'state': 'rated', 'average': 4.5, 'count': 1},
          'results': [
            {
              'id': 5,
              'score': 5,
              'tags': ['on_time'],
              'comment': 'Careful and on time',
              'comment_removed': false,
              'written_by': 'sender',
              'month': '2026-11',
              'my_report': null,
            },
          ],
          'next_offset': null,
        }),
      )
      ..handle('GET', '/api/discovery/alerts', (_) {
        return FakeResponse(200, {'results': alerts});
      })
      ..handle('POST', '/api/discovery/alerts', (r) {
        final alert = alertFixture(
          alerts.length + 1,
          watches: r.body['watches'] as String,
          subject: {'id': _personId, 'display_name': 'Nadia'},
        );
        alerts.add(alert);
        return FakeResponse(201, alert);
      })
      ..handle('GET', '/api/me', (_) => FakeResponse(200, _me()))
      ..handle('POST', '/api/auth/sign-in', (_) => _signedIn(200))
      ..handle('POST', '/api/auth/sign-up', (_) {
        verified = false;
        return _signedIn(201);
      })
      ..handle('POST', '/api/auth/verify-email', (_) {
        verified = true;
        return const FakeResponse(200, <String, dynamic>{});
      })
      ..on('POST', '/api/auth/sign-out', const FakeResponse(200, {}))
      ..handle(
        'GET',
        '/api/journeys',
        (_) => FakeResponse(200, [
          for (final id in journeys) liveJourneyFixture(id),
        ]),
      )
      ..on(
        'POST',
        '/api/discovery/requests/31/interest',
        const FakeResponse(201, {
          'request_id': 31,
          'journey_id': 3,
          'created': true,
        }),
      )
      ..fallback = _memberRead;
  }

  final backend = FakeBackend();

  /// The trips the account has once it exists.
  final List<int> journeys;

  /// The side the account may work from, as the server states it.
  final String role;

  final alerts = <Map<String, dynamic>>[];
  bool verified = true;

  Map<String, dynamic> _me() => {
    ...meFixture(),
    'role': role,
    'is_email_verified': verified,
  };

  FakeResponse _signedIn(int status) => FakeResponse(status, {
    'access': fakeToken('sid-b', 'access'),
    'refresh': fakeToken('sid-b'),
    'user': _me(),
  });

  /// The member's own lists, all empty.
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

/// Boots the real app, the way `main` does.
Future<ProviderContainer> _boot(
  WidgetTester tester,
  _Server server, {
  _Store? store,
  bool member = false,
  MemoryStorage? storage,
  Size size = const Size(412, 915),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  final tokens = store ?? _Store();
  // As main() does: the stored language and appearance are read before the
  // first frame.
  final settings = DeviceSettings();
  await loadDeviceSettings(settings, tokens);
  server.backend.session = coreFor(
    server.backend,
    signedIn: member,
    storage: storage,
  );
  final container = await pumpMemberApp(
    tester,
    server.backend.session,
    () => ProviderContainer(
      retry: appRetry,
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        deviceSettingsProvider.overrideWithValue(settings),
        sessionCoreProvider.overrideWithValue(server.backend.session),
        fakeApiClient(server.backend),
        notificationSocketProvider.overrideWithValue(
          NotificationSocket(connector: (_, _) async => _IdleConnection()),
        ),
      ],
    ),
  );
  await _settle(tester);
  return container;
}

/// Unmounts the app so the push coordinator and sockets stop before the
/// test's pending-timer check.
Future<void> _shutdown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await _settle(tester, 5);
}

GoRouter _router(ProviderContainer container) => container.read(routerProvider);

/// The top route's location.
Uri _at(ProviderContainer container) => _router(container).state.uri;

/// Android's back button.
Future<void> _systemBack(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    const JSONMethodCodec().encodeMethodCall(const MethodCall('popRoute')),
    (_) {},
  );
  await _settle(tester);
}

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AppNavigationBar),
      matching: find.text(label),
    ),
  );
  await _settle(tester);
}

/// What others posted, from Home's row to it: [L.homeLookTravelers] or
/// [L.homeLookParcels].
Future<void> _openList(WidgetTester tester, String label) async {
  final row = find.text(label);
  await tester.ensureVisible(row);
  await _settle(tester, 3);
  await tester.tap(row);
  await _settle(tester);
}

/// Opens Profile from the avatar in the current tab header.
Future<void> _openProfile(WidgetTester tester, L l) async {
  await tester.tap(find.bySemanticsLabel(l.profileButtonLabel).first);
  await _settle(tester);
}

Finder _field(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(AppTextField)),
  matching: find.byType(TextFormField),
);

Finder _button(String label) => find.widgetWithText(AppButton, label);

/// Ticks the required Terms box on the sign-up form.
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

Finder _hero() => find.byKey(const ValueKey('home-send-action'));

Finder _travelAction() => find.byKey(const ValueKey('home-travel-action'));

/// The account screen, open for [reason].
void _expectGate(AccountReason reason) {
  expect(find.byType(AccountGateScreen), findsOneWidget);
  expect(find.text(reason.title(_en)), findsOneWidget);
  expect(find.text(reason.body(_en)), findsOneWidget);
}

/// No account-flow screen is left anywhere on the stack.
void _expectFlowClosed() {
  for (final type in [
    AccountGateScreen,
    SignInScreen,
    SignUpScreen,
    ForgotPasswordScreen,
    VerifyEmailScreen,
  ]) {
    expect(find.byType(type, skipOffstage: false), findsNothing);
  }
}

Future<void> _signIn(WidgetTester tester) async {
  await tester.enterText(_field(_en.authEmail), 'sender@example.com');
  await tester.enterText(_field(_en.authPassword), 'correct horse battery');
  await tester.tap(_button(_en.authSignIn));
  await _settle(tester);
}

Future<void> _signInFromGate(WidgetTester tester) async {
  await tester.tap(_button(_en.accountGateHaveAccount));
  await _settle(tester);
  expect(find.byType(SignInScreen), findsOneWidget);
  await _signIn(tester);
}

/// Every request the guest made is to a public read.
void _expectOnlyPublicReads(_Server server) {
  final allowed = [
    RegExp(r'^/api/discovery/(trips|requests|people)$'),
    RegExp(r'^/api/discovery/people/[^/]+$'),
    RegExp(r'^/api/discovery/(people|trips)/[^/]+/reviews$'),
    RegExp(r'^/api/support$'),
    RegExp(r'^/api/geography/(countries|places)$'),
    RegExp(r'^/api/parcels/categories$'),
    RegExp(r'^/api/app/version$'),
    RegExp(r'^/api/payments/currencies$'),
  ];
  final private = [
    for (final r in server.backend.requests)
      if (r.method != 'GET' || !allowed.any((p) => p.hasMatch(r.path)))
        '${r.method} ${r.path}',
  ];
  expect(private, isEmpty, reason: 'a guest sent $private');
  expect(
    server.backend.requests.where((r) => r.headers.containsKey(_bearer)),
    isEmpty,
    reason: 'a guest has no bearer to send',
  );
}

const _bearer = 'Authorization';

/// From an open form with its route filled in to the parcel's own page.
Future<void> _toItemPage(WidgetTester tester) async {
  await chooseFormDates(tester);
  await formNext(tester);
  await chooseFormKind(tester, ['Clothing', 'Clothes']);
  await formNext(tester);
}

void main() {
  group('email challenge', () {
    const required = FakeResponse(429, {'code': 'email_challenge_required'});
    const invalid = FakeResponse(429, {'code': 'email_challenge_invalid'});

    Finder codeField() => find.descendant(
      of: find.byType(CodeEntryField),
      matching: find.byType(TextField),
    );

    testWidgets(
      'a sign-in waits for the new code and preserves its destination',
      (tester) async {
        const path = '/api/auth/sign-in';
        final server = _Server();
        server.backend.handle(
          'POST',
          path,
          (request) => switch (request.body['email_code']) {
            null => required,
            '012345' => server._signedIn(200),
            _ => invalid,
          },
        );
        final container = await _boot(tester, server);
        _router(container).go('/notifications');
        await _settle(tester);
        await _signIn(tester);
        expect(find.text(_en.authChallengeSignIn), findsOneWidget);
        expect(
          server.posts(path).single.body.containsKey('email_code'),
          isFalse,
        );
        expect(container.read(sessionProvider), isA<SessionSignedOut>());
        expect(find.text(_en.authResendCode), findsNothing);

        await tester.enterText(codeField(), '12345');
        await tester.tap(_button(_en.actionConfirm));
        await _settle(tester);
        expect(server.posts(path), hasLength(1));
        expect(find.text(_en.validationCodeSixDigits), findsOneWidget);

        await tester.enterText(codeField(), '123456');
        await tester.tap(_button(_en.actionConfirm));
        await _settle(tester);
        expect(find.text(_en.authChallengeInvalid), findsOneWidget);
        expect(container.read(sessionProvider), isA<SessionSignedOut>());

        await tester.pump(const Duration(minutes: 1));
        await tester.ensureVisible(_button(_en.authResendCode));
        await tester.tap(_button(_en.authResendCode));
        await _settle(tester);
        expect(server.posts(path), hasLength(3));
        expect(server.posts(path).last.body, server.posts(path).first.body);
        expect(find.text(_en.authChallengeInvalid), findsNothing);
        expect(tester.widget<TextField>(codeField()).controller!.text, isEmpty);

        await tester.enterText(codeField(), '012345');
        await tester.tap(_button(_en.actionConfirm));
        await _settle(tester);
        expect(server.posts(path).last.body, {
          ...server.posts(path).first.body,
          'email_code': '012345',
        });
        expect(container.read(sessionProvider), isA<SessionSignedIn>());
        expect(_at(container).path, '/notifications');
        await _shutdown(tester);
      },
    );

    testWidgets(
      'back discards the code and lets the owner correct their details in French',
      (tester) async {
        const path = '/api/auth/sign-in';
        final fr = lookupL(const Locale('fr'));
        final server = _Server();
        server.backend.on('POST', path, required);
        final container = await _boot(
          tester,
          server,
          store: _Store(locale: 'fr'),
          size: const Size(360, 700),
        );
        _router(container).go('/auth/sign-in');
        await _settle(tester);
        await tester.enterText(_field(fr.authEmail), 'sender@example.com');
        await tester.enterText(_field(fr.authPassword), 'first password');
        await tester.tap(_button(fr.authSignIn));
        await _settle(tester);
        expect(find.text(fr.authChallengeSignIn), findsOneWidget);
        await tester.enterText(codeField(), '123456');
        await _systemBack(tester);
        expect(find.text(fr.authChallengeSignIn), findsNothing);
        expect(find.text('sender@example.com'), findsOneWidget);
        await tester.enterText(_field(fr.authPassword), 'correct password');
        await tester.tap(_button(fr.authSignIn));
        await _settle(tester);
        expect(server.posts(path).last.body, {
          'email': 'sender@example.com',
          'password': 'correct password',
        });
        expect(tester.widget<TextField>(codeField()).controller!.text, isEmpty);
        await _shutdown(tester);
      },
    );

    testWidgets(
      'reset keeps its first code separate from the extra code in Arabic',
      (tester) async {
        const request = '/api/auth/password/reset/request';
        const confirm = '/api/auth/password/reset/confirm';
        final server = _Server();
        server.backend
          ..on('POST', request, const FakeResponse(202))
          ..handle(
            'POST',
            confirm,
            (r) => switch (r.body['email_code']) {
              null => required,
              '234567' => const FakeResponse(204),
              _ => invalid,
            },
          );
        final container = await _boot(
          tester,
          server,
          store: _Store(locale: 'ar'),
          size: const Size(360, 700),
        );
        _router(container).go('/auth/forgot?email=sender@example.com');
        await _settle(tester);
        await tester.tap(_button(_ar.authSendCode));
        await _settle(tester);
        await tester.enterText(codeField(), '001234');
        await tester.enterText(
          find.byType(TextFormField).last,
          'new-password-123',
        );
        await tester.tap(_button(_ar.actionConfirm));
        await _settle(tester);
        expect(find.text(_ar.authChallengeReset), findsOneWidget);
        expect(find.text(_ar.authChallengeCode), findsOneWidget);
        expect(server.posts(confirm).single.body, {
          'email': 'sender@example.com',
          'code': '001234',
          'new_password': 'new-password-123',
        });
        await tester.enterText(codeField(), '111111');
        await tester.tap(_button(_ar.actionConfirm));
        await _settle(tester);
        expect(find.text(_ar.authChallengeInvalid), findsOneWidget);
        await tester.pump(const Duration(minutes: 1));
        await tester.ensureVisible(_button(_ar.authResendCode));
        await tester.tap(_button(_ar.authResendCode));
        await _settle(tester);
        expect(server.posts(confirm), hasLength(3));
        expect(
          server.posts(confirm).last.body,
          server.posts(confirm).first.body,
        );
        await tester.enterText(codeField(), '234567');
        await tester.tap(_button(_ar.actionConfirm));
        await _settle(tester);
        expect(server.posts(request), hasLength(1));
        expect(server.posts(confirm).last.body, {
          ...server.posts(confirm).first.body,
          'email_code': '234567',
        });
        expect(container.read(sessionProvider), isA<SessionSignedOut>());
        expect(find.byType(SignInScreen), findsOneWidget);
        await _shutdown(tester);
      },
    );
  });

  group('the guard', () {
    test('one list says where a guest may be', () {
      for (final path in [
        '/home',
        '/parcels',
        '/trips',
        '/chat',
        '/profile',
        '/profile/language',
        '/profile/appearance',
        '/profile/notifications',
        '/how-it-works',
        '/location/pick',
        '/discover/trips',
        '/discover/requests',
        '/discover/people/p-1',
        '/reviews/person/p-1',
        '/reviews/trip/4',
        '/auth/sign-in',
        '/auth/continue',
        '/guest/pay/token',
      ]) {
        expect(isPublicLocation(path), isTrue, reason: path);
      }
      for (final path in [
        '/notifications',
        '/requests/new',
        '/requests/4',
        '/journeys/new',
        '/journeys/4',
        '/matches/4',
        '/deals/4',
        '/chat/4',
        '/profile/payouts',
        '/profile/public',
        '/profile/alerts',
        '/kyc',
        '/splash',
        '/homes',
        '/discovery',
      ]) {
        expect(isPublicLocation(path), isFalse, reason: path);
      }
    });

    test('only a place inside the app is a place to return to', () {
      expect(isSafePostLoginLocation('/deals/7'), isTrue);
      expect(isSafePostLoginLocation('/requests/new?x=1'), isTrue);
      for (final location in [
        null,
        '',
        'deals/7',
        '//evil.example/x',
        r'/\evil.example',
        r'/\\evil.example/x',
        r'/deals\7',
        'https://evil.example',
        '/auth/sign-in',
        '/splash',
      ]) {
        expect(isSafePostLoginLocation(location), isFalse, reason: location);
      }
    });

    testWidgets('a signed-out launch opens Home, ready to look around', (
      tester,
    ) async {
      final server = _Server();
      final container = await _boot(tester, server);

      expect(_at(container).path, '/home');
      expect(container.read(sessionProvider), isA<SessionSignedOut>());
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(ShipTripMark), findsOneWidget);
      expect(find.text(_en.authSignIn), findsOneWidget);
      expect(find.byType(NotificationBell), findsNothing);
      expect(find.text(_en.homeCreateRequest), findsOneWidget);
      expect(find.text(_en.homeTravelAction), findsOneWidget);
      expect(find.text(_en.guestHowItWorks), findsOneWidget);
      await _openList(tester, _en.homeLookTravelers);
      expect(_at(container).path, '/discover/trips');
      expect(find.text('Samira'), findsOneWidget);
      await _systemBack(tester);
      await _openList(tester, _en.homeLookParcels);
      expect(_at(container).path, '/discover/requests');
      expect(find.text('Passport photos'), findsOneWidget);

      await _shutdown(tester);
    });

    testWidgets('a guest sees trips and parcels, with no role switch', (
      tester,
    ) async {
      await _boot(tester, _Server());

      expect(find.text('Sending'), findsNothing);
      expect(find.text('Traveling'), findsNothing);
      expect(find.text(_en.homeCreateRequest), findsOneWidget);
      expect(find.text(_en.homeTravelAction), findsOneWidget);
      expect(find.text(_en.homeLookTravelers), findsOneWidget);
      expect(find.text(_en.homeLookParcels), findsOneWidget);

      await _shutdown(tester);
    });

    testWidgets('a private place asks for sign-in, then opens', (tester) async {
      final container = await _boot(tester, _Server());
      final router = _router(container);

      for (final path in [
        '/requests/new',
        '/journeys/new',
        '/profile/alerts',
      ]) {
        router.go(path);
        await _settle(tester, 5);
        expect(_at(container).path, '/auth/sign-in', reason: path);
        expect(_at(container).queryParameters['next'], path);
        expect(_at(container).queryParameters['continue'], '1');
      }

      router.go('/notifications');
      await _settle(tester);
      expect(find.byType(SignInScreen), findsOneWidget);
      await _signIn(tester);

      expect(container.read(sessionProvider), isA<SessionSignedIn>());
      expect(_at(container).path, '/notifications');
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('a private place pushed over Home asks for sign-in, then opens '
        'there, with Home under it', (tester) async {
      final container = await _boot(tester, _Server());

      _router(container).push('/notifications');
      await _settle(tester);
      expect(_at(container).path, '/auth/sign-in');
      expect(_at(container).queryParameters['next'], '/notifications');
      await _signIn(tester);

      expect(_at(container).path, '/notifications');
      _expectFlowClosed();
      await _systemBack(tester);
      expect(_at(container).path, '/home');

      await _shutdown(tester);
    });

    testWidgets('a member who reaches an account-flow screen by a link is '
        'moved on at once', (tester) async {
      final container = await _boot(tester, _Server(), member: true);
      final router = _router(container);

      for (final location in [
        '/auth/sign-in?continue=1',
        '/auth/sign-up?continue=1',
        '/auth/forgot?continue=1',
        '/auth/continue?reason=post_request',
      ]) {
        router.go(location);
        await _settle(tester);
        expect(_at(container).path, '/home', reason: location);
        _expectFlowClosed();
      }
      router.go('/auth/sign-in?continue=1&next=/notifications');
      await _settle(tester);
      expect(_at(container).path, '/notifications');
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('the public places open for a guest', (tester) async {
      final container = await _boot(tester, _Server());
      final router = _router(container);

      for (final path in [
        '/how-it-works',
        '/profile/language',
        '/profile/appearance',
        '/discover/trips',
        '/discover/people/$_personId',
        '/reviews/person/$_personId',
      ]) {
        router.go(path);
        await _settle(tester, 10);
        expect(_at(container).path, path);
      }
      expect(find.byType(SignInScreen, skipOffstage: false), findsNothing);

      await _shutdown(tester);
    });
  });

  testWidgets('a guest who looks everywhere reads only public listings', (
    tester,
  ) async {
    final server = _Server();
    final container = await _boot(tester, server);
    final router = _router(container);

    // Both sides' public listings, and the page of one from each.
    await _openList(tester, _en.homeLookTravelers);
    await tester.tap(find.text('Samira'));
    await _settle(tester);
    expect(find.text(_en.tripPersonGoing('Samira', 'Algiers')), findsOneWidget);
    await _systemBack(tester);
    await _systemBack(tester);
    await _openList(tester, _en.homeLookParcels);
    await tester.tap(find.text('Passport photos'));
    await _settle(tester);
    expect(find.text(_en.carryExplain), findsOneWidget);
    await _systemBack(tester);
    await _systemBack(tester);
    expect(_at(container).path, '/home');

    // The other tabs.
    await _openTab(tester, _en.navParcels);
    expect(find.text(_en.guestParcelsTitle), findsOneWidget);
    await _openTab(tester, _en.navTrips);
    expect(find.text(_en.guestTripsTitle), findsOneWidget);
    await _openTab(tester, _en.chatTitle);
    expect(find.text(_en.guestChatTitle), findsOneWidget);
    await _openProfile(tester, _en);
    expect(find.text(_en.guestProfileTitle), findsOneWidget);
    expect(find.text(_en.guestHowItWorks), findsOneWidget);
    await _systemBack(tester);

    // Everything a guest can open.
    for (final path in [
      '/how-it-works',
      '/profile/language',
      '/profile/appearance',
      '/discover/trips',
      '/discover/requests',
      '/discover/people',
      '/discover/people/$_personId',
      '/reviews/person/$_personId',
    ]) {
      router.push(path);
      await _settle(tester, 10);
      await _systemBack(tester);
    }
    await _openTab(tester, _en.navHome);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
    await _settle(tester);

    _expectOnlyPublicReads(server);
    expect(server.backend.to('GET', '/api/discovery/trips'), isNotEmpty);
    expect(server.backend.to('GET', '/api/discovery/requests'), isNotEmpty);
    expect(server.backend.to('GET', '/api/parcels/categories'), isNotEmpty);

    await _shutdown(tester);
  });

  testWidgets(
    'opening the parcel form twice returns to the same edited draft',
    (tester) async {
      final container = await _boot(tester, _Server(), member: true);
      final router = _router(container);
      router.push('/discover/trips');
      await _settle(tester);
      await tester.tap(find.text('Samira').first);
      await _settle(tester);
      await tester.tap(_button(_en.tripPostForRoute));
      await _settle(tester);
      final form = find.byType(RequestCreateScreen);
      final original = tester.state(form);
      await _toItemPage(tester);
      final title = _field(_en.requestTitle);
      await tester.ensureVisible(title);
      await tester.enterText(title, 'Blue backpack');
      await _settle(tester);

      router.push('/how-it-works');
      await _settle(tester);
      expect(form, findsNothing);
      router.push('/requests/new');
      await _settle(tester);
      expect(_at(container).path, '/requests/new');
      expect(tester.state(form), same(original));
      expect(find.text('Blue backpack'), findsOneWidget);
      router.push('/requests/new');
      await _settle(tester);
      expect(
        find.byType(RequestCreateScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(tester.state(form), same(original));
      await tester.enterText(title, 'Green backpack');
      expect(find.text('Green backpack'), findsOneWidget);

      router.push('/how-it-works');
      await _settle(tester);
      final top = router.routerDelegate.navigatorKey.currentContext!;
      await top.openRequestCreate();
      await _settle(tester);
      expect(find.text(_en.requestAlreadyOpen), findsOneWidget);
      expect(tester.state(form), same(original));
      expect(find.text('Green backpack'), findsOneWidget);
      await _shutdown(tester);
    },
  );

  testWidgets('a parcel route offer keeps pickup first in Arabic', (
    tester,
  ) async {
    final container = await _boot(
      tester,
      _Server(),
      member: true,
      store: _Store(locale: 'ar'),
      size: const Size(360, 700),
    );
    final router = _router(container);
    router.push('/requests/new');
    await _settle(tester);
    final top = router.routerDelegate.navigatorKey.currentContext!;
    await top.openRequestCreate(
      pickup: cityPlace(3, 'Lyon', 'FR'),
      delivery: cityPlace(5, 'Oran', 'DZ'),
    );
    await _settle(tester);
    expect(find.text(_ar.requestAlreadyOpen), findsOneWidget);
    expect(
      tester.getCenter(find.text('Lyon')).dx,
      greaterThan(tester.getCenter(find.text('Oran')).dx),
    );
    await tester.tap(find.text(_ar.requestKeepRoute));
    await _settle(tester);
    expect(find.byType(RequestCreateScreen), findsOneWidget);
    await _shutdown(tester);
  });

  for (final rawLink in [false, true]) {
    testWidgets(
      'an open parcel form offers a new route from ${rawLink ? 'a link' : 'a trip'}',
      (tester) async {
        final container = await _boot(tester, _Server(), member: true);
        final router = _router(container);
        router.push('/discover/trips');
        await _settle(tester);
        await tester.tap(find.text('Samira').first);
        await _settle(tester);
        await tester.tap(_button(_en.tripPostForRoute));
        await _settle(tester);
        final form = find.byType(RequestCreateScreen, skipOffstage: false);
        final original = tester.state(form);
        await _toItemPage(tester);
        final title = _field(_en.requestTitle);
        await tester.ensureVisible(title);
        await tester.enterText(title, 'Blue backpack');
        await _settle(tester);

        final pickup = cityPlace(3, 'Lyon', 'FR');
        final delivery = cityPlace(5, 'Oran', 'DZ');
        final stops = [pickup, cityPlace(4, 'Marseille', 'FR'), delivery];

        Future<void> offerRoute() async {
          router.push('/how-it-works');
          await _settle(tester);
          if (rawLink) {
            router.push(
              '/requests/new',
              extra: RequestRoutePrefill(
                pickup: pickup,
                delivery: delivery,
                tripStops: stops,
              ),
            );
          } else {
            final top = router.routerDelegate.navigatorKey.currentContext!;
            unawaited(
              top.openRequestCreate(
                pickup: pickup,
                delivery: delivery,
                tripStops: stops,
              ),
            );
          }
          await _settle(tester);
          expect(form, findsOneWidget);
          expect(tester.state(form), same(original));
          expect(find.text(_en.requestAlreadyOpen), findsOneWidget);
        }

        void expectRoute(String from, String to) {
          expect(
            [
              for (final end in [_en.requestFromLabel, _en.requestToLabel])
                tester.widget<AppRow>(formRow(end)).title,
            ],
            [from, to],
          );
        }

        await offerRoute();
        await tester.tap(find.text(_en.requestKeepRoute));
        await _settle(tester);
        expect(find.text('Blue backpack'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('step-0')));
        await _settle(tester);
        expectRoute('Paris', 'Algiers');
        expect(find.widgetWithText(ChoiceChip, 'Marseille'), findsNothing);

        await formNext(tester);
        await formNext(tester);
        await offerRoute();
        await tester.tap(find.text(_en.requestApplyRoute));
        await _settle(tester);
        expectRoute('Lyon', 'Oran');
        expect(find.widgetWithText(ChoiceChip, 'Marseille'), findsNWidgets(2));
        expect(find.widgetWithText(ChoiceChip, 'Paris'), findsNothing);
        await formNext(tester);
        await formNext(tester);
        expect(tester.state(form), same(original));
        expect(find.text('Blue backpack'), findsOneWidget);
        await _shutdown(tester);
      },
    );
  }

  group('the account moment', () {
    testWidgets('"Send a parcel": sign in, and the form opens over Home; '
        'Back returns to Home', (tester) async {
      final container = await _boot(tester, _Server());

      await tester.tap(_hero());
      await _settle(tester);
      _expectGate(AccountReason.postRequest);
      expect(_at(container).path, '/auth/continue');

      await _signInFromGate(tester);

      expect(container.read(sessionProvider), isA<SessionSignedIn>());
      expect(find.byType(RequestCreateScreen), findsOneWidget);
      expect(_at(container).path, '/requests/new');
      _expectFlowClosed();

      await _systemBack(tester);
      expect(find.byType(RequestCreateScreen), findsNothing);
      expect(_at(container).path, '/home');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(NotificationBell), findsOneWidget, reason: 'member');

      await _shutdown(tester);
    });

    testWidgets('"Add a journey": create an account, confirm the email, and '
        'the trip form opens', (tester) async {
      final server = _Server();
      final container = await _boot(tester, server);

      await tester.tap(_travelAction());
      await _settle(tester);
      _expectGate(AccountReason.postTrip);

      await tester.tap(_button(_en.accountGateEmail));
      await _settle(tester);
      await tester.enterText(_field(_en.authFullName), 'Amina Bouzid');
      await tester.enterText(_field(_en.authEmail), 'sender@example.com');
      await tester.enterText(_field(_en.authPassword), 'correct horse battery');
      await tester.enterText(_field(_en.authPhone), '+213555000111');
      await _acceptTerms(tester);
      await tester.tap(_button(_en.authSignUp));
      await _settle(tester);

      expect(server.posts('/api/auth/sign-up'), hasLength(1));
      expect(
        server.posts('/api/auth/sign-up').single.body['accept_terms'],
        isTrue,
      );
      expect(find.byType(VerifyEmailScreen), findsOneWidget);
      expect(find.byType(JourneyCreateScreen), findsNothing);

      await tester.enterText(
        find.descendant(
          of: find.byType(VerifyEmailScreen),
          matching: find.byType(EditableText),
        ),
        '123456',
      );
      await tester.tap(_button(_en.actionConfirm));
      await _settle(tester);

      expect(server.posts('/api/auth/verify-email'), hasLength(1));
      expect(find.byType(JourneyCreateScreen), findsOneWidget);
      expect(_at(container).path, '/journeys/new');
      _expectFlowClosed();

      await _systemBack(tester);
      expect(_at(container).path, '/home');

      await _shutdown(tester);
    });

    testWidgets('leaving the confirm-email screen still lets the action go '
        'ahead: the account exists', (tester) async {
      final container = await _boot(tester, _Server());

      await tester.tap(_hero());
      await _settle(tester);
      await tester.tap(_button(_en.accountGateEmail));
      await _settle(tester);
      await tester.enterText(_field(_en.authFullName), 'Amina Bouzid');
      await tester.enterText(_field(_en.authEmail), 'sender@example.com');
      await tester.enterText(_field(_en.authPassword), 'correct horse battery');
      await tester.enterText(_field(_en.authPhone), '+213555000111');
      await _acceptTerms(tester);
      await tester.tap(_button(_en.authSignUp));
      await _settle(tester);
      expect(find.byType(VerifyEmailScreen), findsOneWidget);

      await _systemBack(tester);

      expect(find.byType(RequestCreateScreen), findsOneWidget);
      _expectFlowClosed();
      expect(container.read(sessionProvider), isA<SessionSignedIn>());

      await _shutdown(tester);
    });

    testWidgets('closing the account screen, or Back, does nothing', (
      tester,
    ) async {
      final server = _Server();
      final container = await _boot(tester, server);

      await tester.tap(_hero());
      await _settle(tester);
      await tester.tap(find.byType(PageCloseButton));
      await _settle(tester);
      _expectFlowClosed();
      expect(find.byType(RequestCreateScreen), findsNothing);
      expect(_at(container).path, '/home');

      await tester.tap(_hero());
      await _settle(tester);
      await tester.tap(_button(_en.accountGateHaveAccount));
      await _settle(tester);
      await _systemBack(tester);
      expect(find.byType(AccountGateScreen), findsOneWidget);
      await _systemBack(tester);
      _expectFlowClosed();
      expect(find.byType(RequestCreateScreen), findsNothing);
      expect(_at(container).path, '/home');
      expect(container.read(sessionProvider), isA<SessionSignedOut>());
      _expectOnlyPublicReads(server);

      await _shutdown(tester);
    });

    testWidgets('a second tap while the account screen opens asks once', (
      tester,
    ) async {
      final container = await _boot(tester, _Server());
      final home = tester.element(find.byType(HomeScreen));

      final first = ensureAccount(home, AccountReason.generic);
      await tester.pump();
      final second = ensureAccount(home, AccountReason.generic);
      await _settle(tester);

      expect(find.byType(AccountGateScreen), findsOneWidget);
      expect(await second, isFalse);
      await tester.tap(find.byType(PageCloseButton));
      await _settle(tester);
      expect(await first, isFalse);
      expect(_at(container).path, '/home');

      await _shutdown(tester);
    });

    testWidgets('Back on a sign-in that is still answering: the action goes '
        'ahead once it does', (tester) async {
      final server = _Server();
      final answer = Completer<FakeResponse>();
      server.backend.handle('POST', '/api/auth/sign-in', (_) => answer.future);
      final container = await _boot(tester, server);

      await tester.tap(_hero());
      await _settle(tester);
      await tester.tap(_button(_en.accountGateHaveAccount));
      await _settle(tester);
      await tester.enterText(_field(_en.authEmail), 'sender@example.com');
      await tester.enterText(_field(_en.authPassword), 'correct horse battery');
      await tester.tap(_button(_en.authSignIn));
      await tester.pump();
      await _systemBack(tester);
      expect(find.byType(SignInScreen), findsNothing);
      _expectGate(AccountReason.postRequest);

      answer.complete(
        FakeResponse(200, {
          'access': fakeToken('sid-b', 'access'),
          'refresh': fakeToken('sid-b'),
          'user': meFixture(),
        }),
      );
      await _settle(tester);

      expect(container.read(sessionProvider), isA<SessionSignedIn>());
      expect(find.byType(RequestCreateScreen), findsOneWidget);
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('a sign-in the account screen\'s own button finishes is '
        'finished once, by that button', (tester) async {
      final container = await _boot(tester, _Server());

      await tester.tap(_hero());
      await _settle(tester);
      final gate = tester.element(
        find
            .descendant(
              of: find.byType(AccountGateScreen),
              matching: find.byWidgetPredicate((_) => true),
            )
            .first,
      );
      final signedIn = AccountGateScreen.finishingHere(
        gate,
        () => container
            .read(sessionProvider.notifier)
            .signIn(
              email: 'sender@example.com',
              password: 'correct horse battery',
            ),
      );
      await _settle(tester);
      await signedIn;

      expect(container.read(sessionProvider), isA<SessionSignedIn>());
      _expectGate(AccountReason.postRequest);

      finishSignIn(gate, AccountFlow.of(_router(container).state));
      await _settle(tester);

      expect(find.byType(RequestCreateScreen), findsOneWidget);
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('a new stack while the account screen is open answers "no"', (
      tester,
    ) async {
      final container = await _boot(tester, _Server());
      final home = tester.element(find.byType(HomeScreen));

      final pending = ensureAccount(home, AccountReason.generic);
      await _settle(tester);
      expect(find.byType(AccountGateScreen), findsOneWidget);
      _router(container).go('/discover/trips');
      await _settle(tester);

      expect(await pending, isFalse);
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('"Sign in" on guest Home returns to Home as the member', (
      tester,
    ) async {
      final container = await _boot(tester, _Server());

      await tester.tap(find.widgetWithText(TextButton, _en.authSignIn));
      await _settle(tester);
      await _signIn(tester);

      expect(container.read(sessionProvider), isA<SessionSignedIn>());
      expect(_at(container).path, '/home');
      expect(find.byType(NotificationBell), findsOneWidget);
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('"Post a parcel for this route" keeps the route through '
        'sign-in', (tester) async {
      final container = await _boot(tester, _Server());
      await _openList(tester, _en.homeLookTravelers);

      await tester.tap(find.text('Samira'));
      await _settle(tester);
      await tester.tap(_button(_en.tripPostForRoute));
      await _settle(tester);
      _expectGate(AccountReason.postRequest);

      await _signInFromGate(tester);

      final form = tester.widget<RequestCreateScreen>(
        find.byType(RequestCreateScreen),
      );
      expect(form.prefill?.pickup?.displayLabel, 'Paris');
      expect(form.prefill?.delivery?.displayLabel, 'Algiers');
      _expectFlowClosed();
      await _systemBack(tester);
      expect(_at(container).path, '/discover/trips');

      await _shutdown(tester);
    });

    testWidgets('"I can carry this" sends the signal once signed in', (
      tester,
    ) async {
      final server = _Server(journeys: [3]);
      await _boot(tester, server);

      await _openList(tester, _en.homeLookParcels);
      await tester.tap(find.text('Passport photos'));
      await _settle(tester);
      await tester.tap(_button(_en.requestCarryAction));
      await _settle(tester);
      _expectGate(AccountReason.carry);
      expect(server.posts('/api/discovery/requests/31/interest'), isEmpty);

      await _signInFromGate(tester);

      expect(
        server.backend
            .lastTo('POST', '/api/discovery/requests/31/interest')
            ?.body,
        {'journey_id': 3},
      );
      expect(server.posts('/api/discovery/requests/31/interest'), hasLength(1));
      expect(find.text(_en.actionDone), findsOneWidget);
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('a parcel\'s description appears once the guest signs in', (
      tester,
    ) async {
      final server = _Server(journeys: [3]);
      server.backend.on(
        'GET',
        '/api/parcels/31',
        const FakeResponse(200, {
          'id': 31,
          'sender_id': 7,
          'status': 'open',
          'products': [
            {
              'category': 'documents',
              'category_labels': {'en': 'Documents'},
              'description': 'Signed school records',
              'quantity': 1,
              'total_weight_kg': '0.50',
            },
          ],
        }),
      );
      await _boot(tester, server);

      await _openList(tester, _en.homeLookParcels);
      await tester.tap(find.text('Passport photos'));
      await _settle(tester);
      expect(find.text('Signed school records'), findsNothing);
      expect(find.text(_en.parcelProducts), findsNothing);
      expect(find.byType(SkeletonLines), findsNothing);
      expect(server.backend.to('GET', '/api/parcels/31'), isEmpty);
      _expectOnlyPublicReads(server);

      await tester.tap(_button(_en.requestCarryAction));
      await _settle(tester);
      await _signInFromGate(tester);

      expect(find.text('Signed school records'), findsOneWidget);

      await _shutdown(tester);
    });

    testWidgets('"I can carry this" says why when the trips read fails', (
      tester,
    ) async {
      final server = _Server(journeys: [3]);
      server.backend.on(
        'GET',
        '/api/journeys',
        const FakeResponse(404, {'detail': 'unavailable'}),
      );
      await _boot(tester, server);

      await _openList(tester, _en.homeLookParcels);
      await tester.tap(find.text('Passport photos'));
      await _settle(tester);
      await tester.tap(_button(_en.requestCarryAction));
      await _settle(tester);
      await _signInFromGate(tester);

      expect(server.posts('/api/discovery/requests/31/interest'), isEmpty);
      expect(
        find.text(_en.stateNotFoundBody),
        findsWidgets,
        reason: 'the failed trips read is said out loud, not dropped',
      );
      expect(
        _button(_en.requestCarryAction),
        findsOneWidget,
        reason: 'the carry can be tried again',
      );
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('"I can carry this" without a trip offers to add one', (
      tester,
    ) async {
      final server = _Server();
      await _boot(tester, server);

      await _openList(tester, _en.homeLookParcels);
      await tester.tap(find.text('Passport photos'));
      await _settle(tester);
      await tester.tap(_button(_en.requestCarryAction));
      await _settle(tester);
      await _signInFromGate(tester);

      expect(server.posts('/api/discovery/requests/31/interest'), isEmpty);
      expect(_button(_en.carryPublishTrip), findsOneWidget);
      await tester.tap(_button(_en.carryPublishTrip));
      await _settle(tester);
      expect(find.byType(JourneyCreateScreen), findsOneWidget);

      await _shutdown(tester);
    });

    testWidgets('an alert switched on as a guest is created once signed in', (
      tester,
    ) async {
      final server = _Server();
      final container = await _boot(tester, server);
      _router(container).push('/discover/people/$_personId');
      await _settle(tester);

      await tester.tap(find.byType(Switch).first);
      await _settle(tester);
      _expectGate(AccountReason.alert);
      await _signInFromGate(tester);

      expect(server.posts('/api/discovery/alerts'), hasLength(1));
      expect(_at(container).path, '/discover/people/$_personId');
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);
      _expectFlowClosed();

      await _shutdown(tester);
    });

    testWidgets('an alert from a person page follows their trips', (
      tester,
    ) async {
      final server = _Server(role: 'sender');
      final container = await _boot(tester, server);
      _router(container).push('/discover/people/$_personId');
      await _settle(tester);

      await tester.tap(find.byType(Switch).first);
      await _settle(tester);
      await _signInFromGate(tester);

      expect(
        server.posts('/api/discovery/alerts').single.body['watches'],
        'trips',
        reason: 'trips are the default side of a person page',
      );

      await _shutdown(tester);
    });

    testWidgets('an alert the member already has is not created twice', (
      tester,
    ) async {
      final server = _Server();
      server.alerts.add(
        alertFixture(
          9,
          watches: 'trips',
          subject: {'id': _personId, 'display_name': 'Nadia'},
        ),
      );
      final container = await _boot(tester, server);
      _router(container).push('/discover/people/$_personId');
      await _settle(tester);

      await tester.tap(find.byType(Switch).first);
      await _settle(tester);
      await _signInFromGate(tester);

      expect(server.posts('/api/discovery/alerts'), isEmpty);
      expect(server.backend.to('DELETE', '/api/discovery/alerts/9'), isEmpty);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, isTrue);

      await _shutdown(tester);
    });

    testWidgets('reporting a review asks for an account, then opens the '
        'report', (tester) async {
      final container = await _boot(tester, _Server());
      _router(container).push('/reviews/person/$_personId');
      await _settle(tester);

      await tester.tap(find.byTooltip(_en.reviewsMenuLabel));
      await _settle(tester);
      await tester.tap(find.text(_en.reviewsReportAction));
      await _settle(tester);
      _expectGate(AccountReason.report);
      await _signInFromGate(tester);

      expect(find.text(_en.reviewReportSheetTitle), findsOneWidget);
      expect(_at(container).path, '/reviews/person/$_personId');

      await _shutdown(tester);
    });

    testWidgets('My parcels, My trips, Messages and How Wassla works lead to '
        'the account screen', (tester) async {
      final container = await _boot(tester, _Server());

      await _openTab(tester, _en.navParcels);
      await tester.tap(_button(_en.guestAccountAction));
      await _settle(tester);
      _expectGate(AccountReason.deliveries);
      await tester.tap(find.byType(PageCloseButton));
      await _settle(tester);
      expect(_at(container).path, '/parcels');

      await _openTab(tester, _en.navTrips);
      await tester.tap(_button(_en.guestAccountAction));
      await _settle(tester);
      _expectGate(AccountReason.postTrip);
      await tester.tap(find.byType(PageCloseButton));
      await _settle(tester);
      expect(_at(container).path, '/trips');

      await _openTab(tester, _en.chatTitle);
      await tester.tap(_button(_en.guestAccountAction));
      await _settle(tester);
      _expectGate(AccountReason.chat);
      await tester.tap(find.byType(PageCloseButton));
      await _settle(tester);

      await _openProfile(tester, _en);
      await tester.tap(find.text(_en.guestHowItWorks));
      await _settle(tester);
      expect(find.byType(BenefitsScreen), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        if (find.byType(AccountGateScreen).evaluate().isNotEmpty) break;
        await tester.tap(find.byKey(const ValueKey('story-next')));
        await _settle(tester, 10);
      }
      _expectGate(AccountReason.generic);
      await _signInFromGate(tester);
      expect(find.byType(BenefitsScreen, skipOffstage: false), findsNothing);
      expect(_at(container).path, '/profile');
      _expectFlowClosed();

      await _shutdown(tester);
    });
  });

  group('How Wassla works for a member', () {
    for (final (locale, l) in [('en', _en), ('ar', _ar)]) {
      testWidgets('offers no account and closes, in $locale', (tester) async {
        final container = await _boot(
          tester,
          _Server(),
          member: true,
          store: _Store(locale: locale),
          size: const Size(360, 740),
        );
        final router = _router(container);
        router.push('/how-it-works');
        await _settle(tester);
        expect(find.text(l.actionSkip), findsNothing);
        await tester.tap(find.byType(PageCloseButton));
        await _settle(tester);
        expect(find.byType(BenefitsScreen), findsNothing);

        router.push('/how-it-works');
        await _settle(tester);
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.byKey(const ValueKey('story-next')));
          await _settle(tester);
        }
        expect(find.text(l.onboardingGetStarted), findsNothing);
        expect(_button(l.actionDone), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(_button(l.actionDone));
        await _settle(tester);
        expect(find.byType(BenefitsScreen), findsNothing);
        expect(find.byType(AccountGateScreen), findsNothing);
        expect(_at(container).path, '/home');

        await _shutdown(tester);
      });
    }
  });

  group('session expiry', () {
    // S-4: the member's screens end with the sign-in, public ones too; the
    // guest's tree starts on Home.
    testWidgets('on a public screen the member\'s screens end: the guest is '
        'on Home, and is told', (tester) async {
      final container = await _boot(tester, _Server(), member: true);
      expect(container.read(sessionProvider), isA<SessionSignedIn>());
      _router(container).push('/discover/trips');
      await _settle(tester);

      _expire(container);
      await _settle(tester);

      final guest = shownContainer(tester);
      expect(guest, isNot(same(container)));
      expect(_at(guest).path, '/home');
      expect(find.byType(SignInScreen, skipOffstage: false), findsNothing);
      expect(find.text(_en.guestSignedOutNotice), findsOneWidget);
      expect(find.byType(NotificationBell), findsNothing);

      await _openTab(tester, _en.chatTitle);
      await _openProfile(tester, _en);
      expect(find.text(_en.guestSignedOutNotice), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(SignedOutNotice),
          matching: find.byType(AppIconButton),
        ),
      );
      await _settle(tester);

      expect(find.text(_en.guestSignedOutNotice), findsNothing);
      final session = guest.read(sessionProvider);
      expect(session, isA<SessionSignedOut>());
      expect((session as SessionSignedOut).becauseExpired, isFalse);
      await _systemBack(tester);
      await _openTab(tester, _en.navHome);
      expect(find.text(_en.guestSignedOutNotice), findsNothing);

      await _shutdown(tester);
    });

    testWidgets('the notice\'s "Sign in" brings the member back to where '
        'they were', (tester) async {
      final container = await _boot(tester, _Server(), member: true);
      _expire(container);
      await _settle(tester);

      await tester.tap(
        find.descendant(
          of: find.byType(SignedOutNotice),
          matching: find.text(_en.authSignIn),
        ),
      );
      await _settle(tester);
      expect(find.text(_en.stateSessionExpiredTitle), findsOneWidget);
      await _signIn(tester);

      final next = shownContainer(tester);
      expect(next.read(sessionProvider), isA<SessionSignedIn>());
      expect(_at(next).path, '/home');
      expect(find.text(_en.guestSignedOutNotice), findsNothing);
      _expectFlowClosed();

      await _shutdown(tester);
    });

    // S-4: a private screen ends with its member; nothing of it is left to
    // return to. The notice on Home offers the sign-in.
    testWidgets('on a private screen: the screen ends with the member, the '
        'guest is on Home and is told', (tester) async {
      final container = await _boot(tester, _Server(), member: true);
      _router(container).push('/notifications');
      await _settle(tester);
      expect(_at(container).path, '/notifications');

      _expire(container);
      await _settle(tester);

      final guest = shownContainer(tester);
      expect(_at(guest).path, '/home');
      expect(
        _router(guest).routerDelegate.currentConfiguration.matches,
        hasLength(1),
        reason: 'no screen of the member under Home',
      );
      expect(
        find.byType(NotificationsScreen, skipOffstage: false),
        findsNothing,
      );
      expect(find.byType(SignInScreen, skipOffstage: false), findsNothing);
      expect(find.text(_en.guestSignedOutNotice), findsOneWidget);

      await _shutdown(tester);
    });

    // S-4: the member's Profile ends with the sign-in; the guest's tree
    // starts on Home.
    testWidgets('signing out on Profile: the guest is on Home, untold', (
      tester,
    ) async {
      final container = await _boot(tester, _Server(), member: true);
      await _openTab(tester, _en.chatTitle);
      await _openProfile(tester, _en);

      // Awaited while fake time runs; awaiting it bare would wait on timers
      // the test clock never fires.
      final out = container.read(sessionProvider.notifier).signOut();
      await _settle(tester);
      await out;

      expect(_at(shownContainer(tester)).path, '/home');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text(_en.guestSignedOutNotice), findsNothing);

      await _shutdown(tester);
    });

    testWidgets('signing out on Home with a slow keystore and slow reads: the '
        'guest\'s cards, no failure, nothing of the member\'s', (tester) async {
      final server = _Server();
      var slow = false;
      // The member and the guest are shown different cards, so a card left
      // over from the member is seen.
      Future<FakeResponse> listing(
        RecordedRequest r, {
        required FakeResponse member,
        required FakeResponse guest,
      }) async {
        if (r.headers.containsKey(_bearer)) return member;
        if (slow) await Future<void>.delayed(const Duration(milliseconds: 400));
        return guest;
      }

      server.backend
        ..handle(
          'GET',
          '/api/deals',
          (r) => r.headers.containsKey(_bearer)
              ? FakeResponse(200, {
                  'count': 1,
                  'next': null,
                  'previous': null,
                  'results': [
                    {
                      ...dealFixture(id: 7, status: 'in_transit'),
                      'activity_state': 'active',
                      'pickup_city': 'Algiers',
                      'delivery_city': 'Paris',
                      'pickup_confirmed_at': '2026-12-16T10:05:00Z',
                      'parcel': {
                        'title': 'Mounir',
                        'category': 'documents',
                        'weight_kg': '1.0',
                      },
                      'attention': {
                        'can_reveal_pickup_code': false,
                        'can_submit_pickup_code': false,
                        'can_reveal_delivery_code': false,
                        'can_submit_delivery_code': false,
                        'can_rate': false,
                      },
                    },
                  ],
                })
              : const FakeResponse(200, {
                  'count': 0,
                  'next': null,
                  'previous': null,
                  'results': <Object>[],
                }),
        )
        ..handle(
          'GET',
          '/api/discovery/trips',
          (r) => listing(
            r,
            member: discoveryPage([tripCardFixture(12, name: 'Mounir')]),
            guest: discoveryPage([tripCardFixture(11, name: 'Samira')]),
          ),
        )
        ..handle(
          'GET',
          '/api/discovery/requests',
          (r) => listing(
            r,
            member: discoveryPage(const []),
            guest: discoveryPage([
              requestCardFixture(31, title: 'Nadia parcel'),
            ]),
          ),
        );
      final storage = MemoryStorage({SessionCore.recordKey: signedInRecord()});
      final container = await _boot(tester, server, storage: storage);
      expect(container.read(sessionProvider), isA<SessionSignedIn>());
      expect(find.text(_en.homeParcelOnItsWay), findsOneWidget);
      await _openList(tester, _en.homeLookTravelers);
      expect(find.text('Mounir'), findsOneWidget);
      await _systemBack(tester);

      slow = true;
      final write = storage.writeGate = Completer<void>();
      Future<void>.delayed(const Duration(milliseconds: 250), write.complete);
      final out = container.read(sessionProvider.notifier).signOut();
      await _settle(tester);
      await out;
      await _settle(tester, 60);

      expect(
        shownContainer(tester).read(sessionProvider),
        isA<SessionSignedOut>(),
      );
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text(_en.homeQuestion), findsOneWidget);
      expect(find.text(_en.homeParcelOnItsWay), findsNothing);
      for (final (row, card) in [
        (_en.homeLookTravelers, 'Samira'),
        (_en.homeLookParcels, 'Nadia parcel'),
      ]) {
        await _openList(tester, row);
        expect(find.text(card), findsOneWidget);
        expect(find.text('Mounir', skipOffstage: false), findsNothing);
        expect(find.byType(InlineFailure, skipOffstage: false), findsNothing);
        expect(find.byType(StaleNote, skipOffstage: false), findsNothing);
        await _systemBack(tester);
      }

      await _shutdown(tester);
    });
  });

  group('a guest\'s request', () {
    FakeBackend unauthorized() => FakeBackend()
      ..on(
        'GET',
        '/api/discovery/trips',
        const FakeResponse(401, {'detail': 'unauthorized'}),
      )
      ..on('POST', '/api/auth/refresh', const FakeResponse(401, {}));

    test('a refusal is not retried; a cancelled or failed read is', () {
      ApiException failure(ApiFailureKind kind) =>
          ApiException(kind: kind, code: ApiErrorCode.unknown);
      expect(appRetry(0, failure(ApiFailureKind.rateLimited)), isNull);
      expect(appRetry(0, failure(ApiFailureKind.validation)), isNull);
      for (final kind in [
        ApiFailureKind.cancelled,
        ApiFailureKind.server,
        ApiFailureKind.offline,
      ]) {
        expect(appRetry(0, failure(kind)), isNotNull, reason: '$kind');
      }
    });

    test(
      'belongs to no sign-in: answered after a sign-in has finished, it is '
      'still the answer; a member\'s read is voided by its sign-out',
      () async {
        for (final guest in [true, false]) {
          final answer = Completer<FakeResponse>();
          final backend = FakeBackend()
            ..handle('GET', '/api/discovery/trips', (_) => answer.future)
            ..on('POST', '/api/auth/sign-out', const FakeResponse(205));
          final core = backend.session = coreFor(backend, signedIn: !guest);
          await core.load();
          final client = apiClientFor(backend);
          addTearDown(() => client.raw.close(force: true));

          final read = client.getObject('/api/discovery/trips');
          while (backend.requests.isEmpty) {
            await Future<void>.delayed(Duration.zero);
          }
          if (guest) {
            final attempt = core.reserve()!;
            await core.signedIn(
              attempt,
              SignIn(
                sid: 'sid-b',
                account: Account.fromJson(meFixture()),
                access: fakeToken('sid-b', 'access'),
                refresh: fakeToken('sid-b'),
              ),
            );
          } else {
            await core.end('sid-a', EndReason.signedOut);
          }
          answer.complete(const FakeResponse(200, {'state': 'results'}));

          if (guest) {
            expect(await read, {'state': 'results'});
          } else {
            await expectLater(
              read,
              throwsA(
                isA<ApiException>().having(
                  (e) => e.kind,
                  'kind',
                  ApiFailureKind.cancelled,
                ),
              ),
            );
          }
        }
      },
    );

    test('carries no bearer, and its 401 ends nothing and refreshes nothing, '
        'even with a member\'s sign-out still being sent', () async {
      final backend = unauthorized()
        ..handle(
          'POST',
          '/api/auth/sign-out',
          (_) => Completer<FakeResponse>().future,
        );
      final storage = MemoryStorage({
        SessionCore.recordKey: const SessionRecord(
          ended: [EndedSignIn('sid-a', 'a-refresh')],
        ).encode(),
      });
      final core = backend.session = coreFor(backend, storage: storage);
      await core.load();
      final writes = storage.writes;
      final client = apiClientFor(backend);

      await expectLater(
        client.getObject('/api/discovery/trips'),
        throwsA(anything),
      );

      final read = backend.to('GET', '/api/discovery/trips').single;
      expect(read.headers, isNot(contains(_bearer)));
      expect(backend.to('POST', '/api/auth/refresh'), isEmpty);
      expect(storage.writes, writes);
      expect(storage.record!.ended.single.sid, 'sid-a');
    });

    testWidgets('after a sign-out, the guest\'s first reads go without the '
        'member\'s bearer while the sign-out is still being sent, and the '
        'sign-out carries only its refresh token', (tester) async {
      final server = _Server();
      final signOut = Completer<FakeResponse>();
      server.backend.handle(
        'POST',
        '/api/auth/sign-out',
        (_) => signOut.future,
      );
      final storage = MemoryStorage({SessionCore.recordKey: signedInRecord()});
      final container = await _boot(tester, server, storage: storage);
      await _openTab(tester, _en.chatTitle);
      await _openProfile(tester, _en);
      final from = server.backend.requests.length;

      final out = container.read(sessionProvider.notifier).signOut();
      await _settle(tester);
      await _openTab(tester, _en.navHome);
      await _openList(tester, _en.homeLookTravelers);

      final sent = server.backend.requests.skip(from).toList();
      final signOutCall = sent.singleWhere(
        (r) => r.path == '/api/auth/sign-out',
      );
      expect(signOutCall.headers, isNot(contains(_bearer)));
      expect(signOutCall.body, {'refresh': fakeToken('sid-a')});
      expect(storage.record!.current, isNull);
      expect(
        storage.record!.ended.single.sid,
        'sid-a',
        reason: 'not yet heard',
      );
      final reads = sent.where((r) => r.path.startsWith('/api/discovery'));
      expect(reads, isNotEmpty);
      for (final r in reads) {
        expect(r.headers, isNot(contains(_bearer)), reason: r.path);
      }
      expect(server.backend.to('POST', '/api/auth/refresh'), isEmpty);

      signOut.complete(const FakeResponse(205));
      await _settle(tester, 5);
      await out;
      expect(storage.record!.ended, isEmpty);

      await _shutdown(tester);
    });

    testWidgets('a throttled read shows the throttle at once, asked once', (
      tester,
    ) async {
      final server = _Server();
      server.backend.on(
        'GET',
        '/api/discovery/trips',
        const FakeResponse(429, {'detail': 'throttled'}),
      );
      await _boot(tester, server);
      await _openList(tester, _en.homeLookTravelers);

      expect(server.backend.to('GET', '/api/discovery/trips'), hasLength(1));
      expect(find.textContaining(_en.stateRateLimitedBody), findsWidgets);
      await _settle(tester, 100);
      expect(server.backend.to('GET', '/api/discovery/trips'), hasLength(1));

      await _shutdown(tester);
    });
  });

  group('the guest surfaces fit', () {
    const small = Size(320, 640);

    Future<ProviderContainer> bootArabic(WidgetTester tester) async {
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      return _boot(
        tester,
        _Server(),
        store: _Store(locale: 'ar'),
        size: small,
      );
    }

    void expectAboveNavigation(WidgetTester tester, Finder target) {
      final bar = tester.getTopLeft(find.byType(AppNavigationBar)).dy;
      expect(tester.getBottomLeft(target).dy, lessThanOrEqualTo(bar));
    }

    testWidgets('at 320 px, 1.6x text, in Arabic, right to left', (
      tester,
    ) async {
      final container = await bootArabic(tester);
      final router = _router(container);

      expect(
        Directionality.of(tester.element(find.byType(HomeScreen))),
        TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      expectAboveNavigation(tester, _hero());
      for (final row in [_ar.homeLookTravelers, _ar.homeLookParcels]) {
        await _openList(tester, row);
        expect(_at(container).path, startsWith('/discover/'));
        expect(tester.takeException(), isNull, reason: row);
        await _systemBack(tester);
      }

      for (final tab in ['/parcels', '/trips', '/chat']) {
        router.go(tab);
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: tab);
        final action = find.widgetWithText(AppButton, _ar.guestAccountAction);
        await tester.ensureVisible(action);
        await _settle(tester, 5);
        expectAboveNavigation(tester, action);
      }

      router.go('/profile');
      await _settle(tester);
      expect(tester.takeException(), isNull);
      final howItWorks = find.text(_ar.guestHowItWorks);
      await tester.scrollUntilVisible(
        howItWorks,
        200,
        scrollable: find
            .descendant(
              of: find.byType(ProfileScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _settle(tester, 5);
      expect(tester.takeException(), isNull);
      expect(
        tester.getBottomLeft(howItWorks).dy,
        lessThanOrEqualTo(small.height - 34 + 0.5),
      );

      for (final reason in AccountReason.values) {
        router.push('/auth/continue?reason=${reason.wire}');
        await _settle(tester, 10);
        expect(tester.takeException(), isNull, reason: reason.wire);
        final email = find.widgetWithText(AppButton, _ar.accountGateEmail);
        await tester.scrollUntilVisible(
          email,
          200,
          scrollable: find
              .descendant(
                of: find.byType(AccountGateScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await _settle(tester, 5);
        expect(
          tester.getBottomLeft(email).dy,
          lessThanOrEqualTo(small.height - 34),
          reason: reason.wire,
        );
        await _systemBack(tester);
      }

      await expectHowItWorksFits(tester, router);

      await _shutdown(tester);
    });

    for (final landscape in const [Size(640, 320), Size(800, 360)]) {
      testWidgets('How Wassla works in landscape '
          '${landscape.width.toInt()}x${landscape.height.toInt()}, 1.6x text, '
          'in Arabic', (tester) async {
        // Booted upright: the splash's own landscape layout is not this test's.
        final container = await bootArabic(tester);
        tester.view.physicalSize = landscape;
        tester.view.padding = FakeViewPadding.zero;
        tester.view.viewPadding = FakeViewPadding.zero;
        await _settle(tester, 5);
        expect(tester.takeException(), isNull);

        await expectHowItWorksFits(tester, _router(container));

        await _shutdown(tester);
      });
    }
  });
}

/// Opens How Wassla works and turns through its three chapters, each laid out
/// without an overflow.
Future<void> expectHowItWorksFits(WidgetTester tester, GoRouter router) async {
  router.push('/how-it-works');
  await _settle(tester, 10);
  expect(find.byType(BenefitsScreen), findsOneWidget);
  expect(tester.takeException(), isNull, reason: 'chapter 1');
  for (final chapter in [2, 3]) {
    await tester.tap(find.byKey(const ValueKey('story-next')));
    await _settle(tester, 10);
    expect(tester.takeException(), isNull, reason: 'chapter $chapter');
  }
  await _systemBack(tester);
}
