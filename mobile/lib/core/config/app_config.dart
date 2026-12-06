/// Runtime environment configuration supplied via `--dart-define`.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabasePublishableKey,
    required this.apiBaseUrl,
  });

  final String supabaseUrl;
  final String supabasePublishableKey;
  final String apiBaseUrl;

  /// Reads build-time `--dart-define` values with emulator-friendly API default.
  factory AppConfig.fromEnvironment() {
    const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
    const supabasePublishableKey = String.fromEnvironment(
      'SUPABASE_PUBLISHABLE_KEY',
    );
    const apiBaseUrl = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:8000',
    );

    return AppConfig(
      supabaseUrl: supabaseUrl.trim(),
      supabasePublishableKey: supabasePublishableKey.trim(),
      apiBaseUrl: apiBaseUrl.trim().isEmpty
          ? 'http://10.0.2.2:8000'
          : apiBaseUrl.trim(),
    );
  }

  /// True when required Supabase public configuration is present.
  bool get isConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  List<String> get missingKeys => [
    if (supabaseUrl.isEmpty) 'SUPABASE_URL',
    if (supabasePublishableKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
  ];
}
