import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import 'profile_dashboard_controller.dart';

/// Displays an active account restriction notice with expiry date and Appeal CTA.
class ActiveRestrictionBanner extends StatelessWidget {
  const ActiveRestrictionBanner({
    super.key,
    required this.restriction,
    required this.onAppealPressed,
    this.blockedActionLabel,
  });

  final ActiveRestriction restriction;
  final VoidCallback onAppealPressed;
  final String? blockedActionLabel;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final hasPendingAppeal = restriction.appealStatus == 'pending';
    final expiryText = _formatUtcDateTime(restriction.restrictedUntil);

    return Container(
      key: const Key('active_restriction_banner'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.moderateFill,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 20, color: colors.moderateText),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      blockedActionLabel ?? 'Account Action Restricted',
                      style: textTheme.titleSmall?.copyWith(
                        color: colors.moderateText,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      restriction.reason,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Restricted until: $expiryText',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (restriction.appealStatus != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Appeal status: ${_formatLabel(restriction.appealStatus!)}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.moderateText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton(
              key: const Key('restriction_appeal_button'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 40),
                foregroundColor: colors.moderateText,
                side: BorderSide(color: colors.moderateText),
              ),
              onPressed: hasPendingAppeal ? null : onAppealPressed,
              child: Text(hasPendingAppeal ? 'Appeal Pending' : 'Appeal'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens a dialog allowing the restricted user to submit an appeal reason.
Future<void> showRestrictionAppealDialog({
  required BuildContext context,
  required ProfileDashboardController dashboardController,
  required ActiveRestriction restriction,
}) async {
  final submitted = await showDialog<bool>(
    context: context,
    builder: (context) => _RestrictionAppealDialog(
      dashboardController: dashboardController,
      restriction: restriction,
    ),
  );
  if (submitted == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Appeal submitted for independent review.')),
    );
  }
}

class _RestrictionAppealDialog extends StatefulWidget {
  const _RestrictionAppealDialog({
    required this.dashboardController,
    required this.restriction,
  });

  final ProfileDashboardController dashboardController;
  final ActiveRestriction restriction;

  @override
  State<_RestrictionAppealDialog> createState() =>
      _RestrictionAppealDialogState();
}

class _RestrictionAppealDialogState extends State<_RestrictionAppealDialog> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    widget.dashboardController.clearActionError();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final ok = await widget.dashboardController.submitAppeal(
      restrictionId: widget.restriction.id,
      appealReason: _reasonController.text.trim(),
    );
    if (ok && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: widget.dashboardController,
      builder: (context, _) {
        final isBusy = widget.dashboardController.isBusy;
        final error = widget.dashboardController.actionError;

        return AlertDialog(
          title: const Text('Submit Restriction Appeal'),
          content: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Explain why this restriction should be reviewed. An independent reviewer will evaluate your appeal.',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  key: const Key('appeal_reason_field'),
                  controller: _reasonController,
                  enabled: !isBusy,
                  maxLines: 4,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Appeal Reason',
                    hintText: 'Describe the context or evidence...',
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your appeal reason.';
                    }
                    return null;
                  },
                ),
                if (error != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    error,
                    style: textTheme.bodySmall?.copyWith(color: colors.errorText),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isBusy ? null : () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('submit_appeal_confirm_button'),
              onPressed: isBusy ? null : _submit,
              child: isBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Submit Appeal'),
            ),
          ],
        );
      },
    );
  }
}

String _formatUtcDateTime(DateTime dt) {
  final utc = dt.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final hh = utc.hour.toString().padLeft(2, '0');
  final mm = utc.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm UTC';
}

String _formatLabel(String raw) {
  return raw
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}
