import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import '../profile/profile_dashboard_controller.dart';
import '../profile/restriction_banner.dart';
import 'cleanups_controller.dart';

/// Opens the cleanup detail & application modal bottom sheet (`20dp` top radius).
Future<void> showCleanupDetailSheet({
  required BuildContext context,
  required ApiClient apiClient,
  CleanupsController? controller,
  ProfileDashboardController? dashboardController,
  CleanupProject? initialProject,
  String? projectId,
}) {
  assert(
    initialProject != null || (projectId != null && projectId.isNotEmpty),
    'Either initialProject or projectId must be provided.',
  );
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
    ),
    builder: (context) => CleanupDetailSheet(
      apiClient: apiClient,
      controller: controller,
      dashboardController: dashboardController,
      initialProject: initialProject,
      projectId: projectId ?? initialProject!.id,
    ),
  );
}

class CleanupDetailSheet extends StatefulWidget {
  const CleanupDetailSheet({
    super.key,
    required this.apiClient,
    required this.projectId,
    this.controller,
    this.dashboardController,
    this.initialProject,
  });

  final ApiClient apiClient;
  final CleanupsController? controller;
  final ProfileDashboardController? dashboardController;
  final CleanupProject? initialProject;
  final String projectId;

  @override
  State<CleanupDetailSheet> createState() => _CleanupDetailSheetState();
}

class _CleanupDetailSheetState extends State<CleanupDetailSheet> {
  CleanupProject? _project;
  String? _loadError;
  bool _isLoading = false;
  bool _isSubmitting = false;
  String? _submitError;
  CleanupApplication? _application;
  late String _selectedRoleName;

  @override
  void initState() {
    super.initState();
    _project = widget.initialProject;
    _application = widget.controller?.applicationFor(widget.projectId);
    _selectedRoleName = _resolveDefaultRole(_project);
    if (_project == null) {
      _loadDetail();
    }
  }

  String _resolveDefaultRole(CleanupProject? project) {
    if (project == null || project.participantRoles.isEmpty) {
      return 'Cleanup Volunteer';
    }
    final first = project.participantRoles.first;
    final name = (first['role_name'] ?? first['name'] ?? '').toString().trim();
    return name.isNotEmpty ? name : 'Cleanup Volunteer';
  }

