import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../profile/profile_dashboard_controller.dart';
import '../profile/restriction_banner.dart';
import 'ai_analysis_review_screen.dart';
import 'local_drafts_repository.dart';
import 'report_controller.dart';

/// Report tab (`HomeShellScreen` index 1) for camera-only capture and durable local drafts.
class ReportTabScreen extends StatelessWidget {
  const ReportTabScreen({
    super.key,
    required this.controller,
    this.dashboardController,
    this.imageBuilder,
  });

  final ReportController controller;
  final ProfileDashboardController? dashboardController;

  /// Optional override for widget tests to avoid reading real disk files.
  final Widget Function(BuildContext context, String path)? imageBuilder;

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[controller, ?dashboardController];
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        if (!controller.isSupportedPlatform) {
          return const _UnsupportedPlatformView();
        }
        final restriction = dashboardController?.activeRestriction;
        final isRestricted = restriction != null;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.maxContentWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (restriction != null && dashboardController != null) ...[
                      ActiveRestrictionBanner(
                        restriction: restriction,
                        blockedActionLabel: 'Reporting Temporarily Restricted',
                        onAppealPressed: () => showRestrictionAppealDialog(
                          context: context,
                          dashboardController: dashboardController!,
                          restriction: restriction,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    _CaptureActionCard(
                      controller: controller,
                      isRestricted: isRestricted,
                    ),
                    if (controller.errorMessage != null) ...[
                      const SizedBox(height: AppSpacing.md),
                      _TabErrorBanner(
                        errorCode: controller.errorCode,
                        message: controller.errorMessage!,
                        retryAfterSeconds: controller.retryAfterSeconds,
                        onDismiss: controller.clearError,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Saved Drafts',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (controller.drafts.isEmpty)
                      const _EmptyDraftsCard()
                    else
                      for (final draft in controller.drafts) ...[
                        _DraftCard(
                          draft: draft,
                          isBusy: controller.isBusy || isRestricted,
                          imageBuilder: imageBuilder,
                          onRetryLocation: () =>
                              controller.retryLocation(draft.localId),
                          onAnalyze: () => _handleAnalyze(context, draft),
                          onResumeReview: () =>
                              _openReviewScreen(context, draft),
                          onDiscard: () =>
                              controller.discardDraft(draft.localId),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleAnalyze(BuildContext context, LocalDraft draft) async {
    final updated = await controller.analyzeDraft(draft.localId);
    if (updated != null &&
        updated.status == DraftStatus.awaitingUserReview &&
        context.mounted) {
      await _openReviewScreen(context, updated);
    }
  }

  Future<void> _openReviewScreen(BuildContext context, LocalDraft draft) async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AiAnalysisReviewScreen(
          controller: controller,
          draft: draft,
          imageBuilder: imageBuilder,
        ),
      ),
    );
    if (submitted == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Environmental report submitted.')),
      );
    }
  }
}

class _UnsupportedPlatformView extends StatelessWidget {
  const _UnsupportedPlatformView();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.maxContentWidth,
            ),
            child: Card(
              key: const Key('unsupported_platform_card'),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: BorderRadius.circular(AppRadii.input),
                      ),
                      child: Icon(
                        Icons.android_outlined,
                        color: colors.primaryAccent,
                        size: 24,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Android App Required',
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Camera-only hazard capture and offline SQLite drafts require the Android app. Web browsers do not support this reporting workflow.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceMuted,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptureActionCard extends StatelessWidget {
  const _CaptureActionCard({
    required this.controller,
    this.isRestricted = false,
  });

  final ReportController controller;
  final bool isRestricted;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Report Environmental Hazard', style: textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Take a live camera photo. Drafts are saved locally on your device until you choose to analyze and submit.',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              key: const Key('capture_hazard_photo_button'),
              onPressed: (controller.isBusy || isRestricted)
                  ? null
                  : controller.captureNewDraft,
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('Capture Hazard Photo'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyDraftsCard extends StatelessWidget {
  const _EmptyDraftsCard();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          'No saved drafts yet. Tap Capture Hazard Photo to document a local environmental issue.',
          style: textTheme.bodyMedium?.copyWith(color: colors.onSurfaceMuted),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _DraftCard extends StatelessWidget {
  const _DraftCard({
    required this.draft,
    required this.isBusy,
    required this.onRetryLocation,
    required this.onAnalyze,
    required this.onResumeReview,
    required this.onDiscard,
    this.imageBuilder,
  });

  final LocalDraft draft;
  final bool isBusy;
  final VoidCallback onRetryLocation;
  final VoidCallback onAnalyze;
  final VoidCallback onResumeReview;
  final VoidCallback onDiscard;
  final Widget Function(BuildContext context, String path)? imageBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: Key('draft_card_${draft.localId}'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _DraftThumbnail(
                  draft: draft,
                  imageBuilder: imageBuilder,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DraftStatusBadge(status: draft.status),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        draft.hasLocation
                            ? '${draft.latitude!.toStringAsFixed(4)}, ${draft.longitude!.toStringAsFixed(4)}'
                            : 'Location needed before analysis',
                        style: textTheme.bodySmall,
                      ),
                      if (draft.lastErrorMessage != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          draft.lastErrorMessage!,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.errorText,
                          ),
                        ),
                      ],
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
                if (draft.status == DraftStatus.needsLocation)
                  FilledButton.tonalIcon(
                    key: Key('retry_location_${draft.localId}'),
                    onPressed: isBusy ? null : onRetryLocation,
                    icon: const Icon(Icons.my_location, size: 18),
                    label: const Text('Retry Location'),
                  ),
                if (draft.status == DraftStatus.draftLocal ||
                    draft.status == DraftStatus.analysisFailed)
                  FilledButton.icon(
                    key: Key('analyze_photo_${draft.localId}'),
                    onPressed: isBusy ? null : onAnalyze,
                    icon: const Icon(Icons.auto_awesome, size: 18),
                    label: const Text('Analyze Photo'),
                  ),
                if (draft.status == DraftStatus.awaitingUserReview)
                  FilledButton.icon(
                    key: Key('resume_review_${draft.localId}'),
                    onPressed: isBusy ? null : onResumeReview,
                    icon: const Icon(Icons.rate_review_outlined, size: 18),
                    label: const Text('Resume Review'),
                  ),
                OutlinedButton.icon(
                  key: Key('discard_draft_${draft.localId}'),
                  onPressed: isBusy ? null : onDiscard,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(
                    draft.status == DraftStatus.submitted ||
                            draft.status == DraftStatus.notReportable ||
                            draft.status == DraftStatus.pendingHumanReview
                        ? 'Remove'
                        : 'Discard Draft',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DraftThumbnail extends StatelessWidget {
  const _DraftThumbnail({required this.draft, this.imageBuilder});

  final LocalDraft draft;
  final Widget Function(BuildContext context, String path)? imageBuilder;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadii.badge),
        border: Border.all(color: colors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: draft.status == DraftStatus.submitted
          ? Icon(Icons.check_circle_outline, color: colors.lowText)
          : draft.status == DraftStatus.pendingHumanReview
          ? Icon(Icons.person_search_outlined, color: colors.moderateText)
          : draft.status == DraftStatus.notReportable
          ? Icon(Icons.info_outline, color: colors.infoText)
          : imageBuilder != null
          ? imageBuilder!(context, draft.localImagePath)
          : Image.file(
              File(draft.localImagePath),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Icon(
                Icons.photo_camera_outlined,
                color: colors.onSurfaceMuted,
              ),
            ),
    );
  }
}

class _DraftStatusBadge extends StatelessWidget {
  const _DraftStatusBadge({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    late final Color fill;
    late final Color fg;
    late final IconData icon;
    late final String label;

    switch (status) {
      case DraftStatus.needsLocation:
        fill = colors.moderateFill;
        fg = colors.moderateText;
        icon = Icons.location_off_outlined;
        label = 'Needs Location';
      case DraftStatus.draftLocal:
        fill = colors.infoFill;
        fg = colors.infoText;
        icon = Icons.save_outlined;
        label = 'Saved Offline';
      case DraftStatus.analysisFailed:
        fill = colors.errorFill;
        fg = colors.errorText;
        icon = Icons.error_outline;
        label = 'Analysis Failed';
      case DraftStatus.awaitingUserReview:
        fill = colors.secondaryFill;
        fg = colors.onSecondary;
        icon = Icons.rate_review_outlined;
        label = 'Ready for Review';
      case DraftStatus.notReportable:
        fill = colors.infoFill;
        fg = colors.infoText;
        icon = Icons.info_outline;
        label = 'Not Reportable';
      case DraftStatus.pendingHumanReview:
        fill = colors.moderateFill;
        fg = colors.moderateText;
        icon = Icons.person_search_outlined;
        label = 'Pending Human Review';
      case DraftStatus.submitted:
        fill = colors.lowFill;
        fg = colors.lowText;
        icon = Icons.check_circle_outline;
        label = 'Submitted';
      default:
        fill = colors.infoFill;
        fg = colors.infoText;
        icon = Icons.help_outline;
        label = status;
    }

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
          Text(label, style: textTheme.labelMedium?.copyWith(color: fg)),
        ],
      ),
    );
  }
}

class _TabErrorBanner extends StatelessWidget {
  const _TabErrorBanner({
    required this.errorCode,
    required this.message,
    required this.retryAfterSeconds,
    required this.onDismiss,
  });

  final String? errorCode;
  final String message;
  final int? retryAfterSeconds;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isRateLimited =
        errorCode == 'AI_QUOTA_EXHAUSTED' || errorCode == 'RATE_LIMITED';
    final fill = isRateLimited ? colors.moderateFill : colors.errorFill;
    final fg = isRateLimited ? colors.moderateText : colors.errorText;

    final fullMessage = retryAfterSeconds != null
        ? '$message (Retry after ${retryAfterSeconds}s.)'
        : message;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(AppRadii.input),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isRateLimited
                ? Icons.hourglass_bottom_outlined
                : Icons.error_outline,
            size: 20,
            color: fg,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              fullMessage,
              style: textTheme.bodySmall?.copyWith(color: fg),
            ),
          ),
          IconButton(
            onPressed: onDismiss,
            icon: Icon(Icons.close, size: 18, color: fg),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
