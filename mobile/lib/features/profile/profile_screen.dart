import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../auth/auth_controller.dart';
import 'profile_controller.dart';
import 'profile_form_card.dart';

/// Profile tab inside HomeShellScreen for editing handle/display name and signing out.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.profileController,
    required this.authController,
  });

  final ProfileController profileController;
  final AuthController authController;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.maxContentWidth,
            ),
            child: ListenableBuilder(
              listenable: authController,
              builder: (context, _) {
                final profile = authController.profile;
                final displayTitle =
                    (profile?.displayName != null &&
                        profile!.displayName!.trim().isNotEmpty)
                    ? profile.displayName!
                    : '@${profile?.username ?? 'member'}';

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: colors.secondaryFill,
                                borderRadius: BorderRadius.circular(
                                  AppRadii.input,
                                ),
                              ),
                              child: Icon(
                                Icons.person_outline,
                                color: colors.onSecondary,
                                size: 24,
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
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '@${profile?.username ?? ''}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ProfileFormCard(
                      controller: profileController,
                      submitLabel: 'Save Changes',
                      initialUsername: profile?.username ?? '',
                      initialDisplayName: profile?.displayName ?? '',
                      onSaved: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Profile updated.')),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    OutlinedButton.icon(
                      key: const Key('profile_sign_out_button'),
                      onPressed: authController.isBusy
                          ? null
                          : authController.signOut,
                      icon: const Icon(Icons.logout, size: 20),
                      label: const Text('Sign Out'),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
