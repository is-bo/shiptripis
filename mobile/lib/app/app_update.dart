/// New versions of the app (Android).
///
/// Two questions, two sources. **May this build still be used?** is the
/// server's: staff set the oldest build that works. **Is there a newer one?** is
/// Google Play's, which alone knows what this phone can install now.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/session/session.dart';

final _storePage = Uri.parse(
  'https://play.google.com/store/apps/details?id=eu.wassla.app',
);

bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

/// Whether the server no longer accepts this build.
///
/// Only a clear answer stops the app: with no network, a server error or a
/// build that cannot be read, it stays open. A later failed read keeps the
/// answer already known.
final updateRequiredProvider = FutureProvider<bool>((ref) async {
  // The answer is the same for everyone: asked once the phone knows who is
  // signed in, not again when that changes.
  final restoring = ref.watch(
    sessionProvider.select((session) => session is SessionRestoring),
  );
  if (!_isAndroid || restoring) return false;
  final int? build;
  try {
    build = int.tryParse((await PackageInfo.fromPlatform()).buildNumber);
  } on Object {
    return false;
  }
  if (build == null) return false;
  final answer = await ref
      .read(apiClientProvider)
      .getObject('/api/app/version');
  final minimum = answer['minimum_android_build'];
  return minimum is int && build < minimum;
});

/// The build Google Play can install now, or null when there is none or the
/// app did not come from Google Play.
final availableUpdateProvider = FutureProvider<int?>((ref) async {
  if (!_isAndroid) return null;
  try {
    final info = await InAppUpdate.checkForUpdate();
    return info.updateAvailability == UpdateAvailability.updateAvailable
        ? info.availableVersionCode
        : null;
  } on Object {
    return null;
  }
});

/// Opens Google Play's own update screen, which restarts the app when it is
/// done, or the app's store page when that screen cannot be shown. False when
/// neither opened.
Future<bool> startAppUpdate() async {
  try {
    final info = await InAppUpdate.checkForUpdate();
    if (info.immediateUpdateAllowed) {
      final result = await InAppUpdate.performImmediateUpdate();
      // Closing Google Play's screen is the person's choice, not a failure.
      if (result != AppUpdateResult.inAppUpdateFailed) return true;
    }
  } on Object {
    // Not installed from Google Play, or Play is unreachable: its page is next.
  }
  try {
    return await launchUrl(_storePage, mode: LaunchMode.externalApplication);
  } on Object {
    return false;
  }
}
