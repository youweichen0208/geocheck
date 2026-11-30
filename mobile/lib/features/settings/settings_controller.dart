import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/features/settings/server_url_validator.dart';
import 'package:geocheck/features/settings/settings_store.dart';

final settingsControllerProvider =
    AsyncNotifierProvider<SettingsController, AppSettings>(
      SettingsController.new,
    );

final class SettingsController extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() {
    return ref.read(settingsStoreProvider).load();
  }

  Future<void> saveSettings(AppSettings settings) async {
    await ref.read(settingsStoreProvider).save(settings);
    state = AsyncData(settings);
  }

  Future<void> saveConnection(String baseUrl, {String? newToken}) async {
    final current = state.value;
    if (current == null) {
      throw StateError('settings are not loaded');
    }
    final normalized = ServerUrlValidator.normalize(baseUrl);
    final updated = current.copyWith(
      baseUrl: normalized,
      apiToken: newToken ?? current.apiToken,
    );
    await saveSettings(updated);
  }
}
