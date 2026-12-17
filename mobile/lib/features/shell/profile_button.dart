/// The avatar in every tab header: opens Profile.
///
/// Minimal fallback until the Home work lands its richer version.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../design/components/primitives.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';

class ProfileAvatarButton extends ConsumerWidget {
  const ProfileAvatarButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final name = account == null
        ? ''
        : (account.fullName.trim().isEmpty ? account.email : account.fullName);

    void open() => context.pushNamed(Routes.profile);

    return Semantics(
      button: true,
      label: l.profileTitle,
      onTap: open,
      child: ExcludeSemantics(
        child: IconButton(
          tooltip: l.profileTitle,
          onPressed: open,
          icon: account == null
              ? const Icon(Icons.person_outline_rounded)
              : AppAvatar(
                  initials: initialsFor(name),
                  name: name,
                  photo: account.photo?.photo,
                  size: 28,
                ),
        ),
      ),
    );
  }
}
