import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shiptrip/app/router.dart';
import 'package:shiptrip/core/session/session.dart';
import 'package:shiptrip/features/common/not_found_screen.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'support/fake_api.dart';

class _SignedOut extends SessionController {
  @override
  SessionState build() => const SessionSignedOut();
}

void main() {
  testWidgets('unknown address works signed out and goes to Home', (
    tester,
  ) async {
    final l = lookupL(const Locale('en'));
    final router = GoRouter(
      initialLocation: '/does-not-exist',
      routes: [
        GoRoute(
          path: '/home',
          name: Routes.home,
          builder: (_, _) => const Scaffold(body: Text('home')),
        ),
      ],
      errorBuilder: (_, _) => const RouteNotFoundScreen(),
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionProvider.overrideWith(_SignedOut.new),
          fakeApiClient(FakeBackend()),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          supportedLocales: const [Locale('en'), Locale('fr'), Locale('ar')],
          localizationsDelegates: L.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(l.notFoundTitle), findsOneWidget);
    expect(find.text(l.notFoundBody), findsOneWidget);
    await tester.tap(find.text(l.notFoundGoHome));
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });
}
