/// The device, language, text-scale and accessibility matrix every redesigned
/// screen is held to.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/design/components/navigation.dart';
import 'package:shiptrip/design/layout/app_scaffold.dart';
import 'package:shiptrip/l10n/app_localizations.dart';

import 'harness.dart';

/// Pumps one screen over its own fixtures on a given device and language.
typedef UxMatrixPump =
    Future<void> Function(
      WidgetTester tester,
      DeviceProfile device,
      Locale locale,
    );

/// Finds the one primary action of the screen after it has been pumped.
typedef UxPrimary = Finder Function(WidgetTester tester, L l, Locale locale);

/// One screen in the matrix: its name, how to build it, and its primary action.
class UxMatrixScreen {
  const UxMatrixScreen({
    required this.name,
    required this.pump,
    required this.primary,
  });

  final String name;
  final UxMatrixPump pump;
  final UxPrimary primary;
}

/// The app shell's docked bar around a tab screen, matching `AppShell`'s
/// layout so a tab's primary action is held above the navigation bar.
class MatrixShell extends StatelessWidget {
  const MatrixShell({
    required this.child,
    required this.currentIndex,
    super.key,
  });

  final Widget child;
  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final visible = MediaQuery.viewInsetsOf(context).bottom == 0;
    return NavigationInsetScope(
      inset: visible ? AppNavigationBar.occupiedHeight(context) : 0,
      barIsVisible: visible,
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        body: child,
        bottomNavigationBar: visible
            ? AppNavigationBar(
                destinations: [
                  NavDestination(
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home_rounded,
                    label: l.navHome,
                  ),
                  NavDestination(
                    icon: Icons.inventory_2_outlined,
                    selectedIcon: Icons.inventory_2_rounded,
                    label: l.navParcels,
                  ),
                  NavDestination(
                    icon: Icons.flight_takeoff_outlined,
                    selectedIcon: Icons.flight_takeoff_rounded,
                    label: l.navTrips,
                  ),
                  NavDestination(
                    icon: Icons.forum_outlined,
                    selectedIcon: Icons.forum_rounded,
                    label: l.chatTitle,
                  ),
                ],
                currentIndex: currentIndex,
                onSelect: (_) {},
              )
            : null,
      ),
    );
  }
}

/// A device profile for the matrix: real phone sizes, the home-indicator
/// inset at the bottom, and the text scale under test.
DeviceProfile matrixDevice(Size size, double textScale) => DeviceProfile(
  name:
      '${size.width.toInt()}x${size.height.toInt()} @${textScale.toStringAsFixed(1)}',
  size: size,
  viewPadding: const EdgeInsets.only(bottom: 34),
  textScale: textScale,
);

double _bottomLimit(WidgetTester tester, DeviceProfile device) {
  final navBar = find.byType(AppNavigationBar);
  return navBar.evaluate().isNotEmpty
      ? tester.getTopLeft(navBar.first).dy
      : device.size.height - device.viewPadding.bottom;
}

Rect? _rectOf(WidgetTester tester, Finder finder) {
  if (finder.evaluate().isEmpty) return null;
  try {
    return tester.getRect(finder.first);
  } on StateError {
    return null;
  }
}

bool _withinViewport(Rect rect, double width, double bottom) =>
    rect.top >= -0.5 &&
    rect.bottom <= bottom + 0.5 &&
    rect.left >= -0.5 &&
    rect.right <= width + 0.5;

/// Brings the screen's primary action into view (scrolling a growing list when
/// it is not built yet) and asserts it clears the viewport, the bottom
/// navigation bar and the system bottom inset.
Future<void> expectPrimaryReachable(
  WidgetTester tester,
  UxMatrixScreen screen,
  DeviceProfile device,
  Locale locale,
) async {
  final l = lookupL(locale);
  final finder = screen.primary(tester, l, locale);
  final reason = '${screen.name} on ${device.name} in ${locale.languageCode}';

  Rect? rect;
  for (var i = 0; i < 120; i++) {
    final bottom = _bottomLimit(tester, device);
    rect = _rectOf(tester, finder);
    if (rect != null && _withinViewport(rect, device.size.width, bottom)) {
      break;
    }
    final scrollables = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    final count = scrollables.evaluate().length;
    if (count == 0) break;
    final direction = rect != null && rect.top < 0 ? 1.0 : -1.0;
    await tester.drag(
      scrollables.at(count - 1),
      Offset(0, direction * 200),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
  }

  expect(finder, findsWidgets, reason: '$reason: primary action is missing');
  final bottom = _bottomLimit(tester, device);
  final finalRect = _rectOf(tester, finder);
  expect(
    finalRect,
    isNotNull,
    reason: '$reason: primary action was not built after scrolling',
  );
  expect(
    finalRect!.top >= -0.5,
    isTrue,
    reason: '$reason: primary action starts above the viewport at $finalRect',
  );
  expect(
    finalRect.left >= -0.5 && finalRect.right <= device.size.width + 0.5,
    isTrue,
    reason: '$reason: primary action is outside the width at $finalRect',
  );
  expect(
    finalRect.bottom <= bottom + 0.5,
    isTrue,
    reason:
        '$reason: primary action ends at ${finalRect.bottom}, below the safe '
        'limit $bottom',
  );
}
