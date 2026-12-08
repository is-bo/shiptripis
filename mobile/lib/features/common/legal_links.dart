/// The public legal pages: the Terms at `/terms`, the Privacy Policy at
/// `/privacy`, both on the marketing site named by
/// [AppConfig.webBaseUrl].
///
/// One helper for every screen that offers them — Profile's rows and the
/// Terms boxes — so the origin, the failure copy and the "external browser
/// only" rule stay in one place.
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/env/app_config.dart';
import '../../design/components/feedback.dart';
import '../../l10n/app_localizations.dart';

Future<void> openLegalUrl(BuildContext context, String path) async {
  final l = L.of(context);
  try {
    final base = AppConfig.webBaseUrl.trim();
    if (base.isEmpty) {
      AppSnack.info(context, l.profileLinkOpenFailed);
      return;
    }
    final baseUri = Uri.tryParse(base);
    if (baseUri == null || !baseUri.hasScheme) {
      AppSnack.info(context, l.profileLinkOpenFailed);
      return;
    }
    final uri = baseUri.resolve(path);
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      AppSnack.info(context, l.profileLinkOpenFailed);
    }
  } catch (_) {
    if (context.mounted) AppSnack.info(context, l.profileLinkOpenFailed);
  }
}
