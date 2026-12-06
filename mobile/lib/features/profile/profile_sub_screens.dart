import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import 'profile_dashboard_controller.dart';

/// Displays the user's submitted environmental reports without exact coordinates.
class MyReportsScreen extends StatelessWidget {
  const MyReportsScreen({super.key, required this.reports});

  final List<MyReportItem> reports;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('My Reports')),
      body: reports.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'No submitted reports yet.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: reports.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                final item = reports[index];
                return Card(
                  key: Key('my_report_item_${item.id}'),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _formatLabel(item.category ?? 'uncategorized'),
                                style: textTheme.titleSmall,
                              ),
                            ),
                            _StatusPill(
                              label: _formatLabel(item.status),
                              fillColor: item.status == 'verified'
                                  ? colors.lowFill
                                  : colors.surfaceElevated,
                              textColor: item.status == 'verified'
                                  ? colors.lowText
                                  : colors.onSurfaceMuted,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Approx. area: ${item.publicLocation.latitude.toStringAsFixed(2)}, ${item.publicLocation.longitude.toStringAsFixed(2)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Observed: ${_formatDate(item.observedAt)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                        if (item.reportability != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Reportability: ${_formatLabel(item.reportability!)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Displays the user's NGO cleanup participation history with distinct attendance states.
class MyNgoActivitiesScreen extends StatelessWidget {
  const MyNgoActivitiesScreen({
    super.key,
    required this.activities,
    this.dashboardController,
  });

  final List<NgoActivityItem> activities;
  final ProfileDashboardController? dashboardController;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('My NGO Activities')),
      body: activities.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'No NGO cleanup activities yet.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: activities.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                final item = activities[index];
                final badgeColors = _applicationStateColors(
                  item.applicationStatus,
                  colors,
                );
                final canCancel =
                    dashboardController != null &&
                    (item.applicationStatus == 'applied' ||
                        item.applicationStatus == 'accepted');

                return Card(
                  key: Key('ngo_activity_${item.projectId}'),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.projectTitle,
                                    style: textTheme.titleSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.ngoName,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colors.primaryAccent,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            _StatusPill(
                              key: Key(
                                'ngo_activity_status_${item.projectId}',
                              ),
                              label: _formatApplicationStatus(
                                item.applicationStatus,
                              ),
                              fillColor: badgeColors.$1,
                              textColor: badgeColors.$2,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Role: ${item.roleName} (${_formatLabel(item.participationType)})',
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Schedule: ${_formatDate(item.scheduledStart)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                        if (item.verifiedHours > 0 ||
                            item.payoutAmountInr > 0 ||
                            item.compensationStatus != null) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Wrap(
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xs,
                            children: [
                              if (item.verifiedHours > 0)
                                Text(
                                  'Verified: ${item.verifiedHours.toStringAsFixed(1)}h',
                                  style: textTheme.labelMedium?.copyWith(
                                    color: colors.lowText,
                                  ),
                                ),
                              if (item.payoutAmountInr > 0)
                                Text(
                                  'Payout: INR ${item.payoutAmountInr.toStringAsFixed(0)} (${_formatLabel(item.compensationStatus ?? 'pending')})',
                                  style: textTheme.labelMedium?.copyWith(
                                    color: colors.onSurfaceMuted,
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (canCancel) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton(
                              key: Key('cancel_cleanup_${item.projectId}'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 36),
                              ),
                              onPressed: () async {
                                final ok = await dashboardController!
                                    .cancelCleanupApplication(item.projectId);
                                if (ok && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Application cancelled.'),
                                    ),
                                  );
                                }
                              },
                              child: const Text('Cancel Application'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Displays earned training completions and verified cleanup certificates.
class CertificatesScreen extends StatelessWidget {
  const CertificatesScreen({super.key, required this.certificates});

  final List<CertificateItem> certificates;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Certificates & Training')),
      body: certificates.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'Complete an NGO cleanup or safety training to earn certificates.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: certificates.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                final cert = certificates[index];
                return Card(
                  key: Key('certificate_item_${cert.projectId}'),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.workspace_premium_outlined,
                              color: colors.primaryAccent,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                cert.projectTitle,
                                style: textTheme.titleSmall,
                              ),
                            ),
                            _StatusPill(
                              label: cert.certificateIssued
                                  ? 'Certificate Issued'
                                  : 'Training Verified',
                              fillColor: colors.lowFill,
                              textColor: colors.lowText,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          '${cert.ngoName} · ${cert.roleName}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Hours: ${cert.verifiedHours.toStringAsFixed(1)}h${cert.trainingCode != null ? ' · Training: ${cert.trainingCode}' : ''}',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Displays all contribution badges with progress and earned status.
class BadgeCatalogueScreen extends StatelessWidget {
  const BadgeCatalogueScreen({super.key, required this.badges});

  final List<BadgeItem> badges;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Badge Catalogue')),
      body: badges.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(
                  'No badges available yet.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(AppSpacing.md),
              itemCount: badges.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, index) {
                final badge = badges[index];
                final ratio = badge.milestoneCount > 0
                    ? (badge.progress / badge.milestoneCount).clamp(0.0, 1.0)
                    : 0.0;
                return Card(
                  key: Key('badge_catalogue_item_${badge.code}'),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: badge.earned
                                    ? colors.secondaryFill
                                    : colors.surfaceElevated,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.badge,
                                ),
                              ),
                              child: Icon(
                                badge.earned
                                    ? Icons.verified_outlined
                                    : Icons.military_tech_outlined,
                                size: 20,
                                color: badge.earned
                                    ? colors.onSecondary
                                    : colors.onSurfaceMuted,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    badge.title,
                                    style: textTheme.titleSmall,
                                  ),
                                  Text(
                                    _formatLabel(badge.category),
                                    style: textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            _StatusPill(
                              label: badge.earned ? 'Earned' : 'In Progress',
                              fillColor: badge.earned
                                  ? colors.secondaryFill
                                  : colors.surfaceElevated,
                              textColor: badge.earned
                                  ? colors.onSecondary
                                  : colors.onSurfaceMuted,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(badge.description, style: textTheme.bodySmall),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: ratio,
                                  minHeight: 8,
                                  backgroundColor: colors.surfaceElevated,
                                  color: colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              '${badge.progress}/${badge.milestoneCount}',
                              style: textTheme.labelMedium?.copyWith(
                                color: colors.onSurfaceMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Opens the account deletion confirmation dialog requiring password + typing "DELETE".
Future<void> showDeleteAccountDialog({
  required BuildContext context,
  required ProfileDashboardController dashboardController,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) =>
        _DeleteAccountDialog(dashboardController: dashboardController),
  );
}

class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.dashboardController});

  final ProfileDashboardController dashboardController;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete() async {
    widget.dashboardController.clearActionError();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final ok = await widget.dashboardController.deleteAccount(
      password: _passwordController.text,
      confirmation: _confirmController.text.trim(),
    );
    if (ok && mounted) {
      Navigator.of(context).pop();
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
          title: Text(
            'Delete Account',
            style: textTheme.titleLarge?.copyWith(color: colors.errorText),
          ),
          content: SingleChildScrollView(
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Your login credentials, email, and profile avatar will be permanently removed, and upcoming cleanup applications will be cancelled. Historical public reports and verified cleanup attendance are retained in anonymized form (deleted_user_*) for audit integrity.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextFormField(
                    key: const Key('delete_account_password_field'),
                    controller: _passwordController,
                    enabled: !isBusy,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Current Password',
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return 'Enter your current password.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextFormField(
                    key: const Key('delete_account_confirm_field'),
                    controller: _confirmController,
                    enabled: !isBusy,
                    decoration: const InputDecoration(
                      labelText: 'Type DELETE to confirm',
                      hintText: 'DELETE',
                    ),
                    validator: (value) {
                      if (value?.trim() != 'DELETE') {
                        return 'Type DELETE exactly to confirm.';
                      }
                      return null;
                    },
                  ),
                  if (error != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      error,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.errorText,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isBusy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('confirm_delete_account_button'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.errorText,
                foregroundColor: colors.onPrimary,
              ),
              onPressed: isBusy ? null : _confirmDelete,
              child: isBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Delete Account'),
            ),
          ],
        );
      },
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    super.key,
    required this.label,
    required this.fillColor,
    required this.textColor,
  });

  final String label;
  final Color fillColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(AppRadii.badge),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: textColor,
        ),
      ),
    );
  }
}

(Color, Color) _applicationStateColors(String status, AppColors colors) {
  switch (status) {
    case 'completed':
    case 'attended':
    case 'confirmed':
      return (colors.lowFill, colors.lowText);
    case 'accepted':
      return (colors.secondaryFill, colors.onSecondary);
    case 'applied':
      return (colors.infoFill, colors.infoText);
    case 'no_show':
      return (colors.highFill, colors.highText);
    case 'cancelled':
      return (colors.surfaceElevated, colors.onSurfaceMuted);
    default:
      return (colors.surfaceElevated, colors.onSurfaceMuted);
  }
}

String _formatApplicationStatus(String status) {
  switch (status) {
    case 'no_show':
      return 'No-Show';
    default:
      return _formatLabel(status);
  }
}

String _formatLabel(String raw) {
  return raw
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}

String _formatDate(DateTime dt) {
  final utc = dt.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}
