import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/alerts/alerts_controller.dart';
import '../../features/auth/auth_controller.dart';
import '../../features/auth/auth_screen.dart';
import '../../features/cleanups/cleanups_controller.dart';
import '../../features/map/map_controller.dart';
import '../../features/profile/profile_controller.dart';
import '../../features/profile/profile_dashboard_controller.dart';
import '../../features/profile/profile_setup_screen.dart';
import '../../features/report/report_controller.dart';
import '../../features/shell/home_shell_screen.dart';
import '../config/app_config.dart';
import '../theme/app_tokens.dart';

abstract final class AppRoutes {
  static const String loading = '/loading';
  static const String auth = '/auth';
  static const String profileSetup = '/profile-setup';
  static const String profileRetry = '/profile-retry';
  static const String home = '/';
}

/// Builds the application [GoRouter] driven by [AuthController] state changes.
GoRouter createAppRouter({
  required AuthController authController,
  required ProfileController profileController,
  ProfileDashboardController? dashboardController,
  ReportController? reportController,
  MapController? mapController,
  CleanupsController? cleanupsController,
  AlertsController? alertsController,
  String mapTileUrlTemplate = AppConfig.defaultMapTileUrlTemplate,
}) {
  return GoRouter(
    initialLocation: AppRoutes.loading,
    refreshListenable: authController,
    redirect: (context, state) {
      final location = state.matchedLocation;

      switch (authController.status) {
        case AuthStatus.unknown:
          return location == AppRoutes.loading ? null : AppRoutes.loading;
        case AuthStatus.unauthenticated:
          return location == AppRoutes.auth ? null : AppRoutes.auth;
        case AuthStatus.authenticatedNeedsProfile:
          return location == AppRoutes.profileSetup
              ? null
              : AppRoutes.profileSetup;
        case AuthStatus.profileCheckFailed:
          return location == AppRoutes.profileRetry
              ? null
              : AppRoutes.profileRetry;
        case AuthStatus.authenticatedReady:
          if (location == AppRoutes.loading ||
              location == AppRoutes.auth ||
              location == AppRoutes.profileSetup ||
              location == AppRoutes.profileRetry) {
            return AppRoutes.home;
          }
          return null;
      }
    },
    routes: [
      GoRoute(
        path: AppRoutes.loading,
        builder: (context, state) => const _LoadingScreen(),
      ),
      GoRoute(
        path: AppRoutes.auth,
        builder: (context, state) => AuthScreen(controller: authController),
      ),
      GoRoute(
        path: AppRoutes.profileSetup,
        builder: (context, state) => ProfileSetupScreen(
          profileController: profileController,
          authController: authController,
        ),
      ),
      GoRoute(
        path: AppRoutes.profileRetry,
        builder: (context, state) =>
            _ProfileCheckFailedScreen(authController: authController),
      ),
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => HomeShellScreen(
          authController: authController,
          profileController: profileController,
          dashboardController: dashboardController,
          reportController: reportController,
          mapController: mapController,
          cleanupsController: cleanupsController,
          alertsController: alertsController,
          mapTileUrlTemplate: mapTileUrlTemplate,
        ),
      ),
    ],
  );
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _ProfileCheckFailedScreen extends StatelessWidget {
  const _ProfileCheckFailedScreen({required this.authController});

  final AuthController authController;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Connection Issue')),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.maxContentWidth,
              ),
              child: ListenableBuilder(
                listenable: authController,
                builder: (context, _) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.lg),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Icon(
                            Icons.cloud_off_outlined,
                            size: 40,
                            color: colors.moderateText,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          Text(
                            'Could not load your profile',
                            style: textTheme.headlineMedium,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            authController.errorMessage ??
                                'Please check your connection and try again.',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceMuted,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          FilledButton(
                            key: const Key('profile_retry_button'),
                            onPressed: authController.isBusy
                                ? null
                                : authController.retryProfileCheck,
                            child: authController.isBusy
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: colors.onPrimary,
                                    ),
                                  )
                                : const Text('Retry'),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          OutlinedButton(
                            key: const Key('profile_retry_sign_out_button'),
                            onPressed: authController.isBusy
                                ? null
                                : authController.signOut,
                            child: const Text('Sign Out'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
