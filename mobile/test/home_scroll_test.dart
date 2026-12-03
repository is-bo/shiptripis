/// Home keeps every section alive while it is open (brief Fix 3).
///
/// The page used to be a lazy list: a section scrolled far away was disposed,
/// and scrolling back rebuilt it, re-read its provider and showed a skeleton
/// of a different height before the content — the page jumped up and down
/// under the finger. These tests scroll to the end and back three times and
/// check that each read happened once and that a row above the fold did not
/// move.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/features/home/home_screen.dart';

import 'support/discovery_harness.dart';
import 'support/fake_api.dart';
import 'support/harness.dart';

/// A server with enough on every Home section to scroll well past a phone.
FakeBackend _longHome() {
  final routes = [usualRouteFixture()];
  return discoveryBackend()
    ..on(
      'GET',
      '/api/discovery/matches',
      senderMatches([
        senderMatchGroup(5, [
          travelerCandidateFixture(101, name: 'Karim'),
          travelerCandidateFixture(102, name: 'Nadia'),
          travelerCandidateFixture(103, name: 'Omar'),
        ]),
        senderMatchGroup(6, [
          travelerCandidateFixture(104, name: 'Lina'),
          travelerCandidateFixture(105, name: 'Samir'),
        ]),
        senderMatchGroup(7, [travelerCandidateFixture(106, name: 'Yasmine')]),
      ]),
    )
    ..on(
      'GET',
      '/api/discovery/trips',
      discoveryPage([
        for (var i = 1; i <= 6; i++)
          tripCardFixture(i, name: 'Traveler $i'),
      ]),
    )
    ..on(
      'GET',
      '/api/discovery/people',
      discoveryPage([
        for (var i = 1; i <= 6; i++)
          profileCardFixture(
            id: 'p-$i',
            name: 'Person $i',
            routes: routes,
          ),
      ]),
    )
    ..on(
      'GET',
      '/api/discovery/profile/me',
      FakeResponse(200, ownProfileFixture(showPrompt: true, routes: routes)),
    );
}

/// The reads Home makes, one route per section.
const _sectionReads = [
  '/api/discovery/matches',
  '/api/discovery/trips',
  '/api/discovery/people',
  '/api/discovery/profile/me',
  '/api/parcels',
  '/api/deals',
];

/// The page's own scroll view: the outermost vertical one. The card carousels
/// scroll sideways and are not the page.
ScrollableState _page(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .firstWhere((state) => state.position.axis == Axis.vertical);

/// Scrolls the page to its end in screen-sized steps, so every child the
/// lazy list would build on the way is built.
Future<void> _scrollToEnd(WidgetTester tester) async {
  final position = _page(tester).position;
  final step = position.viewportDimension * 0.8;
  var stable = 0;
  for (var i = 0; i < 80 && stable < 3; i++) {
    final before = position.pixels;
    position.jumpTo(
      (before + step).clamp(0, position.maxScrollExtent).toDouble(),
    );
    await tester.pumpAndSettle();
    stable = position.pixels == before ? stable + 1 : 0;
  }
}

void main() {
  testWidgets('scrolling to the end and back reads each section once and '
      'moves nothing', (tester) async {
    final backend = _longHome();
    await pumpDiscovery(
      tester,
      const HomeScreen(),
      backend,
      device: DeviceProfile.android,
    );

    final anchor = find.text('Matches for you');
    expect(anchor, findsOneWidget);
    final anchorTop = tester.getTopLeft(anchor).dy;

    for (final path in _sectionReads) {
      expect(
        backend.to('GET', path).length,
        lessThanOrEqualTo(1),
        reason: '$path is not read twice before anything scrolls',
      );
    }

    for (var round = 0; round < 3; round++) {
      await _scrollToEnd(tester);
      _page(tester).position.jumpTo(0);
      await tester.pumpAndSettle();
    }

    for (final path in _sectionReads) {
      expect(
        backend.to('GET', path),
        hasLength(1),
        reason: '$path is not re-read when a section returns on screen',
      );
    }
    expect(tester.getTopLeft(anchor).dy, anchorTop);
  });

  testWidgets('pull to refresh still re-reads every section, once', (
    tester,
  ) async {
    final backend = _longHome();
    await pumpDiscovery(
      tester,
      const HomeScreen(),
      backend,
      device: DeviceProfile.android,
    );
    final before = {
      for (final path in _sectionReads) path: backend.to('GET', path).length,
    };

    await tester.drag(find.byType(Scrollable).first, const Offset(0, 400));
    await tester.pumpAndSettle();

    for (final path in _sectionReads) {
      expect(
        backend.to('GET', path),
        hasLength(before[path]! + 1),
        reason: '$path is re-read exactly once by pull to refresh',
      );
    }
  });
}
