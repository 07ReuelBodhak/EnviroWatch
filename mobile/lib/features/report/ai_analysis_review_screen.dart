import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import 'hazard_category.dart';
import 'local_drafts_repository.dart';
import 'report_controller.dart';

/// Review & submit screen matching Stitch baseline `377d18a0eec640c899dd2f4ec1b2775f`.
class AiAnalysisReviewScreen extends StatefulWidget {
  const AiAnalysisReviewScreen({
    super.key,
    required this.controller,
    required this.draft,
    this.imageBuilder,
  });

  final ReportController controller;
  final LocalDraft draft;

  /// Optional override for widget tests to avoid reading real disk files.
  final Widget Function(BuildContext context, String path)? imageBuilder;

  @override
  State<AiAnalysisReviewScreen> createState() => _AiAnalysisReviewScreenState();
}

class _AiAnalysisReviewScreenState extends State<AiAnalysisReviewScreen> {
  late String _selectedCategory;
  late final TextEditingController _notesController;

  @override
  void initState() {
    super.initState();
    final analysis = widget.draft.parsedAnalysis;
    _selectedCategory =
        widget.draft.category ??
        analysis?.primaryCategory ??
        HazardCategory.otherUncertain.value;
    _notesController = TextEditingController(
      text: widget.draft.userDescription ?? '',
    );
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  LocalDraft get _currentDraft {
    for (final item in widget.controller.drafts) {
      if (item.localId == widget.draft.localId) {
        return item;
      }
    }
    return widget.draft;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Review Report')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final draft = _currentDraft;
            final analysis = draft.parsedAnalysis;
            final categoryInfo = HazardCategory.fromValue(_selectedCategory);
            final errorCode = widget.controller.errorCode ?? draft.lastErrorCode;
            final errorMessage =
                widget.controller.errorMessage ?? draft.lastErrorMessage;
            final retryAfter = widget.controller.retryAfterSeconds;

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.lg,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSizes.maxContentWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _PhotoPreview(
                        draft: draft,
                        imageBuilder: widget.imageBuilder,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _AiAnalysisCard(
                        analysis: analysis,
                        categoryInfo: categoryInfo,
                        onEditCategory: widget.controller.isBusy
                            ? null
                            : () => _showCategoryPicker(context),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _LocationCard(
                        draft: draft,
                        onRefresh: widget.controller.isBusy
                            ? null
                            : () =>
                                  widget.controller.retryLocation(draft.localId),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Additional Notes (Optional)',
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      TextField(
                        key: const Key('review_notes_field'),
                        controller: _notesController,
                        maxLines: 3,
                        maxLength: 2000,
                        enabled: !widget.controller.isBusy,
                        decoration: const InputDecoration(
                          hintText:
                              'Add any extra context, such as duration, odor, or nearby landmarks...',
                        ),
                      ),
                      if (errorMessage != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        _ReviewErrorBanner(
                          errorCode: errorCode,
                          errorMessage: errorMessage,
                          retryAfterSeconds: retryAfter,
                          isBusy: widget.controller.isBusy,
                          onDiscard: _isDuplicateError(errorCode)
                              ? () async {
                                  await widget.controller.discardDraft(
                                    draft.localId,
                                  );
                                  if (context.mounted) {
                                    Navigator.of(context).pop(false);
                                  }
                                }
                              : null,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      if (analysis?.reportability == 'not_reportable') ...[
                        _NotReportableCard(
                          explanation: analysis?.screeningExplanation ?? '',
                          isBusy: widget.controller.isBusy,
                          hasLocation: draft.hasLocation,
                          onRequestHumanReview: () =>
                              _handleSubmit(draft, requestHumanReview: true),
                          onDiscard: () async {
                            await widget.controller.discardDraft(draft.localId);
                            if (context.mounted) {
                              Navigator.of(context).pop(false);
                            }
                          },
                        ),
                      ] else ...[
                        if (analysis?.reportability == 'uncertain' ||
                            (analysis?.requiresHumanReview ?? false)) ...[
                          _HumanReviewBanner(
                            explanation: analysis?.screeningExplanation ?? '',
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        FilledButton(
                          key: const Key('submit_report_button'),
                          onPressed:
                              widget.controller.isBusy || !draft.hasLocation
                              ? null
                              : () => _handleSubmit(
                                  draft,
                                  requestHumanReview:
                                      analysis?.reportability == 'uncertain' ||
                                      (analysis?.requiresHumanReview ?? false),
                                ),
                          child: widget.controller.isBusy
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.onPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    const Text('Submitting...'),
                                  ],
                                )
                              : Text(
                                  analysis?.reportability == 'uncertain' ||
                                          (analysis?.requiresHumanReview ??
                                              false)
                                      ? 'Submit for Human Review'
                                      : 'Submit Environmental Report',
                                ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  bool _isDuplicateError(String? code) {
    return code == 'DUPLICATE_REPORT' ||
        code == 'IMAGE_REUSE_SUSPECTED' ||
        code == 'POSSIBLE_DUPLICATE';
  }

  Future<void> _handleSubmit(
    LocalDraft draft, {
    bool requestHumanReview = false,
  }) async {
    final submitted = await widget.controller.submitReviewedDraft(
      localId: draft.localId,
      category: _selectedCategory,
      userDescription: _notesController.text,
      requestHumanReview: requestHumanReview,
    );
    if (submitted != null && mounted) {
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _showCategoryPicker(BuildContext context) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: Text(
                    'Select Hazard Category',
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                ),
                for (final category in HazardCategory.values)
                  ListTile(
                    leading: Icon(category.icon),
                    title: Text(category.label),
                    subtitle: Text(category.classificationLabel),
                    trailing: category.value == _selectedCategory
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(category.value),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (selected != null && mounted) {
      setState(() {
        _selectedCategory = selected;
      });
    }
  }
}

class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.draft, this.imageBuilder});

  final LocalDraft draft;
  final Widget Function(BuildContext context, String path)? imageBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadii.input),
          border: Border.all(color: colors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (imageBuilder != null)
              imageBuilder!(context, draft.localImagePath)
            else
              Image.file(
                File(draft.localImagePath),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Center(
                  child: Icon(
                    Icons.broken_image_outlined,
                    size: 40,
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ),
            Positioned(
              right: AppSpacing.sm,
              bottom: AppSpacing.sm,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(AppRadii.badge),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.photo_camera_outlined,
                      size: 14,
                      color: colors.surfaceCard,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      _capturedLabel(draft.observedAtUtc),
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.surfaceCard,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _capturedLabel(String isoUtc) {
    final dt = DateTime.tryParse(isoUtc)?.toLocal();
    if (dt == null) return 'Captured';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 2) return 'Captured just now';
    if (diff.inMinutes < 60) return 'Captured ${diff.inMinutes}m ago';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return 'Captured $hh:$mm';
  }
}

class _AiAnalysisCard extends StatelessWidget {
  const _AiAnalysisCard({
    required this.analysis,
    required this.categoryInfo,
    required this.onEditCategory,
  });

  final ReportAnalysis? analysis;
  final HazardCategory categoryInfo;
  final VoidCallback? onEditCategory;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    final observation =
        analysis?.primaryDescription ??
        'Visual observation summary unavailable. Confirm the category below before submitting.';
    final limitations = analysis?.limitations ?? const <String>[];
    final aiConfidence = analysis?.aiConfidence ?? 'low';
    final severity = analysis?.environmentalSeverity ?? 'unknown';
    final hazardCertainty =
        analysis?.hazardCertainty ?? 'standard_observable';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: colors.secondaryFill.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(AppRadii.badge),
                  ),
                  child: Icon(
                    Icons.auto_awesome,
                    size: 18,
                    color: colors.primary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text('AI Analysis', style: textTheme.labelLarge),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                _ConfidenceBadge(confidence: aiConfidence),
                _SeverityBadge(severity: severity),
                if (hazardCertainty == 'visually_suspected_hazardous')
                  const _HazardCertaintyBadge(
                    label: 'Suspected Hazardous — Human Review Required',
                    isHighAlert: true,
                  )
                else if (hazardCertainty == 'ambiguous_requires_human_review')
                  const _HazardCertaintyBadge(
                    label: 'Ambiguous — Human Review Required',
                    isHighAlert: false,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadii.badge),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Detected Category',
                              style: textTheme.labelSmall,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Row(
                              children: [
                                Icon(
                                  categoryInfo.icon,
                                  size: 20,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    categoryInfo.label,
                                    style: textTheme.titleMedium,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const Key('edit_category_button'),
                        onPressed: onEditCategory,
                        child: const Text('Edit Category'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  const Divider(),
                  const SizedBox(height: AppSpacing.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Suggested Classification',
                          style: textTheme.bodySmall,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          categoryInfo.classificationLabel,
                          style: textTheme.labelMedium?.copyWith(
                            color: colors.onSurface,
                          ),
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('Observation', style: textTheme.labelMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(observation, style: textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: colors.infoFill,
                borderRadius: BorderRadius.circular(AppRadii.badge),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: colors.infoText),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      limitations.isNotEmpty
                          ? limitations.join(' ')
                          : 'AI observations describe visible conditions only and do not confirm disease, pathogens, or outbreaks.',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.infoText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConfidenceBadge extends StatelessWidget {
  const _ConfidenceBadge({required this.confidence});

  final String confidence;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return switch (confidence) {
      'high' => _ReviewBadge(
        key: const Key('ai_confidence_badge'),
        icon: Icons.verified_outlined,
        label: 'AI Confidence: High',
        fill: colors.secondaryFill,
        fg: colors.onSecondary,
      ),
      'medium' => _ReviewBadge(
        key: const Key('ai_confidence_badge'),
        icon: Icons.help_outline,
        label: 'AI Confidence: Medium',
        fill: colors.infoFill,
        fg: colors.infoText,
      ),
      _ => _ReviewBadge(
        key: const Key('ai_confidence_badge'),
        icon: Icons.visibility_off_outlined,
        label: 'AI Confidence: Low',
        fill: colors.moderateFill,
        fg: colors.moderateText,
      ),
    };
  }
}

class _SeverityBadge extends StatelessWidget {
  const _SeverityBadge({required this.severity});

  final String severity;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return switch (severity) {
      'high' => _ReviewBadge(
        key: const Key('environmental_severity_badge'),
        icon: Icons.priority_high_rounded,
        label: 'Severity: High',
        fill: colors.highFill,
        fg: colors.highText,
      ),
      'moderate' => _ReviewBadge(
        key: const Key('environmental_severity_badge'),
        icon: Icons.warning_amber_outlined,
        label: 'Severity: Moderate',
        fill: colors.moderateFill,
        fg: colors.moderateText,
      ),
      'low' => _ReviewBadge(
        key: const Key('environmental_severity_badge'),
        icon: Icons.check_circle_outline,
        label: 'Severity: Low',
        fill: colors.lowFill,
        fg: colors.lowText,
      ),
      'insignificant' => _ReviewBadge(
        key: const Key('environmental_severity_badge'),
        icon: Icons.minimize_rounded,
        label: 'Severity: Insignificant',
        fill: colors.infoFill,
        fg: colors.infoText,
      ),
      _ => _ReviewBadge(
        key: const Key('environmental_severity_badge'),
        icon: Icons.help_outline,
        label: 'Severity: Unknown',
        fill: colors.infoFill,
        fg: colors.infoText,
      ),
    };
  }
}

class _HazardCertaintyBadge extends StatelessWidget {
  const _HazardCertaintyBadge({
    required this.label,
    required this.isHighAlert,
  });

  final String label;
  final bool isHighAlert;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return _ReviewBadge(
      key: const Key('hazard_certainty_badge'),
      icon: Icons.warning_amber_rounded,
      label: label,
      fill: isHighAlert ? colors.highFill : colors.moderateFill,
      fg: isHighAlert ? colors.highText : colors.moderateText,
    );
  }
}

class _ReviewBadge extends StatelessWidget {
  const _ReviewBadge({
    super.key,
    required this.icon,
    required this.label,
    required this.fill,
    required this.fg,
  });

  final IconData icon;
  final String label;
  final Color fill;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(AppRadii.badge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              style: textTheme.labelMedium?.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

class _NotReportableCard extends StatelessWidget {
  const _NotReportableCard({
    required this.explanation,
    required this.isBusy,
    required this.hasLocation,
    required this.onRequestHumanReview,
    required this.onDiscard,
  });

  final String explanation;
  final bool isBusy;
  final bool hasLocation;
  final VoidCallback onRequestHumanReview;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final detail = explanation.trim().isNotEmpty
        ? explanation.trim()
        : 'This photo appears to show minor or isolated litter.';

    return Card(
      key: const Key('not_reportable_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, color: colors.infoText, size: 20),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Not Eligible for Priority Incident Report',
                    style: textTheme.titleSmall?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(detail, style: textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Insignificant litter is excluded from priority hotspots and NGO cleanup funding.',
              style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.tonal(
              key: const Key('request_human_review_button'),
              onPressed: isBusy || !hasLocation ? null : onRequestHumanReview,
              child: const Text('Request Human Review'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              key: const Key('discard_not_reportable_button'),
              onPressed: isBusy ? null : onDiscard,
              child: const Text('Discard Draft'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HumanReviewBanner extends StatelessWidget {
  const _HumanReviewBanner({required this.explanation});

  final String explanation;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final body = explanation.trim().isNotEmpty
        ? explanation.trim()
        : 'An NGO or human reviewer will verify this report before it can enter priority hotspots or cleanup funding.';

    return Container(
      key: const Key('human_review_required_banner'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.moderateFill,
        borderRadius: BorderRadius.circular(AppRadii.input),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.person_search_outlined,
            size: 20,
            color: colors.moderateText,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Human / NGO Verification Required',
                  style: textTheme.labelLarge?.copyWith(
                    color: colors.moderateText,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  body,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.moderateText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({required this.draft, required this.onRefresh});

  final LocalDraft draft;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final sourceLabel = draft.locationSource == 'manual_approximate'
        ? 'Manual'
        : 'GPS';

    final coordsText = draft.hasLocation
        ? '${draft.latitude!.toStringAsFixed(4)}° N, ${draft.longitude!.toStringAsFixed(4)}° E'
        : 'Location unavailable';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadii.badge),
              ),
              child: Icon(
                Icons.location_on_outlined,
                size: 20,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Location ($sourceLabel)', style: textTheme.labelMedium),
                  const SizedBox(height: 2),
                  Text(coordsText, style: textTheme.bodyMedium),
                ],
              ),
            ),
            TextButton.icon(
              key: const Key('refresh_location_button'),
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewErrorBanner extends StatelessWidget {
  const _ReviewErrorBanner({
    required this.errorCode,
    required this.errorMessage,
    required this.retryAfterSeconds,
    required this.isBusy,
    this.onDiscard,
  });

  final String? errorCode;
  final String errorMessage;
  final int? retryAfterSeconds;
  final bool isBusy;
  final VoidCallback? onDiscard;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isRateLimited =
        errorCode == 'AI_QUOTA_EXHAUSTED' || errorCode == 'RATE_LIMITED';

    final fill = isRateLimited ? colors.moderateFill : colors.errorFill;
    final fg = isRateLimited ? colors.moderateText : colors.errorText;
    final icon = isRateLimited
        ? Icons.hourglass_bottom_outlined
        : Icons.error_outline;

    final fullMessage = retryAfterSeconds != null
        ? '$errorMessage (Please wait ${retryAfterSeconds}s before retrying.)'
        : errorMessage;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(AppRadii.input),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  fullMessage,
                  style: textTheme.bodySmall?.copyWith(color: fg),
                ),
              ),
            ],
          ),
          if (onDiscard != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const Key('discard_duplicate_draft_button'),
                onPressed: isBusy ? null : onDiscard,
                icon: Icon(Icons.delete_outline, size: 18, color: fg),
                label: Text('Discard Draft', style: TextStyle(color: fg)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
