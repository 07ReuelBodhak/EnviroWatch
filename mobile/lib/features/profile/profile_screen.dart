import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../core/theme/app_tokens.dart';
import '../auth/auth_controller.dart';
import 'profile_avatar_service.dart';
import 'profile_controller.dart';
import 'profile_dashboard_controller.dart';
import 'profile_form_card.dart';
import 'profile_sub_screens.dart';
import 'restriction_banner.dart';

/// Profile tab inside HomeShellScreen matching the approved dashboard layout.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.profileController,
    required this.authController,
    this.dashboardController,
    this.avatarService,
  });

  final ProfileController profileController;
  final AuthController authController;
  final ProfileDashboardController? dashboardController;
  final ProfileAvatarService? avatarService;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final ProfileAvatarService _avatarService;

  @override
  void initState() {
    super.initState();
    _avatarService = widget.avatarService ?? ImagePickerProfileAvatarService();
    widget.dashboardController?.initialize();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final listenables = <Listenable>[
      widget.authController,
      if (widget.dashboardController != null) widget.dashboardController!,
    ];

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          await widget.dashboardController?.loadDashboard();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.maxContentWidth,
              ),
              child: ListenableBuilder(
                listenable: Listenable.merge(listenables),
                builder: (context, _) {
                  final dashboardCtrl = widget.dashboardController;
                  final dashboard = dashboardCtrl?.dashboard;
                  final profile =
                      dashboard?.profile ?? widget.authController.profile;
                  final stats =
                      dashboard?.stats ??
                      const ProfileStats(
                        verifiedReportsCount: 0,
                        completedCleanupsCount: 0,
                        totalVerifiedHours: 0,
                        earnedBadgesCount: 0,
                      );
                  final badges = dashboard?.badges ?? const <BadgeItem>[];
                  final restriction = dashboardCtrl?.activeRestriction;

                  final displayTitle =
                      (profile?.displayName != null &&
                          profile!.displayName!.trim().isNotEmpty)
                      ? profile.displayName!
                      : '@${profile?.username ?? 'member'}';

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (dashboardCtrl?.isLoading == true &&
                          dashboard == null) ...[
                        const LinearProgressIndicator(),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (dashboardCtrl?.errorMessage != null &&
                          dashboard == null) ...[
                        _DashboardErrorCard(
                          message: dashboardCtrl!.errorMessage!,
                          onRetry: dashboardCtrl.loadDashboard,
                        ),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      _ProfileHeaderCard(
                        displayTitle: displayTitle,
                        username: profile?.username ?? '',
                        avatarUrl: profile?.avatarUrl,
                        isBusy: dashboardCtrl?.isBusy ?? false,
                        onEditAvatar: dashboardCtrl == null
                            ? null
                            : () => _openAvatarOptions(
                                context,
                                dashboardCtrl,
                                hasAvatar:
                                    profile?.avatarUrl != null &&
                                    profile!.avatarUrl!.isNotEmpty,
                              ),
                        onEditProfile: () => _openEditProfileSheet(
                          context,
                          profile?.username ?? '',
                          profile?.displayName ?? '',
                        ),
                      ),
                      if (restriction != null && dashboardCtrl != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        ActiveRestrictionBanner(
                          restriction: restriction,
                          onAppealPressed: () => showRestrictionAppealDialog(
                            context: context,
                            dashboardController: dashboardCtrl,
                            restriction: restriction,
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      _StatsSummaryCard(stats: stats),
                      const SizedBox(height: AppSpacing.md),
                      _BadgesMilestoneCard(
                        badges: badges,
                        onOpenCatalogue: () => _openScreen(
                          context,
                          BadgeCatalogueScreen(badges: badges),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      _ProfileActionListCard(
                        onMyReports: () => _openScreen(
                          context,
                          MyReportsScreen(
                            reports:
                                dashboard?.myReports ?? const <MyReportItem>[],
                          ),
                        ),
                        onMyNgoActivities: () => _openScreen(
                          context,
                          MyNgoActivitiesScreen(
                            activities:
                                dashboard?.ngoHistory ??
                                const <NgoActivityItem>[],
                            dashboardController: dashboardCtrl,
                          ),
                        ),
                        onCertificates: () => _openScreen(
                          context,
                          CertificatesScreen(
                            certificates:
                                dashboard?.certificates ??
                                const <CertificateItem>[],
                          ),
                        ),
                        onBadgeCatalogue: () => _openScreen(
                          context,
                          BadgeCatalogueScreen(badges: badges),
                        ),
                        onSignOut: widget.authController.isBusy
                            ? null
                            : widget.authController.signOut,
                        onDeleteAccount: dashboardCtrl == null
                            ? null
                            : () => showDeleteAccountDialog(
                                context: context,
                                dashboardController: dashboardCtrl,
                              ),
                        colors: colors,
                        textTheme: textTheme,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openScreen(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  Future<void> _openEditProfileSheet(
    BuildContext context,
    String username,
    String displayName,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          MediaQuery.of(sheetContext).viewInsets.bottom + AppSpacing.lg,
        ),
        child: SingleChildScrollView(
          child: ProfileFormCard(
            controller: widget.profileController,
            submitLabel: 'Save Changes',
            initialUsername: username,
            initialDisplayName: displayName,
            onSaved: () {
              Navigator.of(sheetContext).pop();
              widget.dashboardController?.loadDashboard();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Profile updated.')),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _openAvatarOptions(
    BuildContext context,
    ProfileDashboardController dashboardCtrl, {
    required bool hasAvatar,
  }) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('avatar_pick_gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from Gallery'),
              onTap: () => Navigator.of(sheetContext).pop('gallery'),
            ),
            ListTile(
              key: const Key('avatar_pick_camera'),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take Photo'),
              onTap: () => Navigator.of(sheetContext).pop('camera'),
            ),
            if (hasAvatar)
              ListTile(
                key: const Key('avatar_remove'),
                leading: Icon(
                  Icons.delete_outline,
                  color: AppColors.of(sheetContext).errorText,
                ),
                title: Text(
                  'Remove Avatar',
                  style: TextStyle(color: AppColors.of(sheetContext).errorText),
                ),
                onTap: () => Navigator.of(sheetContext).pop('remove'),
              ),
          ],
        ),
      ),
    );

    if (!context.mounted || choice == null) return;

    if (choice == 'remove') {
      final ok = await dashboardCtrl.removeAvatar();
      if (ok && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile avatar removed.')));
      }
      return;
    }

    final picked = choice == 'gallery'
        ? await _avatarService.pickFromGallery()
        : await _avatarService.pickFromCamera();
    if (picked == null || !context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Preview Avatar'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.input),
              child: SizedBox(
                width: 160,
                height: 160,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Image.memory(
                    picked.bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Center(
                      child: Icon(Icons.person_outline, size: 48),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Image will be square-cropped (1:1) and EXIF metadata removed.',
              style: Theme.of(dialogContext).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('avatar_preview_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Save Avatar'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final ok = await dashboardCtrl.uploadAvatar(
        picked.bytes,
        picked.filename,
      );
      if (ok && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile avatar updated.')));
      }
    }
  }
}

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({
    required this.displayTitle,
    required this.username,
    required this.avatarUrl,
    required this.isBusy,
    required this.onEditProfile,
    this.onEditAvatar,
  });

  final String displayTitle;
  final String username;
  final String? avatarUrl;
  final bool isBusy;
  final VoidCallback onEditProfile;
  final VoidCallback? onEditAvatar;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            GestureDetector(
              key: const Key('profile_avatar_edit_button'),
              onTap: isBusy ? null : onEditAvatar,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: colors.secondaryFill,
                      borderRadius: BorderRadius.circular(AppRadii.input),
                      border: Border.all(color: colors.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: (avatarUrl != null && avatarUrl!.isNotEmpty)
                        ? Image.network(
                            avatarUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              Icons.person_outline,
                              color: colors.onSecondary,
                              size: 32,
                            ),
                          )
                        : Icon(
                            Icons.person_outline,
                            color: colors.onSecondary,
                            size: 32,
                          ),
                  ),
                  if (onEditAvatar != null)
                    Positioned(
                      right: -4,
                      bottom: -4,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: colors.surfaceCard,
                          shape: BoxShape.circle,
                          border: Border.all(color: colors.borderSubtle),
                        ),
                        child: Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayTitle,
                    style: textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '@$username',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            OutlinedButton(
              key: const Key('profile_edit_button'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: onEditProfile,
              child: const Text('Edit Profile'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsSummaryCard extends StatelessWidget {
  const _StatsSummaryCard({required this.stats});

  final ProfileStats stats;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hoursText = stats.totalVerifiedHours == stats.totalVerifiedHours.roundToDouble()
        ? '${stats.totalVerifiedHours.toInt()}h'
        : '${stats.totalVerifiedHours.toStringAsFixed(1)}h';

    return Card(
      key: const Key('profile_stats_card'),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.md,
          horizontal: AppSpacing.sm,
        ),
        child: IntrinsicHeight(
          child: Row(
            children: [
              Expanded(
                child: _StatColumn(
                  value: '${stats.verifiedReportsCount}',
                  label: 'Verified Reports',
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: colors.borderSubtle),
              Expanded(
                child: _StatColumn(
                  value: '${stats.completedCleanupsCount}',
                  label: 'Completed Cleanups',
                ),
              ),
              VerticalDivider(width: 1, thickness: 1, color: colors.borderSubtle),
              Expanded(
                child: _StatColumn(
                  value: hoursText,
                  label: 'Verified Hours',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  const _StatColumn({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: textTheme.headlineMedium?.copyWith(
            color: colors.primaryAccent,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          label,
          style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceMuted),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _BadgesMilestoneCard extends StatelessWidget {
  const _BadgesMilestoneCard({
    required this.badges,
    required this.onOpenCatalogue,
  });

  final List<BadgeItem> badges;
  final VoidCallback onOpenCatalogue;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final earned = badges.where((b) => b.earned).toList();
    final nextMilestone = badges.where((b) => !b.earned).firstOrNull;
    final progressRatio =
        (nextMilestone != null && nextMilestone.milestoneCount > 0)
        ? (nextMilestone.progress / nextMilestone.milestoneCount).clamp(0.0, 1.0)
        : 1.0;

    return Card(
      key: const Key('profile_badges_card'),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Earned Badges', style: textTheme.titleMedium),
                ),
                Text(
                  '${earned.length} Unlocked',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            if (earned.isEmpty)
              Text(
                'No badges unlocked yet. Submit verified reports or join a cleanup to earn your first badge.',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceMuted,
                ),
              )
            else
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: earned
                    .map(
                      (badge) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: colors.secondaryFill,
                          borderRadius: BorderRadius.circular(AppRadii.badge),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_outlined,
                              size: 16,
                              color: colors.onSecondary,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              badge.title,
                              style: textTheme.labelMedium?.copyWith(
                                color: colors.onSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            if (nextMilestone != null) ...[
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Next Milestone: ${nextMilestone.title}',
                      style: textTheme.labelLarge,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${nextMilestone.progress} / ${nextMilestone.milestoneCount}',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progressRatio,
                  minHeight: 8,
                  backgroundColor: colors.surfaceElevated,
                  color: colors.primary,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('view_badge_catalogue_link'),
                onPressed: onOpenCatalogue,
                child: const Text('View Badge Catalogue'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileActionListCard extends StatelessWidget {
  const _ProfileActionListCard({
    required this.onMyReports,
    required this.onMyNgoActivities,
    required this.onCertificates,
    required this.onBadgeCatalogue,
    required this.onSignOut,
    required this.onDeleteAccount,
    required this.colors,
    required this.textTheme,
  });

  final VoidCallback onMyReports;
  final VoidCallback onMyNgoActivities;
  final VoidCallback onCertificates;
  final VoidCallback onBadgeCatalogue;
  final VoidCallback? onSignOut;
  final VoidCallback? onDeleteAccount;
  final AppColors colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        children: [
          _ActionRow(
            rowKey: const Key('profile_my_reports_row'),
            icon: Icons.assignment_outlined,
            label: 'My Reports',
            onTap: onMyReports,
          ),
          Divider(height: 1, thickness: 1, color: colors.borderSubtle),
          _ActionRow(
            rowKey: const Key('profile_ngo_activities_row'),
            icon: Icons.volunteer_activism_outlined,
            label: 'My NGO Activities',
            onTap: onMyNgoActivities,
          ),
          Divider(height: 1, thickness: 1, color: colors.borderSubtle),
          _ActionRow(
            rowKey: const Key('profile_certificates_row'),
            icon: Icons.workspace_premium_outlined,
            label: 'Certificates & Training',
            onTap: onCertificates,
          ),
          Divider(height: 1, thickness: 1, color: colors.borderSubtle),
          _ActionRow(
            rowKey: const Key('profile_badge_catalogue_row'),
            icon: Icons.military_tech_outlined,
            label: 'Badge Catalogue',
            onTap: onBadgeCatalogue,
          ),
          Divider(height: 1, thickness: 1, color: colors.borderSubtle),
          _ActionRow(
            rowKey: const Key('profile_sign_out_button'),
            icon: Icons.logout,
            label: 'Sign Out',
            showChevron: false,
            onTap: onSignOut,
          ),
          if (onDeleteAccount != null) ...[
            Divider(height: 1, thickness: 1, color: colors.borderSubtle),
            _ActionRow(
              rowKey: const Key('profile_delete_account_row'),
              icon: Icons.delete_outline,
              label: 'Delete Account',
              textColor: colors.errorText,
              iconColor: colors.errorText,
              showChevron: false,
              onTap: onDeleteAccount,
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.rowKey,
    required this.icon,
    required this.label,
    this.onTap,
    this.textColor,
    this.iconColor,
    this.showChevron = true,
  });

  final Key rowKey;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? textColor;
  final Color? iconColor;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ListTile(
      key: rowKey,
      leading: Icon(icon, color: iconColor ?? colors.onSurface),
      title: Text(
        label,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: textColor),
      ),
      trailing: showChevron
          ? Icon(Icons.chevron_right, color: colors.onSurfaceMuted)
          : null,
      onTap: onTap,
    );
  }
}

class _DashboardErrorCard extends StatelessWidget {
  const _DashboardErrorCard({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined, color: colors.errorText),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(message)),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
