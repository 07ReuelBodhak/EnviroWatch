import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import '../cleanups/cleanup_detail_sheet.dart';
import '../report/hazard_category.dart';
import 'map_controller.dart';
import 'risk_priority.dart';

/// Opens the public-safe hotspot detail modal bottom sheet (`20dp` top radius).
Future<void> showHotspotDetailSheet({
  required BuildContext context,
  required MapController controller,
  required String hotspotId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
    ),
    builder: (context) => HotspotDetailSheet(
      controller: controller,
      hotspotId: hotspotId,
    ),
  );
}

/// Opens a public-safe detail sheet for an individual report marker or cluster report.
Future<void> showReportSummarySheet({
  required BuildContext context,
  required MapController controller,
  MapReportFeature? report,
  String? reportId,
}) {
  final targetId = report?.id ?? reportId ?? '';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
    ),
    builder: (context) => _ReportSummarySheet(
      controller: controller,
      reportId: targetId,
      fallbackReport: report,
    ),
  );
}

class HotspotDetailSheet extends StatefulWidget {
  const HotspotDetailSheet({
    super.key,
    required this.controller,
    required this.hotspotId,
  });

  final MapController controller;
  final String hotspotId;

  @override
  State<HotspotDetailSheet> createState() => _HotspotDetailSheetState();
}

class _HotspotDetailSheetState extends State<HotspotDetailSheet> {
  HotspotDetail? _detail;
  String? _error;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final detail = await widget.controller.fetchHotspotDetail(
        widget.hotspotId,
      );
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _isLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load risk zone details.';
        _isLoading = false;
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
            maxHeight: MediaQuery.of(context).size.height * 0.78,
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
                else if (_error != null)
                  _ErrorState(message: _error!, onRetry: _load)
                else if (_detail != null)
                  _HotspotContent(
                    detail: _detail!,
                    controller: widget.controller,
                    apiClient: widget.controller.apiClient,
                    colors: colors,
                    textTheme: textTheme,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HotspotContent extends StatelessWidget {
  const _HotspotContent({
    required this.detail,
    required this.controller,
    required this.apiClient,
    required this.colors,
    required this.textTheme,
  });

  final HotspotDetail detail;
  final MapController controller;
  final ApiClient apiClient;
  final AppColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    final category = HazardCategory.fromValue(detail.primaryCategory);
    final priority = RiskPriority.fromValue(detail.priority);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.surfaceElevated,
                borderRadius: BorderRadius.circular(AppRadii.badge),
              ),
              child: Icon(category.icon, color: colors.primaryAccent, size: 22),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(category.label, style: textTheme.titleMedium),
                  Text(
                    'Potential Risk Zone · ${detail.extentRadiusM}m radius',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            _SemanticBadge(
              icon: priority.icon,
              label: priority.label,
              fillColor: priority.fillColor(colors),
              textColor: priority.textColor(colors),
            ),
            _SemanticBadge(
              icon: Icons.verified_outlined,
              label: 'Status: ${_formatStatus(detail.status)}',
              fillColor: colors.surfaceElevated,
              textColor: colors.onSurfaceMuted,
            ),
            _RemediationStatusBadge(
              remediationStatus: detail.remediationStatus,
              colors: colors,
            ),
          ],
        ),
        if (detail.requiresReassessment) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            key: const Key('reassessment_required_notice'),
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: colors.moderateFill,
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.fact_check_outlined,
                  size: 18,
                  color: colors.moderateText,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Assessment Requires Reassessment',
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.moderateText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Post-cleanup conditions have not been re-verified yet. Previous risk levels remain subject to field reassessment.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.moderateText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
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
              _DetailRow(
                label: 'Evidence',
                value:
                    '${detail.reportCount} reports from ${detail.distinctUserCount} distinct contributors',
              ),
              const SizedBox(height: AppSpacing.xs),
              _DetailRow(
                label: 'Observation Window',
                value:
                    '${_formatTimestamp(detail.startedAt)} – ${_formatTimestamp(detail.lastObservedAt)}',
              ),
              const SizedBox(height: AppSpacing.xs),
              _DetailRow(
                label: 'Approx. Public Area',
                value:
                    '${detail.publicLocation.latitude.toStringAsFixed(2)}, ${detail.publicLocation.longitude.toStringAsFixed(2)}',
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('Assessment Rationale', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          detail.rationale,
          style: textTheme.bodyMedium?.copyWith(color: colors.onSurface),
        ),
        if (detail.limitations.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Limitations', style: textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          for (final item in detail.limitations)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 16,
                    color: colors.onSurfaceMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      item,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (detail.reportIds.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Contributing Reports', style: textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (var i = 0; i < detail.reportIds.length; i++)
                ActionChip(
                  key: Key('hotspot_report_chip_${detail.reportIds[i]}'),
                  avatar: const Icon(Icons.article_outlined, size: 16),
                  label: Text('Report #${i + 1}'),
                  onPressed: () => showReportSummarySheet(
                    context: context,
                    controller: controller,
                    reportId: detail.reportIds[i],
                  ),
                ),
            ],
          ),
        ],
        if (detail.activeCleanupProjectId != null &&
            detail.activeCleanupProjectId!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            key: const Key('view_cleanup_opportunity_button'),
            onPressed: () => showCleanupDetailSheet(
              context: context,
              apiClient: apiClient,
              projectId: detail.activeCleanupProjectId,
            ),
            icon: const Icon(Icons.volunteer_activism_outlined, size: 18),
            label: const Text('View Cleanup Opportunity'),
          ),
        ],
      ],
    );
  }
}

