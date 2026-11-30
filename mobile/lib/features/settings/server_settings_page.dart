import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/features/dashboard/connection_tester.dart';
import 'package:geocheck/features/settings/settings_controller.dart';

final class ServerSettingsPage extends ConsumerStatefulWidget {
  const ServerSettingsPage({super.key});

  @override
  ConsumerState<ServerSettingsPage> createState() => _ServerSettingsPageState();
}

final class _ServerSettingsPageState extends ConsumerState<ServerSettingsPage> {
  late final TextEditingController _urlController;
  final _tokenController = TextEditingController();
  bool _saving = false;
  bool _testing = false;
  String? _error;
  String? _connectionSummary;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ref.read(settingsControllerProvider).value?.baseUrl ?? '',
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('服务连接')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text(
            '服务端仅用于位置与网络实验。保存配置不会上传已有记录。',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.xl),
          TextField(
            key: const Key('serverBaseUrlField'),
            controller: _urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'API 地址',
              hintText: 'https://api.example.com',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            key: const Key('apiTokenField'),
            controller: _tokenController,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'API Token',
              helperText: settings?.hasApiToken ?? false
                  ? '凭证已保存；留空表示不修改'
                  : '凭证将保存到系统安全存储',
            ),
          ),
          if (_connectionSummary != null) ...[
            const SizedBox(height: AppSpacing.md),
            Semantics(
              liveRegion: true,
              child: Text(
                _connectionSummary!,
                style: TextStyle(color: context.palette.primary),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(color: context.palette.error),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          OutlinedButton.icon(
            onPressed: _saving || _testing ? null : () => unawaited(_test()),
            icon: const Icon(Icons.network_check),
            label: Text(_testing ? '测试中…' : '测试连接'),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: _saving || _testing ? null : () => unawaited(_save()),
            child: Text(_saving ? '保存中…' : '保存配置'),
          ),
        ],
      ),
    );
  }

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _error = null;
      _connectionSummary = null;
    });
    try {
      final health = await ref
          .read(connectionTesterProvider)
          .test(
            _urlController.text,
            newToken: _tokenController.text.isEmpty
                ? null
                : _tokenController.text,
          );
      if (mounted) {
        setState(() {
          _connectionSummary = health.isHealthy
              ? '连接成功 · 服务端 ${health.version}'
              : '服务已响应，但状态异常 · ${health.version}';
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
      _connectionSummary = null;
    });
    try {
      await ref
          .read(settingsControllerProvider.notifier)
          .saveConnection(
            _urlController.text,
            newToken: _tokenController.text.isEmpty
                ? null
                : _tokenController.text,
          );
      _tokenController.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('服务配置已保存')));
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
