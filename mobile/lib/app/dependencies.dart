import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/features/settings/settings_store.dart';

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => PersistentSettingsStore(),
);