class _ReportSummarySheet extends StatefulWidget {
  const _ReportSummarySheet({
    required this.controller,
    required this.reportId,
    this.fallbackReport,
  });

  final MapController controller;
  final String reportId;
  final MapReportFeature? fallbackReport;

  @override
  State<_ReportSummarySheet> createState() => _ReportSummarySheetState();
}

class _ReportSummarySheetState extends State<_ReportSummarySheet> {
  PublicReportDetail? _detail;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.reportId.isEmpty) {
      setState(() {
        _isLoading = false;
        _error = 'Report unavailable.';
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final detail = await widget.controller.fetchReportDetail(widget.reportId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _isLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load full report details.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final detail = _detail;
    final fallback = widget.fallbackReport;
    final categoryCode =
        detail?.category ?? fallback?.category ?? 'other_uncertain';
    final statusCode = detail?.status ?? fallback?.status ?? '';
    final observedAt = detail?.observedAt ?? fallback?.observedAt;
    final publicLoc = detail?.publicLocation ?? fallback?.publicLocation;
    final category = HazardCategory.fromValue(categoryCode);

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
            maxHeight: MediaQuery.of(context).size.height * 0.78,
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
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(AppRadii.badge),
                      ),
                      child: Icon(
                        category.icon,
                        color: colors.primaryAccent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(category.label, style: textTheme.titleMedium),
                          Text(
                            'Reported by ${detail?.authorDisplayLabel ?? 'Community member'} · ${_formatStatus(statusCode)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (detail != null) ...[
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      _SemanticBadge(
                        icon: Icons.verified_outlined,
                        label: _formatStatus(detail.status),
                        fillColor: colors.surfaceElevated,
                        textColor: colors.onSurface,
                      ),
                      if (detail.environmentalSeverity != null &&
                          detail.environmentalSeverity!.isNotEmpty)
                        _SemanticBadge(
                          icon: Icons.assessment_outlined,
                          label:
                              'Severity: ${_formatStatus(detail.environmentalSeverity!)}',
                          fillColor: colors.moderateFill,
                          textColor: colors.moderateText,
                        ),
                      if (detail.reportability != null &&
                          detail.reportability!.isNotEmpty)
                        _SemanticBadge(
                          icon: Icons.fact_check_outlined,
                          label: _formatStatus(detail.reportability!),
                          fillColor: colors.infoFill,
                          textColor: colors.infoText,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (detail.signedImageUrl != null &&
                      detail.signedImageUrl!.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.input),
                      child: _ReportPhotoPreview(url: detail.signedImageUrl!),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  if (detail.analysis?.primaryDescription != null &&
                      detail.analysis!.primaryDescription!.isNotEmpty) ...[
                    Text('AI Observation', style: textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      detail.analysis!.primaryDescription!,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  if (detail.userDescription != null &&
                      detail.userDescription!.trim().isNotEmpty) ...[
                    Text('Citizen Note', style: textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      detail.userDescription!.trim(),
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ] else if (_isLoading) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ] else if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(
                      _error!,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.errorText,
                      ),
                    ),
                  ),
                ],
                if (observedAt != null) ...[
                  _DetailRow(
                    label: 'Observed',
                    value: _formatTimestamp(observedAt),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                if (publicLoc != null)
                  _DetailRow(
                    label: 'Approx. Public Area',
                    value:
                        '${publicLoc.latitude.toStringAsFixed(2)}, ${publicLoc.longitude.toStringAsFixed(2)}',
                  ),
                if (detail?.clusterId != null &&
                    detail!.clusterId!.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  OutlinedButton.icon(
                    key: const Key('view_report_cluster_button'),
                    onPressed: () {
                      Navigator.of(context).pop();
                      showHotspotDetailSheet(
                        context: context,
                        controller: widget.controller,
                        hotspotId: detail.clusterId!,
                      );
                    },
                    icon: const Icon(Icons.hub_outlined, size: 18),
                    label: const Text('View Hotspot Risk Zone'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportPhotoPreview extends StatelessWidget {
  const _ReportPhotoPreview({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (url.startsWith('asset:')) {
      final assetPath = url.substring('asset:'.length);
      return Image.asset(
        assetPath,
        height: 180,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _photoFallback(colors),
      );
    }
    return Image.network(
      url,
      height: 180,
      width: double.infinity,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _photoFallback(colors),
    );
  }

  Widget _photoFallback(AppColors colors) {
    return Container(
      height: 140,
      color: colors.surfaceSubtle,
      alignment: Alignment.center,
      child: Icon(
        Icons.broken_image_outlined,
        color: colors.onSurfaceMuted,
        size: 32,
      ),
    );
  }
}

class _RemediationStatusBadge extends StatelessWidget {
  const _RemediationStatusBadge({
    required this.remediationStatus,
    required this.colors,
  });

  final String remediationStatus;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    final (icon, label, fill, fg) = switch (remediationStatus) {
      'open' => (
        Icons.flag_outlined,
        'Open',
        colors.surfaceElevated,
        colors.onSurfaceMuted,
      ),
      'verified' => (
        Icons.verified_user_outlined,
        'Verified',
        colors.infoFill,
        colors.infoText,
      ),
      'cleanup_proposed' => (
        Icons.assignment_outlined,
        'Cleanup Proposed',
        colors.infoFill,
        colors.infoText,
      ),
      'funded' => (
        Icons.payments_outlined,
        'Funded',
        colors.secondaryFill,
        colors.onSecondary,
      ),
      'cleanup_in_progress' => (
        Icons.cleaning_services_outlined,
        'Cleanup In Progress',
        colors.moderateFill,
        colors.moderateText,
      ),
      'pending_reassessment' => (
        Icons.fact_check_outlined,
        'Pending Reassessment',
        colors.moderateFill,
        colors.moderateText,
      ),
      'resolved' => (
        Icons.check_circle_outline,
        'Resolved',
        colors.lowFill,
        colors.lowText,
      ),
      _ => (
        Icons.info_outline,
        _formatStatus(remediationStatus),
        colors.surfaceElevated,
        colors.onSurfaceMuted,
      ),
    };

    return _SemanticBadge(
      icon: icon,
      label: label,
      fillColor: fill,
      textColor: fg,
    );
  }
}

class _SemanticBadge extends StatelessWidget {
  const _SemanticBadge({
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

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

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
          width: 132,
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

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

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

String _formatStatus(String raw) {
  if (raw.isEmpty) return 'Unknown';
  return raw
      .split('_')
      .map(
        (part) => part.isEmpty
            ? ''
            : '${part[0].toUpperCase()}${part.substring(1)}',
      )
      .join(' ');
}

String _formatTimestamp(DateTime dt) {
  final local = dt.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}
