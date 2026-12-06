import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'core/network/api_client.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/app_tokens.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/auth_repository.dart';
import 'features/profile/profile_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final config = AppConfig.fromEnvironment();
  if (!config.isConfigured) {
    runApp(ConfigurationErrorApp(missingKeys: config.missingKeys));
    return;
  }

  await Supabase.initialize(
    url: config.supabaseUrl,
    publishableKey: config.supabasePublishableKey,
  );

  final authRepository = SupabaseAuthRepository(Supabase.instance.client);
  final apiClient = ApiClient(
    baseUrl: config.apiBaseUrl,
    getAccessToken: () async => authRepository.accessToken,
    refreshSession: authRepository.refreshSession,
  );
  final authController = AuthController(
    authRepository: authRepository,
    apiClient: apiClient,
  );
  final profileController = ProfileController(
    apiClient: apiClient,
    authController: authController,
  );

  await authController.initialize();

  final router = createAppRouter(
    authController: authController,
    profileController: profileController,
  );

  runApp(EnviroWatchApp(router: router));
}

class EnviroWatchApp extends StatelessWidget {
  const EnviroWatchApp({super.key, required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'EnviroWatch',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      routerConfig: router,
    );
  }
}

/// Readable fallback shown when required `--dart-define` values are absent.
class ConfigurationErrorApp extends StatelessWidget {
  const ConfigurationErrorApp({super.key, required this.missingKeys});

  final List<String> missingKeys;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EnviroWatch Configuration Error',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: Builder(
        builder: (context) {
          final colors = AppColors.of(context);
          final textTheme = Theme.of(context).textTheme;

          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppSizes.maxContentWidth,
                    ),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(
                              Icons.settings_outlined,
                              size: 40,
                              color: colors.errorText,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              'Configuration Required',
                              style: textTheme.headlineMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Missing required --dart-define values: ${missingKeys.join(', ')}.',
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
            ),
          );
        },
      ),
    );
  }
}
