import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import '../profile/profile_dashboard_controller.dart';
import 'cleanup_detail_sheet.dart';
import 'cleanups_controller.dart';
import 'ngo_actions_sheet.dart';

/// Community Cleanups tab listing NGO-led verified remediation projects.
class CleanupsTabScreen extends StatelessWidget {
  const CleanupsTabScreen({
    super.key,
    required this.controller,
    this.dashboardController,
  });

  final CleanupsController controller;
  final ProfileDashboardController? dashboardController;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                border: Border(bottom: BorderSide(color: colors.borderSubtle)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Community Cleanups', style: textTheme.titleMedium),
                        Text(
                          'NGO-led verified environmental action',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  OutlinedButton.icon(
                    key: const Key('ngo_actions_button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 40),
                    ),
                    onPressed: () => showNgoActionsSheet(
                      context: context,
                      controller: controller,
                    ),
                    icon: const Icon(Icons.admin_panel_settings_outlined, size: 18),
                    label: const Text('NGO / Reviewer'),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildBody(context, colors, textTheme)),
          ],
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppColors colors,
    TextTheme textTheme,
  ) {
    if (controller.isLoading && controller.projects.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (controller.errorMessage != null && controller.projects.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined, size: 40, color: colors.errorText),
              const SizedBox(height: AppSpacing.sm),
              Text(
                controller.errorMessage!,
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                key: const Key('cleanups_retry_button'),
                onPressed: controller.refresh,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (controller.projects.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.volunteer_activism_outlined,
                size: 40,
                color: colors.onSurfaceMuted,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'No active cleanup projects right now.',
                style: textTheme.titleSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Approved NGOs publish verified remediation shifts here once funding is approved.',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceMuted,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              OutlinedButton(
                key: const Key('cleanups_empty_refresh_button'),
                onPressed: controller.refresh,
                child: const Text('Refresh'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: controller.projects.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.md),
        itemBuilder: (context, index) {
          final project = controller.projects[index];
          return _CleanupProjectCard(
            project: project,
            onTapApply: () => showCleanupDetailSheet(
              context: context,
              apiClient: controller.apiClient,
              controller: controller,
              dashboardController: dashboardController,
              initialProject: project,
            ),
          );
        },
      ),
    );
  }
}

class _CleanupProjectCard extends StatelessWidget {
  const _CleanupProjectCard({
    required this.project,
    required this.onTapApply,
  });

  final CleanupProject project;
  final VoidCallback onTapApply;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final fundingApproved = project.fundingStatus == 'approved';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(project.ngoName, style: textTheme.titleMedium),
                ),
                const SizedBox(width: AppSpacing.sm),
                _Badge(
                  label: _statusLabel(
                    project.fundingStatus,
                    project.projectStatus,
                  ),
                  fillColor: fundingApproved
                      ? colors.secondaryFill
                      : colors.moderateFill,
                  textColor: fundingApproved
                      ? colors.onSecondary
                      : colors.moderateText,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: _Badge(
                icon: Icons.verified_outlined,
                label: 'Approved',
                fillColor: colors.secondaryFill,
                textColor: colors.onSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Icon(
                  Icons.eco_outlined,
                  size: 18,
                  color: colors.primaryAccent,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(project.title, style: textTheme.titleSmall),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 18,
                  color: colors.onSurfaceMuted,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Approx. area ${project.publicLocation.latitude.toStringAsFixed(2)}, ${project.publicLocation.longitude.toStringAsFixed(2)}',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Icon(
                  Icons.calendar_today_outlined,
                  size: 18,
                  color: colors.onSurfaceMuted,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    _formatSchedule(
                      project.scheduledStart,
                      project.scheduledEnd,
                    ),
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadii.input),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Text(
                _compensationSummary(project),
                style: textTheme.bodySmall?.copyWith(color: colors.onSurface),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              key: Key('cleanup_apply_button_${project.id}'),
              onPressed: onTapApply,
              child: const Text('Apply / Volunteer'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    this.icon,
    required this.label,
    required this.fillColor,
    required this.textColor,
  });

  final IconData? icon;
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
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: textColor),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}

String _statusLabel(String fundingStatus, String projectStatus) {
  if (fundingStatus == 'approved' && projectStatus == 'open') {
    return 'Funded & Open';
  }
  return '${_titleCase(fundingStatus)} · ${_titleCase(projectStatus)}';
}

String _compensationSummary(CleanupProject project) {
  if (project.participantRoles.isEmpty) {
    return 'Volunteer shift • Safety gear, training & verified hours provided';
  }
  final first = project.participantRoles.first;
  final terms = (first['compensation_terms'] ?? first['terms'] ?? '')
      .toString()
      .trim();
  if (terms.isNotEmpty) return terms;
  final stipend = first['shift_stipend_inr'];
  if (stipend is num && stipend > 0) {
    return 'Fixed shift stipend: INR ${stipend.toStringAsFixed(0)} • Safety gear & tools provided';
  }
  return 'Role-based shift • Protective equipment & verified hours included';
}

String _formatSchedule(DateTime start, DateTime end) {
  final s = start.toLocal();
  final e = end.toLocal();
  final date =
      '${s.year}-${s.month.toString().padLeft(2, '0')}-${s.day.toString().padLeft(2, '0')}';
  final sTime =
      '${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')}';
  final eTime =
      '${e.hour.toString().padLeft(2, '0')}:${e.minute.toString().padLeft(2, '0')}';
  return '$date · $sTime – $eTime';
}

String _titleCase(String raw) {
  if (raw.isEmpty) return 'Unknown';
  return raw
      .split('_')
      .map(
        (p) => p.isEmpty ? '' : '${p[0].toUpperCase()}${p.substring(1)}',
      )
      .join(' ');
}
