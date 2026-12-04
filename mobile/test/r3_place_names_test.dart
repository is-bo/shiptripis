/// R3F: the app asks the server for names in the language it is showing.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/app/app_settings.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every request states the shown language, and a switch applies',
    () async {
      final backend = FakeBackend()
        ..on('GET', '/api/language', const FakeResponse(200, {}));
      final container = containerFor(backend);
      addTearDown(container.dispose);

      Future<String?> ask() async {
        await container.read(apiClientProvider).getObject('/api/language');
        return backend
                .lastTo('GET', '/api/language')!
                .headers['Accept-Language']
            as String?;
      }

      expect(await ask(), 'en');

      container.read(localeProvider.notifier).set(const Locale('ar'));
      expect(await ask(), 'ar');

      container.read(localeProvider.notifier).set(const Locale('fr'));
      expect(await ask(), 'fr');

      // Following the device again falls back to its language.
      container.read(localeProvider.notifier).set(null);
      expect(await ask(), 'en');
    },
  );

  test('the English tier label names a wilaya as a province', () async {
    final en = await L.delegate.load(const Locale('en'));

    expect(en.placeTierWilaya('Jijel'), 'Jijel Province');
  });
}
