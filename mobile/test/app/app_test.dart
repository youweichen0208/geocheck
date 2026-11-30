import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocheck/app/app.dart';
import 'package:geocheck/app/dependencies.dart';
import 'package:geocheck/features/dashboard/connection_tester.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';
import 'package:geocheck/features/settings/settings_store.dart';

class FakeConnectionTester implements ConnectionTester {
  String? testedUrl;

  @override
  Future<HealthStatus> test(String baseUrl, {String? newToken}) async {
    testedUrl = baseUrl;
    return const HealthStatus(
      isHealthy: true,
      version: '0.1.0-test',
      geoIpLoaded: false,
      geoIpVersion: null,
    );
  }
}

class InMemorySettingsStore implements SettingsStore {
  InMemorySettingsStore(this._settings);

  AppSettings _settings;

  @override
  Future<AppSettings> load() async => _settings;

  @override
  Future<void> save(AppSettings settings) async {
    _settings = settings;
  }
}

void main() {
  testWidgets('user can navigate between the four primary destinations', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(
            InMemorySettingsStore(AppSettings.initial()),
          ),
        ],
        child: const GeoCheckApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('实验'), findsOneWidget);
    expect(find.text('相机'), findsOneWidget);
    expect(find.text('记录'), findsOneWidget);
    expect(find.text('位置与网络观测'), findsOneWidget);

    await tester.tap(find.text('实验'));
    await tester.pumpAndSettle();

    expect(find.text('独立位置与网络分析'), findsOneWidget);
    expect(find.text('测试样本，仅作用于本应用'), findsOneWidget);
  });

  testWidgets('user can select and persist dark theme', (tester) async {
    final store = InMemorySettingsStore(AppSettings.initial());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
        child: const GeoCheckApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect((await store.load()).themeMode, AppThemeMode.dark);
  });

  testWidgets('user can save an HTTPS server and a concealed token', (
    tester,
  ) async {
    final store = InMemorySettingsStore(AppSettings.initial());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
        child: const GeoCheckApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('服务连接'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('serverBaseUrlField')),
      'https://api.example.com',
    );
    await tester.enterText(
      find.byKey(const Key('apiTokenField')),
      'test-secret-token',
    );
    await tester.tap(find.text('保存配置'));
    await tester.pumpAndSettle();

    final saved = await store.load();
    expect(saved.baseUrl, 'https://api.example.com');
    expect(saved.apiToken, 'test-secret-token');
    expect(find.text('test-secret-token'), findsNothing);
    final tokenField = tester.widget<TextField>(
      find.byKey(const Key('apiTokenField')),
    );
    expect(tokenField.obscureText, isTrue);
  });

  testWidgets('connection test uses draft input without saving it', (
    tester,
  ) async {
    final store = InMemorySettingsStore(AppSettings.initial());
    final testerClient = FakeConnectionTester();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          connectionTesterProvider.overrideWithValue(testerClient),
        ],
        child: const GeoCheckApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('服务连接'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('serverBaseUrlField')),
      'https://draft.example.com',
    );
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();

    expect(testerClient.testedUrl, 'https://draft.example.com');
    expect((await store.load()).baseUrl, isEmpty);
    expect(find.textContaining('0.1.0-test'), findsOneWidget);
  });
}
