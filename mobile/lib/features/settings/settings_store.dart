import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeMode { system, light, dark }

final class AppSettings {
  const AppSettings({
    required this.baseUrl,
    required this.apiToken,
    required this.themeMode,
    required this.showSensitiveCoordinates,
  });

  const AppSettings.initial()
    : baseUrl = '',
      apiToken = '',
      themeMode = AppThemeMode.system,
      showSensitiveCoordinates = false;

  final String baseUrl;
  final String apiToken;
  final AppThemeMode themeMode;
  final bool showSensitiveCoordinates;

  bool get hasApiToken => apiToken.isNotEmpty;

  AppSettings copyWith({
    String? baseUrl,
    String? apiToken,
    AppThemeMode? themeMode,
    bool? showSensitiveCoordinates,
  }) {
    return AppSettings(
      baseUrl: baseUrl ?? this.baseUrl,
      apiToken: apiToken ?? this.apiToken,
      themeMode: themeMode ?? this.themeMode,
      showSensitiveCoordinates:
          showSensitiveCoordinates ?? this.showSensitiveCoordinates,
    );
  }

  @override
  String toString() =>
      'AppSettings(baseUrl: $baseUrl, token: [redacted], '
      'themeMode: $themeMode, showSensitiveCoordinates: '
      '$showSensitiveCoordinates)';
}

abstract interface class SettingsStore {
  Future<AppSettings> load();

  Future<void> save(AppSettings settings);
}

final class PersistentSettingsStore implements SettingsStore {
  PersistentSettingsStore({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const _baseUrlKey = 'server.base_url';
  static const _themeModeKey = 'appearance.theme_mode';
  static const _coordinatesKey = 'privacy.show_sensitive_coordinates';
  static const _tokenKey = 'server.api_token';

  final FlutterSecureStorage _secureStorage;

  @override
  Future<AppSettings> load() async {
    final preferences = await SharedPreferences.getInstance();
    final token = await _secureStorage.read(key: _tokenKey);
    final themeName = preferences.getString(_themeModeKey);
    final themeMode =
        AppThemeMode.values.asNameMap()[themeName] ?? AppThemeMode.system;
    return AppSettings(
      baseUrl: preferences.getString(_baseUrlKey) ?? '',
      apiToken: token ?? '',
      themeMode: themeMode,
      showSensitiveCoordinates: preferences.getBool(_coordinatesKey) ?? false,
    );
  }

  @override
  Future<void> save(AppSettings settings) async {
    final preferences = await SharedPreferences.getInstance();
    await Future.wait<void>([
      preferences.setString(_baseUrlKey, settings.baseUrl),
      preferences.setString(_themeModeKey, settings.themeMode.name),
      preferences.setBool(_coordinatesKey, settings.showSensitiveCoordinates),
    ]);
    if (settings.apiToken.isEmpty) {
      await _secureStorage.delete(key: _tokenKey);
    } else {
      await _secureStorage.write(key: _tokenKey, value: settings.apiToken);
    }
  }
}
