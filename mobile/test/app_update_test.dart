/// The forced update and the offer of a new version, over the whole app: the
/// server's number and Google Play's answer come in at their real channels.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/app/app_update.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/token_store.dart';
import 'package:shiptrip/features/home/home_screen.dart';
import 'package:shiptrip/features/update/app_update_screens.dart';
import 'package:shiptrip/l10n/app_localizations.dart';
import 'package:shiptrip/l10n/app_localizations_ar.dart';
import 'package:shiptrip/l10n/app_localizations_en.dart';
import 'package:shiptrip/l10n/app_localizations_fr.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

const _path = '/api/app/version';
final _en = LEn();

FakeResponse _minimum(Object? build) =>
    FakeResponse(200, {'minimum_android_build': build});

/// Google Play and the browser of one phone.
class _Play {
  _Play({this.available}) {
    _mock('de.ffuf.in_app_update/methods', (call) async {
      calls.add(call.method);
      if (call.method != 'checkForUpdate') {
        final failure = updateFailure;
        if (failure != null) throw PlatformException(code: failure);
        return null;
      }
      if (!installedFromPlay) throw PlatformException(code: 'TASK_FAILURE');
      return {
        'updateAvailability': available == null ? 1 : 2,
        'immediateAllowed': available != null && immediate,
        'flexibleAllowed': false,
        'availableVersionCode': available ?? 0,
        'installStatus': 0,
        'packageName': 'eu.wassla.app',
        'updatePriority': 0,
      };
    });
    _mock('plugins.flutter.io/url_launcher', (call) async {
      if (call.method == 'launch') {
        opened.add((call.arguments as Map)['url'] as String);
      }
      return storeOpens;
    });
  }

  int? available;
  bool immediate = true;
  bool installedFromPlay = true;
  bool storeOpens = true;
  String? updateFailure;
  final calls = <String>[];
  final opened = <String>[];

  static void _mock(
    String name,
    Future<Object?> Function(MethodCall call) handler,
  ) {
    final channel = MethodChannel(name);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }
}

void _installed(String build) => PackageInfo.setMockInitialValues(
  appName: 'Wassla',
  packageName: 'eu.wassla.app',
  version: '1.0.6',
  buildNumber: build,
  buildSignature: '',
);

class _IdleConnection implements NotificationSocketConnection {
  final _events = StreamController<dynamic>();

  @override
  Stream<dynamic> get stream => _events.stream;

  @override
  Future<void> close() async {
    if (!_events.isClosed) await _events.close();
  }
}

class _Phone {
  _Phone({this.guest = false, this.locale});

  final bool guest;
  final Locale? locale;
  final backend = discoveryBackend()
    ..fallback = ((_) => const FakeResponse(200, <Object>[]));
  final tokens = FakeTokenStore();
  late final session = guest
      ? coreFor(backend, signedIn: false)
      : backend.session;

  Future<void> open(WidgetTester tester, {Size size = const Size(360, 740)}) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, 5);
    });
    return pumpMemberApp(
      tester,
      session,
      () => ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          tokenStoreProvider.overrideWithValue(tokens),
          sessionCoreProvider.overrideWithValue(session),
          deviceSettingsProvider.overrideWithValue(
            DeviceSettings()..locale = locale,
          ),
          fakeApiClient(backend),
          notificationSocketProvider.overrideWith(
            (ref) => NotificationSocket(
              connector: (_, _) async => _IdleConnection(),
            ),
          ),
        ],
      ),
    ).then((_) => _settle(tester));
  }
}

Future<void> _settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _leaveAndReturn(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  // The refresher measures the absence on the real clock.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 1100)),
  );
  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  await _settle(tester);
}

