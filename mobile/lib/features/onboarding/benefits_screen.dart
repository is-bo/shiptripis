/// "How Wassla works": three short pages opened from Home, or a guest's Profile.
/// Send, earn, protected.
///
/// It can be left from the first frame, and leaving is not a lesser path:
/// nothing downstream assumes the person read it. Its last button is a
/// guest's account moment; for a member it just closes. The examples on the
/// pages are examples: they show no real person, price or code.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/local_prices.dart';
import '../../core/money/money.dart';
import '../../core/session/session.dart';
import '../../design/components/codes.dart';
import '../../design/components/primitives.dart';
import '../../design/components/route.dart';
import '../../design/components/status.dart';
import '../../design/components/trip.dart';
import '../../design/earth.dart';
import '../../design/icons.dart';
import '../../design/identity.dart';
import '../../design/layout/app_scaffold.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../auth/account_gate.dart';

class BenefitsScreen extends ConsumerStatefulWidget {
  const BenefitsScreen({super.key});

  @override
  ConsumerState<BenefitsScreen> createState() => _BenefitsScreenState();
}

class _BenefitsScreenState extends ConsumerState<BenefitsScreen> {
  final _controller = PageController();
  int _index = 0;

  static const _count = 3;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// A guest's account moment. Once they have an account, or already had one,
  /// the story has done its job and closes; closing the account screen leaves
  /// them on this page.
  Future<void> _finish() async {
    final navigator = Navigator.of(context);
    if (await ensureAccount(context, AccountReason.generic)) navigator.pop();
  }

  void _advance() {
    if (_index >= _count - 1) {
      unawaited(_finish());
      return;
    }
    _controller.nextPage(
      duration: AppMotion.respecting(context, AppMotion.normal),
      curve: AppMotion.enter,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final signedIn = !ref.watch(isGuestProvider);

    return AppScaffold(
      fullBleed: true,
      body: Semantics(
        label: l.onboardingPageOf(_index + 1, _count),
        child: PageView(
          controller: _controller,
          onPageChanged: (i) => setState(() => _index = i),
          children: [
            for (final (i, (title, body, example)) in [
              (
                l.benefitsChapterOneTitle,
                l.benefitsChapterOneBody,
                const _ParcelExample(),
              ),
              (
                l.benefitsChapterTwoTitle,
                l.benefitsChapterTwoBody,
                const _TripExample(),
              ),
              (
                l.benefitsChapterThreeTitle,
                l.benefitsChapterThreeBody,
                const _CodeExample(),
              ),
            ].indexed)
              _StoryPage(
                key: ValueKey('chapter-$i'),
                title: title,
                body: body,
                example: example,
                index: i,
                count: _count,
                signedIn: signedIn,
                onAdvance: _advance,
              ),
          ],
        ),
      ),
    );
  }
}

class _StoryPage extends StatelessWidget {
  const _StoryPage({
    required this.title,
    required this.body,
    required this.example,
    required this.index,
    required this.count,
    required this.signedIn,
    required this.onAdvance,
    super.key,
  });

  final String title;
  final String body;
  final Widget example;
  final int index;
  final int count;
  final bool signedIn;
  final VoidCallback onAdvance;

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return EarthPage(
      action: Row(
        children: [
          ExcludeSemantics(
            child: Row(
              spacing: AppSpace.sm - 2,
              children: [
                for (var i = 0; i < count; i++)
                  Container(
                    width: i == index ? 24 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == index
                          ? c.accent
                          : c.onBrand.withValues(alpha: 0.4),
                      borderRadius: AppRadius.rPill,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.lg),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              heightFactor: 1,
              child: AppButton(
                key: const ValueKey('story-next'),
                label: index < count - 1
                    ? l.actionNext
                    : signedIn
                    ? l.actionDone
                    : l.onboardingGetStarted,
                variant: AppButtonVariant.hero,
                expand: false,
                onPressed: onAdvance,
              ),
            ),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.gutter,
          MediaQuery.paddingOf(context).top + AppSpace.sm,
          AppSpace.gutter,
          AppSpace.xxl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const ShipTripMark(size: 26),
                const Spacer(),
                if (signedIn)
                  PageCloseButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                  )
                else
                  AppButton(
                    label: l.actionSkip,
                    variant: AppButtonVariant.tertiary,
                    expand: false,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            Semantics(
              header: true,
              child: Text(title, style: text.headlineLarge),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(body, style: text.bodyLarge?.copyWith(color: c.textSecondary)),
            const SizedBox(height: AppSpace.xxl),
            // Pictures of the app, not content: the words above say it all.
            ExcludeSemantics(child: Center(child: example)),
          ],
        ),
      ),
    );
  }
}

class _ParcelExample extends StatelessWidget {
  const _ParcelExample();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    return AppCard(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.surfaceSunken,
              borderRadius: AppRadius.rMd,
            ),
            child: const WasslaIcon(WasslaGlyph.clothes, size: 28),
          ),
          const SizedBox(width: AppSpace.md),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.benefitsExampleParcel,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpace.xs),
                InlineRoute(
                  stops: [
                    InlineRouteStop(
                      label: l.benefitsExampleFrom,
                      countryCode: 'DZ',
                    ),
                    InlineRouteStop(
                      label: l.benefitsExampleTo,
                      countryCode: 'FR',
                    ),
                  ],
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TripExample extends StatelessWidget {
  const _TripExample();

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    return _NavyCard(
      child: TripArc(
        head: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: StatusPill(
            label: l.benefitsExampleEarn(
              Money.eurCents(2000).textFor(context, MoneySide.earns),
            ),
            tone: StatusTone.good,
            icon: Icons.savings_outlined,
            compact: true,
          ),
        ),
        from: TripEnd(
          place: l.benefitsExampleFrom,
          countryCode: 'DZ',
          time: '20:22',
        ),
        to: TripEnd(
          place: l.benefitsExampleTo,
          countryCode: 'FR',
          time: '23:22',
        ),
      ),
    );
  }
}

class _CodeExample extends StatelessWidget {
  const _CodeExample();

  @override
  Widget build(BuildContext context) => const _NavyCard(
    child: SizedBox(
      width: double.infinity,
      height: 126,
      child: CodeTiles(length: 8, text: 'K7M49XP3', onDark: true),
    ),
  );
}

class _NavyCard extends StatelessWidget {
  const _NavyCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: AppSpace.cardPadding,
    decoration: BoxDecoration(
      color: context.colors.moneyCard,
      borderRadius: AppRadius.card,
    ),
    child: child,
  );
}
