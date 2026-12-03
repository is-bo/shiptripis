/// The phone's stored language and appearance (brief Fix 1).
///
/// `main()` reads both before the first frame, so a dark screen opens dark,
/// and a choice made on the appearance screen is kept on the phone.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/core/push/notification_socket.dart';
import 'package:shiptrip/core/push/push_coordinator.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/core/session/token_store.dart';
import 'package:shiptrip/features/home/home_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

void main() {
  testWidgets('a stored dark choice paints the very first frame dark', (
    tester,
  ) async {
    final tokens = FakeTokenStore(themeMode: 'dark');
    final settings = DeviceSettings();
    await loadDeviceSettings(settings, tokens);
    expect(settings.themeMode, ThemeMode.dark);

    final backend = discoveryBackend();
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        tokenStoreProvider.overrideWithValue(tokens),
        sessionCoreProvider.overrideWithValue(backend.session),
        deviceSettingsProvider.overrideWithValue(settings),
        fakeApiClient(backend),
        notificationSocketProvider.overrideWithValue(
          NotificationSocket(connector: (_, _) async => _IdleConnection()),
        ),
      ],
    );
    addTearDown(container.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 915);
    addTearDown(tester.view.reset);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, 5);
    });

    await launchPumped(tester, container);
    await pumpMemberApp(tester, backend.session, () => container);

    // The first frame, before anything async could switch the theme.
    final home = tester.element(find.byType(HomeScreen));
    expect(Theme.of(home).brightness, Brightness.dark);
    await _settle(tester);
  });

  test('stored appearance resolves; missing, unknown and unreadable are '
      'light, and the language follows the device', () async {
    Future<DeviceSettings> load(FakeTokenStore tokens) async {
      final settings = DeviceSettings();
      await loadDeviceSettings(settings, tokens);
      return settings;
    }

    expect(
      (await load(FakeTokenStore(themeMode: 'dark'))).themeMode,
      ThemeMode.dark,
    );
    expect(
      (await load(FakeTokenStore(themeMode: 'system'))).themeMode,
      ThemeMode.system,
    );
    expect(
      (await load(FakeTokenStore(themeMode: 'light'))).themeMode,
      ThemeMode.light,
    );
    expect((await load(FakeTokenStore())).themeMode, ThemeMode.light);
    expect(
      (await load(FakeTokenStore(themeMode: 'sepia'))).themeMode,
      ThemeMode.light,
    );

    final stored = await load(FakeTokenStore(locale: 'ar'));
    expect(stored.locale, const Locale('ar'));
    final absent = await load(FakeTokenStore(locale: 'xx'));
    expect(absent.locale, isNull);

    final unreadable = MemoryStorage()..readError = Exception('keystore');
    final settings = DeviceSettings();
    await loadDeviceSettings(settings, TokenStore(unreadable));
    expect(settings.locale, isNull);
    expect(settings.themeMode, ThemeMode.light);
  });

  test('two quick choices leave the last one stored, whatever the storage '
      'does', () async {
    // The first write is held long enough for a second, unordered write to
    // overtake it: the phone's write queue must still keep the last choice.
    final storage = _FirstWriteSlow();
    final container = ProviderContainer(
      overrides: [
        tokenStoreProvider.overrideWithValue(TokenStore(storage)),
        deviceSettingsProvider.overrideWithValue(DeviceSettings()),
      ],
    );
    addTearDown(container.dispose);

    final theme = container.read(themeModeProvider.notifier);
    theme.set(ThemeMode.dark);
    theme.set(ThemeMode.light);
    expect(
      container.read(themeModeProvider),
      ThemeMode.light,
      reason: 'the screen changes at once',
    );

    storage.hold.complete();
    await storage.firstDone.future;
    await storage.secondDone.future;
    expect(storage.values['app.theme_mode'], 'light');
  });
}

/// A connection that says nothing, as the whole-app tests use.
class _IdleConnection implements NotificationSocketConnection {
  final _controller = StreamController<dynamic>();

  @override
  Stream<dynamic> get stream => _controller.stream;

  @override
  Future<void> close() async {
    if (!_controller.isClosed) await _controller.close();
  }
}

/// A keystore whose first appearance write waits for [hold]; every later one
/// lands whenever it is called.
class _FirstWriteSlow extends MemoryStorage {
  final hold = Completer<void>();
  final firstDone = Completer<void>();
  final secondDone = Completer<void>();
  var _themeWrites = 0;

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final first = key == 'app.theme_mode' && _themeWrites++ == 0;
    if (first) await hold.future;
    await super.write(
      key: key,
      value: value,
      iOptions: iOptions,
      aOptions: aOptions,
      lOptions: lOptions,
      webOptions: webOptions,
      mOptions: mOptions,
      wOptions: wOptions,
    );
    if (first) {
      firstDone.complete();
    } else if (key == 'app.theme_mode' && !secondDone.isCompleted) {
      secondDone.complete();
    }
  }
}

Future<void> _settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