void main() {
  final blocked = find.byType(UpdateRequiredScreen);
  final home = find.byType(HomeScreen);
  final offer = find.text(_en.updateOfferTitle);

  setUp(() => _installed('7'));

  group('the forced update', () {
    for (final guest in [true, false]) {
      testWidgets('an older build sees only the update screen '
          '(${guest ? 'guest' : 'member'})', (tester) async {
        _Play();
        final phone = _Phone(guest: guest)
          ..backend.on('GET', _path, _minimum(8));
        await phone.open(tester);

        expect(blocked, findsOneWidget);
        expect(find.text(_en.updateRequiredTitle), findsOneWidget);
        expect(home, findsNothing);
        expect(find.byType(Navigator), findsNothing);
      });
    }

    for (final minimum in [0, 7]) {
      testWidgets('build 7 stays open at a minimum of $minimum', (
        tester,
      ) async {
        _Play();
        final phone = _Phone()..backend.on('GET', _path, _minimum(minimum));
        await phone.open(tester);

        expect(home, findsOneWidget);
        expect(blocked, findsNothing);
        expect(phone.backend.to('GET', _path), hasLength(1));
      });
    }

    for (final (name, answer) in [
      ('a server error', const FakeResponse(503)),
      ('an older server without the answer', const FakeResponse(404)),
      ('an answer without the number', const FakeResponse(200)),
      ('a number that is not whole', _minimum('8')),
    ]) {
      testWidgets('$name stops nobody', (tester) async {
        _Play();
        final phone = _Phone()..backend.on('GET', _path, answer);
        await phone.open(tester);

        expect(home, findsOneWidget);
        expect(blocked, findsNothing);
      });
    }

    testWidgets('a build that cannot be read stops nobody', (tester) async {
      _installed('');
      _Play();
      final phone = _Phone()..backend.on('GET', _path, _minimum(8));
      await phone.open(tester);

      expect(home, findsOneWidget);
    });

    testWidgets('an iPhone is never stopped by the Android number', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final play = _Play(available: 9);
        final phone = _Phone()..backend.on('GET', _path, _minimum(8));
        await phone.open(tester);

        expect(home, findsOneWidget);
        expect(offer, findsNothing);
        expect(play.calls, isEmpty);
        expect(phone.backend.to('GET', _path), isEmpty);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('coming back to the app asks again, a failed read keeps the '
        'answer, and a lowered number opens the app', (tester) async {
      _Play();
      final phone = _Phone()..backend.on('GET', _path, _minimum(7));
      await phone.open(tester);
      expect(home, findsOneWidget);

      phone.backend.on('GET', _path, _minimum(8));
      await _leaveAndReturn(tester);
      expect(blocked, findsOneWidget);
      expect(home, findsNothing);

      phone.backend.on('GET', _path, const FakeResponse(503));
      await _leaveAndReturn(tester);
      expect(blocked, findsOneWidget);

      phone.backend.on('GET', _path, _minimum(7));
      await _leaveAndReturn(tester);
      expect(blocked, findsNothing);
      expect(home, findsOneWidget);
    });

    testWidgets('nothing opens over it: a link waits underneath', (
      tester,
    ) async {
      _Play();
      final phone = _Phone()..backend.on('GET', _path, _minimum(8));
      await phone.open(tester);

      shownContainer(tester).read(routerProvider).go('/profile');
      await _settle(tester);

      expect(blocked, findsOneWidget);
      expect(find.byType(Navigator), findsNothing);
    });

    testWidgets('Update opens Google Play\'s own screen', (tester) async {
      final play = _Play(available: 8);
      final phone = _Phone()..backend.on('GET', _path, _minimum(8));
      await phone.open(tester);

      await tester.tap(find.text(_en.updateAction));
      await _settle(tester);

      expect(play.calls, ['checkForUpdate', 'performImmediateUpdate']);
      expect(play.opened, isEmpty);
      // Closed without updating: still stopped, and the button works again.
      play.updateFailure = 'USER_DENIED_UPDATE';
      await tester.tap(find.text(_en.updateAction));
      await _settle(tester);
      expect(play.opened, isEmpty);
      expect(blocked, findsOneWidget);
      expect(find.text(_en.updateOpenFailed), findsNothing);
    });

    for (final (name, prepare) in <(String, void Function(_Play))>[
      ('not from Google Play', (p) => p.installedFromPlay = false),
      ('no update Google Play can install', (p) => p.immediate = false),
      ('a failed update', (p) => p.updateFailure = 'IN_APP_UPDATE_FAILED'),
    ]) {
      testWidgets('$name: Update opens the store page', (tester) async {
        final play = _Play(available: 8);
        prepare(play);
        final phone = _Phone()..backend.on('GET', _path, _minimum(8));
        await phone.open(tester);

        await tester.tap(find.text(_en.updateAction));
        await _settle(tester);

        expect(play.opened, [
          'https://play.google.com/store/apps/details?id=eu.wassla.app',
        ]);
      });
    }

    testWidgets('when nothing opens, it says so', (tester) async {
      _Play()
        ..installedFromPlay = false
        ..storeOpens = false;
      final phone = _Phone()..backend.on('GET', _path, _minimum(8));
      await phone.open(tester);

      await tester.tap(find.text(_en.updateAction));
      await _settle(tester);

      expect(find.text(_en.updateOpenFailed), findsOneWidget);
    });
  });

  group('the offer of a new version', () {
    testWidgets('is made once for each version, on Home', (tester) async {
      final play = _Play(available: 8);
      final phone = _Phone()..backend.on('GET', _path, _minimum(0));
      await phone.open(tester);
      expect(offer, findsOneWidget);

      await tester.tap(find.text(_en.actionNotNow));
      await _settle(tester);
      expect(offer, findsNothing);
      expect(play.calls, ['checkForUpdate']);

      // The next launch, same version: silent. A newer one: offered.
      await tester.pumpWidget(const SizedBox.shrink());
      await phone.open(tester);
      expect(offer, findsNothing);

      play.available = 9;
      await tester.pumpWidget(const SizedBox.shrink());
      await phone.open(tester);
      expect(offer, findsOneWidget);
    });

    testWidgets('a guest is offered it too, and Update starts it', (
      tester,
    ) async {
      final play = _Play(available: 8);
      final phone = _Phone(guest: true)..backend.on('GET', _path, _minimum(0));
      await phone.open(tester);

      await tester.tap(find.text(_en.updateAction));
      await _settle(tester);

      expect(offer, findsNothing);
      expect(play.calls.last, 'performImmediateUpdate');
    });

    testWidgets('waits while another screen is on top', (tester) async {
      final play = _Play();
      final phone = _Phone()..backend.on('GET', _path, _minimum(0));
      await phone.open(tester);
      final router = shownContainer(tester).read(routerProvider);
      router.push<void>('/profile/language').ignore();
      await _settle(tester);

      play.available = 8;
      shownContainer(tester).invalidate(availableUpdateProvider);
      await _settle(tester);
      expect(offer, findsNothing);

      router.pop();
      await _settle(tester);
      expect(offer, findsOneWidget);
    });

    testWidgets('is not made without an update or outside Google Play', (
      tester,
    ) async {
      final play = _Play();
      final phone = _Phone()..backend.on('GET', _path, _minimum(0));
      await phone.open(tester);
      expect(offer, findsNothing);

      play
        ..available = 8
        ..installedFromPlay = false;
      shownContainer(tester).invalidate(availableUpdateProvider);
      await _settle(tester);
      expect(offer, findsNothing);
    });

    test('a keystore that fails answers no, and offers later', () async {
      final storage = MemoryStorage()..writeError = StateError('full');
      final store = TokenStore(storage);
      expect(await store.claimUpdateOffer(8), isFalse);
      storage.writeError = null;
      expect(await store.claimUpdateOffer(8), isTrue);
      expect(await store.claimUpdateOffer(8), isFalse);
      expect(await store.claimUpdateOffer(9), isTrue);
    });
  });

  group('in every language on a 360 px phone', () {
    for (final (code, L l) in [('en', _en), ('fr', LFr()), ('ar', LAr())]) {
      testWidgets('$code: both messages fit, large text included', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        _Play(available: 8);
        final phone = _Phone(locale: Locale(code))
          ..backend.on('GET', _path, _minimum(0));
        await phone.open(tester, size: const Size(360, 640));
        expect(find.text(l.updateOfferTitle), findsOneWidget);
        expect(find.text(l.updateAction).hitTestable(), findsOneWidget);
        expect(find.text(l.actionNotNow).hitTestable(), findsOneWidget);

        phone.backend.on('GET', _path, _minimum(8));
        await _leaveAndReturn(tester);
        expect(find.text(l.updateRequiredTitle), findsOneWidget);
        expect(find.text(l.updateRequiredBody), findsOneWidget);
        expect(find.text(l.updateAction).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
