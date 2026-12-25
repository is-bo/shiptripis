import 'package:url_launcher/url_launcher.dart';

/// Opens the page where the card is entered, over the app: a browser tab with
/// its address showing, never a web view the app could read. A phone without
/// such tabs, or whose tab fails, gets its own browser instead.
Future<bool> openPaymentPage(Uri uri) async {
  const tab = LaunchMode.inAppBrowserView;
  for (final mode in const [tab, LaunchMode.externalApplication]) {
    try {
      // Without tabs, Android would answer this mode with a web view.
      if (mode == tab && !await supportsLaunchMode(tab)) continue;
      if (await launchUrl(uri, mode: mode)) return true;
    } on Object {
      // Try the next mode; the caller reports the last one's failure.
    }
  }
  return false;
}

/// Takes the page away once the server says it is paid. Only iOS can; on
/// Android "Back to Wassla" on the page does it.
Future<void> closePaymentPage() async {
  if (await supportsCloseForLaunchMode(LaunchMode.inAppBrowserView)) {
    await closeInAppWebView();
  }
}
