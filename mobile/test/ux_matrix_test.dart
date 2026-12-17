/// UX redesign phase 5, part B: devices, languages, text scale and
/// accessibility for every redesigned screen.
///
/// Every screen is pumped over the same fixtures as its own `ux_*_test.dart`
/// on four phone shapes (320 x 640, 360 x 760, 412 x 915 and landscape
/// 844 x 390), in English, French and Arabic, at text scale 1.0 and 1.3, and
/// at 2.0 on 360 x 760 in English and Arabic. A home-indicator inset of 34 px
/// sits at the bottom everywhere. Each combination asserts no layout exception
/// and that the screen's primary action can be reached by scrolling and clears
/// the bottom navigation bar and the system inset. On 360 x 760 in English
/// and Arabic the four accessibility guidelines must also pass.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/core/format/locale_formats.dart';

import 'support/harness.dart';
import 'support/ux_matrix.dart';
import 'ux_discovery_problems_test.dart';
import 'ux_handover_test.dart';
import 'ux_home_test.dart';
import 'ux_lists_test.dart';
import 'ux_messages_test.dart';
import 'ux_offer_payment_test.dart';
import 'ux_parcel_workspace_test.dart';
import 'ux_profile_test.dart';
import 'ux_trip_dashboard_test.dart';

const _sizes = <Size>[
  Size(320, 640),
  Size(360, 760),
  Size(412, 915),
  Size(844, 390),
];

const _locales = <Locale>[Locale('en'), Locale('fr'), Locale('ar')];

const _a11yDevice = DeviceProfile(
  name: '360x760',
  size: Size(360, 760),
  viewPadding: EdgeInsets.only(bottom: 34),
);

List<UxMatrixScreen> _screens() => [
  ...uxHomeMatrixScreens(),
  ...uxListsMatrixScreens(),
  ...uxTripDashboardMatrixScreens(),
  ...uxParcelWorkspaceMatrixScreens(),
  ...uxMessagesMatrixScreens(),
  ...uxOfferPaymentMatrixScreens(),
  ...uxHandoverMatrixScreens(),
  ...uxProfileMatrixScreens(),
  ...uxDiscoveryProblemsMatrixScreens(),
];

void main() {
  setUpAll(LocaleFormats.ensureInitialized);

  for (final screen in _screens()) {
    group(screen.name, () {
      for (final locale in _locales) {
        for (final size in _sizes) {
          for (final scale in const [1.0, 1.3]) {
            final device = matrixDevice(size, scale);
            testWidgets('${device.name} ${locale.languageCode}', (
              tester,
            ) async {
              await _checkCombination(tester, screen, device, locale);
            });
          }
        }
      }

      for (final language in const ['en', 'ar']) {
        final locale = Locale(language);
        final device = matrixDevice(const Size(360, 760), 2.0);
        testWidgets('${device.name} ${locale.languageCode}', (tester) async {
          await _checkCombination(tester, screen, device, locale);
        });
      }

      for (final language in const ['en', 'ar']) {
        final locale = Locale(language);
        testWidgets('accessibility ${locale.languageCode}', (tester) async {
          await screen.pump(tester, _a11yDevice, locale);
          expect(tester.takeException(), isNull);
          await _expectGuidelines(tester);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}

Future<void> _checkCombination(
  WidgetTester tester,
  UxMatrixScreen screen,
  DeviceProfile device,
  Locale locale,
) async {
  await screen.pump(tester, device, locale);
  expect(tester.takeException(), isNull);
  expect(
    Directionality.of(tester.element(find.byType(Scaffold).first)),
    locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr,
    reason: '${screen.name}: text direction in ${locale.languageCode}',
  );
  if (locale.languageCode == 'ar') {
    expect(
      find.byIcon(Icons.chevron_left_rounded),
      findsNothing,
      reason:
          '${screen.name}: forward chevrons use chevron_right_rounded so '
          'Flutter mirrors them under RTL',
    );
  }
  await expectPrimaryReachable(tester, screen, device, locale);
  expect(tester.takeException(), isNull);
  await _scrollThrough(tester);
  expect(tester.takeException(), isNull);
}

Future<void> _scrollThrough(WidgetTester tester) async {
  final scrollables = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );
  if (scrollables.evaluate().isEmpty) return;
  final scrollable = scrollables.last;
  final state = tester.state<ScrollableState>(scrollable);
  for (var i = 0; i < 40; i++) {
    if (state.position.pixels >= state.position.maxScrollExtent - 1) break;
    await tester.drag(scrollable, const Offset(0, -300), warnIfMissed: false);
    await tester.pumpAndSettle();
  }
}

Future<void> _expectGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}
