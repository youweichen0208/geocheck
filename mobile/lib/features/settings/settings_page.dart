import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/features/settings/settings_controller.dart';
import 'package:geocheck/features/settings/settings_store.dart';
import 'package:go_router/go_router.dart';

final class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider).value;
    if (settings == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        children: [
          const _SectionTitle(title: '服务'),
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: const Text('服务连接'),
            subtitle: const Text('HTTPS API 地址与凭证'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/settings/server'),
          ),
          const _SectionTitle(title: '外观'),
          RadioGroup<AppThemeMode>(
            groupValue: settings.themeMode,
            onChanged: (value) {
              if (value == null) return;
              unawaited(_selectTheme(context, ref, settings, value));
            },
            child: Column(
              children: [
                for (final option in AppThemeMode.values)
                  RadioListTile<AppThemeMode>(
                    title: Text(switch (option) {
                      AppThemeMode.system => '跟随系统',
                      AppThemeMode.light => '浅色',
                      AppThemeMode.dark => '深色',
                    }),
                    value: option,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _selectTheme(
    BuildContext context,
    WidgetRef ref,
    AppSettings settings,
    AppThemeMode value,
  ) async {
    try {
      await ref
          .read(settingsControllerProvider.notifier)
          .saveSettings(settings.copyWith(themeMode: value));
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('外观设置保存失败，请重试')));
      }
    }
  }
}

final class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: context.palette.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
