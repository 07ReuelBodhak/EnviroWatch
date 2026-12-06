import 'package:flutter/material.dart';

import '../../core/theme/app_tokens.dart';
import '../auth/auth_controller.dart';
import 'profile_controller.dart';
import 'profile_form_card.dart';

/// Onboarding screen shown when an authenticated user does not yet have a profile.
class ProfileSetupScreen extends StatelessWidget {
  const ProfileSetupScreen({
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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile Setup'),
        actions: [
          TextButton(
            key: const Key('profile_setup_sign_out_button'),
            onPressed: authController.signOut,
            child: const Text('Sign Out'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.maxContentWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Choose your public handle',
                    style: textTheme.headlineMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Your username identifies your community reports. Your email is never shown publicly.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceMuted,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  ProfileFormCard(
                    controller: profileController,
                    submitLabel: 'Save & Continue',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
