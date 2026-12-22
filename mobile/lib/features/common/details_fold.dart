import 'package:flutter/material.dart';

import '../../design/components/primitives.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

/// One quiet "Details" row that opens in place: everything true about the
/// thing on screen that its first look does not need.
class DetailsFold extends StatefulWidget {
  const DetailsFold({required this.children, this.title, super.key});

  final List<Widget> children;

  /// "Details" when not given.
  final String? title;

  @override
  State<DetailsFold> createState() => _DetailsFoldState();
}

class _DetailsFoldState extends State<DetailsFold> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => AppRowCard(
    children: [
      AppRow(
        title: widget.title ?? L.of(context).requestDetails,
        icon: Icons.receipt_long_outlined,
        trailing: Icon(
          _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
          color: context.colors.textTertiary,
        ),
        onTap: () => setState(() => _open = !_open),
      ),
      if (_open)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: widget.children,
          ),
        ),
    ],
  );
}
