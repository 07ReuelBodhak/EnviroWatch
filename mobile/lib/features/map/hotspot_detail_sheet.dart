import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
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

/// Opens a compact public-safe summary sheet for an individual report marker.
Future<void> showReportSummarySheet({
  required BuildContext context,
  required MapReportFeature report,
}) {
  return showModalBottomSheet<void>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
    ),
    builder: (context) => _ReportSummarySheet(report: report),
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
    required this.colors,
    required this.textTheme,
  });

  final HotspotDetail detail;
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
      ],
    );
  }
}

class _ReportSummarySheet extends StatelessWidget {
  const _ReportSummarySheet({required this.report});

  final MapReportFeature report;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final category = HazardCategory.fromValue(report.category);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.lg,
        ),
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
                        'Community Report · ${_formatStatus(report.status)}',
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
            _DetailRow(
              label: 'Observed',
              value: _formatTimestamp(report.observedAt),
            ),
            const SizedBox(height: AppSpacing.xs),
            _DetailRow(
              label: 'Approx. Public Area',
              value:
                  '${report.publicLocation.latitude.toStringAsFixed(2)}, ${report.publicLocation.longitude.toStringAsFixed(2)}',
            ),
          ],
        ),
      ),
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
