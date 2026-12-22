/// The launch screen.
///
/// Held only while the session is being restored, which normally takes a few
/// hundred milliseconds. Two decisions worth stating:
///
/// * **No spinner for the first moment.** On a warm start the restore finishes
///   before a progress indicator would have finished fading in, and a flash of
///   loading reads as a stutter. The indicator appears only if the wait turns
///   out to be real.
///
/// * **Never long.** A stored sign-in is shown from its snapshot without
///   waiting for the network, and a store that cannot be read with the app on
///   screen signs the member out (`SessionCore.load`), so nothing holds a
///   person here.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../design/components/trip.dart';
import '../../design/earth.dart';
import '../../design/identity.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static const _showProgressAfter = Duration(milliseconds: 600);

  Timer? _progressTimer;
  bool _showProgress = false;

  @override
  void initState() {
    super.initState();
    _progressTimer = Timer(_showProgressAfter, () {
      if (mounted) setState(() => _showProgress = true);
    });
  }

  @override
  void dispose() {
    _progressTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;

    return AppScaffold(
      fullBleed: true,
      body: EarthPage(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpace.gutter,
            // The mark sits in the upper third, where the first page's title
            // will be.
            MediaQuery.sizeOf(context).height * 0.24,
            AppSpace.gutter,
            AppSpace.xxl,
          ),
          child: Column(
            children: [
              Semantics(
                header: true,
                label: l.appName,
                excludeSemantics: true,
                child: const ShipTripMark(size: 52),
              ),
              const SizedBox(height: AppSpace.lg),
              const SizedBox(width: 190, child: RouteArc()),
              const SizedBox(height: AppSpace.sm),
              Text(
                l.splashTagline,
                textAlign: TextAlign.center,
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: AppSpace.xxl),
              AnimatedOpacity(
                opacity: _showProgress ? 1 : 0,
                duration: AppMotion.respecting(context, AppMotion.normal),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: c.brandInk,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
