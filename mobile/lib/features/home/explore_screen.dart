/// What people posted: what fits the member's own parcels and trips first,
/// then the newest trips and parcels. Home opens it with one quiet row, for a
/// guest too.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/discovery_state.dart';
import '../../core/session/session.dart';
import '../../design/components/navigation.dart';
import '../../design/layout/app_scaffold.dart';
import '../../l10n/app_localizations.dart';
import '../discovery/discovery_widgets.dart' show PageGutter;
import 'discovery_sections.dart';

class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppScaffold(
      topBar: AppTopBar(title: L.of(context).homeExploreTitle, showBack: true),
      body: RefreshIndicator(
        onRefresh: () async => refreshDiscovery(ref),
        // As on Home: every section stays mounted, so scrolling back to one
        // never reloads it. The carousels span the whole width.
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: AppScrollPadding.page(
            context,
            top: 0,
          ).copyWith(left: 0, right: 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!ref.watch(isGuestProvider))
                const PageGutter(child: MatchesSection()),
              const ListingsSection(isSender: true),
              const ListingsSection(isSender: false),
            ],
          ),
        ),
      ),
    );
  }
}
