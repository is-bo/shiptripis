import 'package:flutter_test/flutter_test.dart';
import 'package:shiptrip/features/common/payment_page.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

const _tab = PreferredLaunchMode.inAppBrowserView;
const _browser = PreferredLaunchMode.externalApplication;

class _Phone extends UrlLauncherPlatform {
  _Phone({this.hasTabs = true, this.opens = const {}});

  final bool hasTabs;

  /// Whether each mode opens the page; a missing one throws.
  final Map<PreferredLaunchMode, bool> opens;
  final tried = <PreferredLaunchMode>[];
  var closed = 0;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async =>
      mode != _tab || hasTabs;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    tried.add(options.mode);
    return opens[options.mode] ?? (throw StateError('no activity'));
  }

  @override
  Future<void> closeWebView() async => closed++;
}

void main() {
  final page = Uri.parse('https://wassla.test/pay/card/1');
  late UrlLauncherPlatform original;

  setUp(() => original = UrlLauncherPlatform.instance);
  tearDown(() => UrlLauncherPlatform.instance = original);

  for (final (name, phone, opened, tried) in [
    ('a tab over the app', _Phone(opens: {_tab: true}), true, [_tab]),
    (
      'no tabs: the browser, never a web view',
      _Phone(hasTabs: false, opens: {_browser: true}),
      true,
      [_browser],
    ),
    (
      'the tab is refused: the browser',
      _Phone(opens: {_tab: false, _browser: true}),
      true,
      [_tab, _browser],
    ),
    (
      'the tab throws: the browser',
      _Phone(opens: {_browser: true}),
      true,
      [_tab, _browser],
    ),
    ('nothing opens', _Phone(), false, [_tab, _browser]),
  ]) {
    test('opening the payment page: $name', () async {
      UrlLauncherPlatform.instance = phone;
      expect(await openPaymentPage(page), opened);
      expect(phone.tried, tried);
    });
  }

  test('the tab is asked to close once the payment is settled', () async {
    final phone = _Phone();
    UrlLauncherPlatform.instance = phone;
    await closePaymentPage();
    expect(phone.closed, 1);
  });
}