  Future<void> _loadDetail() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final ctrl = widget.controller;
      final detail = ctrl != null
          ? await ctrl.fetchDetail(widget.projectId)
          : await widget.apiClient.getCleanupDetail(widget.projectId);
      if (!mounted) return;
      setState(() {
        _project = detail;
        _selectedRoleName = _resolveDefaultRole(detail);
        _isLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Unable to load cleanup project details.';
        _isLoading = false;
      });
    }
  }

  Future<void> _apply(String participationType) async {
    final project = _project;
    if (project == null || _isSubmitting) return;
    if (project.userIsOriginalReporter && participationType == 'paid') {
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    try {
      final ctrl = widget.controller;
      final app = ctrl != null
          ? await ctrl.applyForCleanup(
              projectId: project.id,
              roleName: _selectedRoleName,
              participationType: participationType,
            )
          : await widget.apiClient.applyForCleanup(
              projectId: project.id,
              roleName: _selectedRoleName,
              participationType: participationType,
            );
      if (!mounted) return;
      setState(() {
        _application = app;
        _isSubmitting = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = e.message;
        _isSubmitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitError = 'Unable to submit application. Please try again.';
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderSubtle,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_loadError != null)
                  _ErrorNotice(message: _loadError!, onRetry: _loadDetail)
                else if (_project != null)
                  _buildContent(context, _project!, colors, textTheme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    CleanupProject project,
    AppColors colors,
    TextTheme textTheme,
  ) {
    final roleNames = project.participantRoles
        .map((r) => (r['role_name'] ?? r['name'] ?? '').toString().trim())
        .where((name) => name.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(project.ngoName, style: textTheme.labelLarge?.copyWith(color: colors.primaryAccent)),
                  const SizedBox(height: AppSpacing.xs),
                  Text(project.title, style: textTheme.titleLarge),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            _StatusChip(
              icon: Icons.verified_outlined,
              label: 'Approved',
              fillColor: colors.secondaryFill,
              textColor: colors.onSecondary,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            _StatusChip(
              icon: Icons.account_balance_wallet_outlined,
              label: 'Funding: ${_formatLabel(project.fundingStatus)}',
              fillColor: project.fundingStatus == 'approved'
                  ? colors.lowFill
                  : colors.moderateFill,
              textColor: project.fundingStatus == 'approved'
                  ? colors.lowText
                  : colors.moderateText,
            ),
            _StatusChip(
              icon: Icons.flag_outlined,
              label: 'Project: ${_formatLabel(project.projectStatus)}',
              fillColor: colors.surfaceElevated,
              textColor: colors.onSurfaceMuted,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(AppRadii.input),
            border: Border.all(color: colors.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoRow(
                label: 'Approx. Area',
                value:
                    '${project.publicLocation.latitude.toStringAsFixed(2)}, ${project.publicLocation.longitude.toStringAsFixed(2)}',
              ),
              const SizedBox(height: AppSpacing.xs),
              _InfoRow(
                label: 'Schedule',
                value:
                    '${_formatDateTime(project.scheduledStart)} – ${_formatDateTime(project.scheduledEnd)}',
              ),
              const SizedBox(height: AppSpacing.xs),
              _InfoRow(
                label: 'Project Budget',
                value: 'INR ${project.budgetInr.toStringAsFixed(0)}',
              ),
              const SizedBox(height: AppSpacing.xs),
              _InfoRow(
                label: 'Remediation',
                value: _formatLabel(project.remediationStatus),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Safety Requirements', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          project.safetyRequirements,
          style: textTheme.bodyMedium?.copyWith(color: colors.onSurface),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Participant Roles & Terms', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        if (project.participantRoles.isEmpty)
          Text(
            'General cleanup volunteer shift. Training, protective gear, and verified hours provided.',
            style: textTheme.bodyMedium?.copyWith(color: colors.onSurfaceMuted),
          )
        else ...[
          for (final role in project.participantRoles)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadii.badge),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (role['role_name'] ?? role['name'] ?? 'Cleanup Role')
                          .toString(),
                      style: textTheme.labelLarge,
                    ),
                    if (_roleTermsSummary(role).isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        _roleTermsSummary(role),
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          if (roleNames.length > 1) ...[
            const SizedBox(height: AppSpacing.xs),
            DropdownButtonFormField<String>(
              initialValue: roleNames.contains(_selectedRoleName)
                  ? _selectedRoleName
                  : roleNames.first,
              decoration: const InputDecoration(labelText: 'Select Role'),
              items: roleNames
                  .map(
                    (name) => DropdownMenuItem<String>(
                      value: name,
                      child: Text(name),
                    ),
                  )
                  .toList(),
              onChanged: _isSubmitting
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _selectedRoleName = value);
                      }
                    },
            ),
          ],
        ],
        if (project.userIsOriginalReporter) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            key: const Key('original_reporter_paid_blocked_notice'),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: colors.moderateFill,
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: colors.moderateText,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'You reported this incident: paid cleanup is unavailable for this incident, but you can join as an unpaid volunteer for training, verified hours, and certificates.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.moderateText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_submitError != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            _submitError!,
            style: textTheme.bodySmall?.copyWith(color: colors.errorText),
          ),
        ],
        if (_application != null) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            key: const Key('cleanup_application_confirmation'),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: colors.lowFill,
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline, size: 18, color: colors.lowText),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Application recorded (${_formatLabel(_application!.participationType)}) — status: ${_formatLabel(_application!.status)}',
                    style: textTheme.bodySmall?.copyWith(color: colors.lowText),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (widget.dashboardController != null)
          ListenableBuilder(
            listenable: widget.dashboardController!,
            builder: (context, _) {
              final restriction = widget.dashboardController!.activeRestriction;
              final isRestricted = restriction != null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (restriction != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    ActiveRestrictionBanner(
                      restriction: restriction,
                      blockedActionLabel: 'Cleanup Applications Restricted',
                      onAppealPressed: () => showRestrictionAppealDialog(
                        context: context,
                        dashboardController: widget.dashboardController!,
                        restriction: restriction,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  _buildActionButtons(project, isRestricted),
                ],
              );
            },
          )
        else ...[
          const SizedBox(height: AppSpacing.md),
          _buildActionButtons(project, false),
        ],
      ],
    );
  }

  Widget _buildActionButtons(CleanupProject project, bool isRestricted) {
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            key: const Key('apply_paid_button'),
            onPressed:
                (_isSubmitting ||
                    project.userIsOriginalReporter ||
                    isRestricted)
                ? null
                : () => _apply('paid'),
            child: const Text('Apply (Paid)'),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: OutlinedButton(
            key: const Key('volunteer_unpaid_button'),
            onPressed: (_isSubmitting || isRestricted)
                ? null
                : () => _apply('volunteer_unpaid'),
            child: const Text('Volunteer (Unpaid)'),
          ),
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.icon,
    required this.label,
    required this.fillColor,
    required this.textColor,
  });

  final IconData icon;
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
          Icon(icon, size: 16, color: textColor),
          const SizedBox(width: AppSpacing.xs),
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.cloud_off_outlined, size: 32, color: colors.errorText),
        const SizedBox(height: AppSpacing.sm),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: AppSpacing.md),
        FilledButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    );
  }
}

String _roleTermsSummary(Map<String, dynamic> role) {
  final parts = <String>[];
  final terms = (role['compensation_terms'] ?? role['terms'] ?? '')
      .toString()
      .trim();
  if (terms.isNotEmpty) parts.add(terms);
  final stipend = role['shift_stipend_inr'];
  if (stipend is num && stipend > 0) {
    parts.add('Fixed shift stipend: INR ${stipend.toStringAsFixed(0)}');
  }
  final hours = role['shift_hours'];
  if (hours is num && hours > 0) {
    parts.add('${hours.toStringAsFixed(0)}-hr shift');
  }
  return parts.join(' • ');
}

String _formatLabel(String raw) {
  if (raw.isEmpty) return 'Unknown';
  return raw
      .split('_')
      .map(
        (p) => p.isEmpty ? '' : '${p[0].toUpperCase()}${p.substring(1)}',
      )
      .join(' ');
}

String _formatDateTime(DateTime dt) {
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}
