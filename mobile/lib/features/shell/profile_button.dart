/// The profile button that sits beside the bell in every tab header.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/profile_photo_state.dart';
import '../../app/router.dart';
import '../../core/session/session.dart';
import '../../design/components/images.dart';
import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../common/formatters.dart';

class ProfileAvatarButton extends ConsumerWidget {
  const ProfileAvatarButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = L.of(context);
    final account = ref.watch(accountProvider);
    final photo = ref.watch(profilePhotoProvider);
    void open() => context.pushNamed(Routes.profile);

    if (account == null) {
      return AppIconButton(
        icon: Icons.person_outline_rounded,
        label: l.profileButtonLabel,
        onPressed: open,
      );
    }

    final name = account.fullName.trim().isEmpty
        ? account.email
        : account.fullName;
    final picked = photo.picked;
    final uploading = photo.uploading && picked != null;

    return Semantics(
      button: true,
      label: l.profileButtonLabel,
      onTap: open,
      excludeSemantics: true,
      child: SizedBox(
        width: AppSpace.minTapTarget,
        height: AppSpace.minTapTarget,
        child: Center(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: open,
              child: uploading
                  ? ClipOval(
                      child: Image.file(
                        File(picked.path),
                        key: ValueKey(picked.path),
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                        cacheWidth: decodeWidthFor(context, 40),
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: context.colors.surfaceSunken,
                          child: Icon(
                            Icons.image_not_supported_outlined,
                            color: context.colors.textTertiary,
                          ),
                        ),
                      ),
                    )
                  : AppAvatar(
                      initials: initialsFor(name),
                      name: name,
                      photo: account.photo?.photo,
                      size: 40,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
