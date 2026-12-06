/// Runtime environment configuration supplied via `--dart-define`.
class AppConfig {
  static const String defaultApiBaseUrl = 'http://10.0.2.2:8000';
  static const String defaultMapTileUrlTemplate =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  const AppConfig({
    required this.supabaseUrl,
    required this.supabasePublishableKey,
    required this.apiBaseUrl,
    this.mapTileUrlTemplate = defaultMapTileUrlTemplate,
    this.demoMode = false,
    this.demoUserIndex = 1,
  });

  final String supabaseUrl;
  final String supabasePublishableKey;
  final String apiBaseUrl;
  final String mapTileUrlTemplate;
  final bool demoMode;
  final int demoUserIndex;

  /// Reads build-time `--dart-define` values with emulator-friendly API default.
  factory AppConfig.fromEnvironment() {
    const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
    const supabasePublishableKey = String.fromEnvironment(
      'SUPABASE_PUBLISHABLE_KEY',
    );
    const apiBaseUrl = String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: defaultApiBaseUrl,
    );
    const mapTileUrlTemplate = String.fromEnvironment(
      'MAP_TILE_URL',
      defaultValue: defaultMapTileUrlTemplate,
    );
    const demoMode = bool.fromEnvironment('DEMO_MODE', defaultValue: false);
    const demoUserIndex = int.fromEnvironment('DEMO_USER', defaultValue: 1);

    return AppConfig(
      supabaseUrl: supabaseUrl.trim(),
      supabasePublishableKey: supabasePublishableKey.trim(),
      apiBaseUrl: apiBaseUrl.trim().isEmpty
          ? defaultApiBaseUrl
          : apiBaseUrl.trim(),
      mapTileUrlTemplate: mapTileUrlTemplate.trim().isEmpty
          ? defaultMapTileUrlTemplate
          : mapTileUrlTemplate.trim(),
      demoMode: demoMode,
      demoUserIndex: demoUserIndex,
    );
  }

  /// True when required Supabase public configuration is present (or Demo Mode is active).
  bool get isConfigured =>
      demoMode || (supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty);

  List<String> get missingKeys => demoMode
      ? const []
      : [
          if (supabaseUrl.isEmpty) 'SUPABASE_URL',
          if (supabasePublishableKey.isEmpty) 'SUPABASE_PUBLISHABLE_KEY',
        ];
}
