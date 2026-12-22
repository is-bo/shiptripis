/// Reporting something one member posted: chat messages and public listings
/// share the one sheet, so the reasons, the note and the "also block" step
/// look and behave the same wherever a report starts.
///
/// The server decides what a report comes to; the sheet only says that it was
/// filed. It pops `true` once the caller's [ReportSheet.onSubmit] completed.
library;

import 'package:flutter/material.dart';

import '../../design/components/feedback.dart';
import '../../design/components/forms.dart';
import '../../design/components/primitives.dart';
import '../../design/components/sheets.dart';
import '../../design/components/status.dart';
import '../../design/tokens.dart';
import '../../l10n/app_localizations.dart';

/// One reason the server accepts, with the words that name it.
class ReportOption<T> {
  const ReportOption({required this.value, required this.label});

  final T value;
  final String label;
}

class ReportSheet<T> extends StatefulWidget {
  const ReportSheet({
    required this.title,
    required this.subtitle,
    required this.reasons,
    required this.canBlock,
    required this.alsoBlockTitle,
    required this.alsoBlockDetail,
    required this.onSubmit,
    this.failureMessage,
    super.key,
  });

  final String title;
  final String subtitle;
  final List<ReportOption<T>> reasons;

  /// False when the viewer already blocks the person.
  final bool canBlock;
  final String alsoBlockTitle;
  final String alsoBlockDetail;
  final Future<void> Function(T reason, String note, bool alsoBlock) onSubmit;

  /// The sentence for a failed report, when the screen has designed copy for
  /// the refusal. Null falls back to the shared failure strip.
  final String Function(BuildContext context, Object error)? failureMessage;

  @override
  State<ReportSheet<T>> createState() => _ReportSheetState<T>();
}

class _ReportSheetState<T> extends State<ReportSheet<T>> {
  final _note = TextEditingController();
  T? _reason;
  bool _alsoBlock = false;
  bool _busy = false;
  bool _missingReason = false;
  Object? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason;
    if (reason == null) {
      setState(() => _missingReason = true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSubmit(reason, _note.text, widget.canBlock && _alsoBlock);
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return AppSheet(
      title: widget.title,
      subtitle: widget.subtitle,
      footer: AppButton(
        label: l.chatReportSend,
        onPressed: _busy ? null : _submit,
        isLoading: _busy,
        expand: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.chatReportReasonLabel, style: text.titleSmall),
          const SizedBox(height: AppSpace.sm),
          AppRowCard(
            children: [
              for (final option in widget.reasons)
                _ReasonRow(
                  label: option.label,
                  selected: option.value == _reason,
                  onTap: _busy
                      ? null
                      : () => setState(() {
                          _reason = option.value;
                          _missingReason = false;
                        }),
                ),
            ],
          ),
          if (_missingReason)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Text(
                l.chatReportChooseReason,
                style: text.bodySmall?.copyWith(color: c.danger),
              ),
            ),
          const SizedBox(height: AppSpace.lg),
          AppTextField(
            label: l.chatReportNoteLabel,
            controller: _note,
            maxLines: 4,
            minLines: 2,
            maxLength: 500,
            enabled: !_busy,
            textCapitalization: TextCapitalization.sentences,
          ),
          if (widget.canBlock) ...[
            const SizedBox(height: AppSpace.sm),
            AppCheckTile(
              value: _alsoBlock,
              onChanged: (value) {
                if (!_busy) setState(() => _alsoBlock = value);
              },
              title: widget.alsoBlockTitle,
              subtitle: widget.alsoBlockDetail,
            ),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: AppSpace.md),
            if (widget.failureMessage case final message?)
              InfoNotice(
                message: message(context, error),
                tone: StatusTone.bad,
                icon: Icons.error_outline_rounded,
              )
            else
              InlineFailure(error: error),
          ],
        ],
      ),
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadius.rSm,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpace.minTapTarget),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? c.brandInk : c.textTertiary,
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(child: Text(label, style: text.bodyLarge)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
