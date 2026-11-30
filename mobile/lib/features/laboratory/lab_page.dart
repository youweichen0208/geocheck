import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/core/widgets/common.dart';
import 'package:geocheck/features/laboratory/lab_controller.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final class LabPage extends ConsumerStatefulWidget {
  const LabPage({super.key});

  @override
  ConsumerState<LabPage> createState() => _LabPageState();
}

final class _LabPageState extends ConsumerState<LabPage> {
  final _latitude = TextEditingController(text: '30.274100');
  final _longitude = TextEditingController(text: '120.155100');
  final _accuracy = TextEditingController(text: '20');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(labControllerProvider.notifier).loadFixtures());
      }
    });
  }

  @override
  void dispose() {
    _latitude.dispose();
    _longitude.dispose();
    _accuracy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(labControllerProvider);
    final fixtures = state.fixtures.data ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('实验室')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text('独立位置与网络分析', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.md),
          Card(
            color: context.palette.surfaceMuted,
            child: const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Row(
                children: [
                  Icon(Icons.info_outline),
                  SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text('测试样本，仅作用于本应用')),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader('定位样本'),
          const SizedBox(height: AppSpacing.sm),
          ObservationCard(
            child: Column(
              children: [
                TextField(
                  key: const Key('latitudeField'),
                  controller: _latitude,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: InputDecoration(
                    labelText: '纬度',
                    errorText: state.fieldErrors['latitude'],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  key: const Key('longitudeField'),
                  controller: _longitude,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: InputDecoration(
                    labelText: '经度',
                    errorText: state.fieldErrors['longitude'],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  key: const Key('accuracyField'),
                  controller: _accuracy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: '精度 (m)',
                    errorText: state.fieldErrors['accuracy'],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: SourceLabel('模拟样本'),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader('网络样本'),
          const SizedBox(height: AppSpacing.sm),
          ObservationCard(
            child: switch (state.fixtures.status) {
              LoadStatus.loading => const Center(
                child: CircularProgressIndicator(),
              ),
              LoadStatus.error when state.fixtures.data == null => ErrorState(
                '网络样本加载失败',
                onRetry: () => unawaited(
                  ref.read(labControllerProvider.notifier).loadFixtures(),
                ),
              ),
              LoadStatus.empty => const EmptyState('暂无可用网络样本'),
              _ => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: '网络样本',
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: state.selectedFixtureId,
                      hint: const Text('请选择网络样本'),
                      items: [
                        for (final fixture in fixtures)
                          DropdownMenuItem(
                            value: fixture.id,
                            child: Text(
                              '${fixture.label}\n${fixture.ip} · 测试地址',
                              overflow: TextOverflow.visible,
                            ),
                          ),
                      ],
                      onChanged: state.submitting
                          ? null
                          : (value) {
                              if (value != null) {
                                ref
                                    .read(labControllerProvider.notifier)
                                    .selectFixture(value);
                              }
                            },
                    ),
                  ),
                  if (state.fieldErrors['fixture'] != null)
                    Text(
                      state.fieldErrors['fixture']!,
                      style: TextStyle(color: context.palette.error),
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  const SourceLabel(
                    '服务端样本 · 不改变真实出口 IP',
                    icon: Icons.cloud_outlined,
                  ),
                ],
              ),
            },
          ),
          if (state.submissionError != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              _submissionMessage(state.submissionError!),
              style: TextStyle(color: context.palette.error),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          PrimaryButton(
            label: '运行实验',
            loading: state.submitting,
            onPressed: () => unawaited(_submit()),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    final detail = await ref
        .read(labControllerProvider.notifier)
        .submit(
          latitude: _latitude.text,
          longitude: _longitude.text,
          accuracy: _accuracy.text,
        );
    if (detail != null && mounted) {
      await context.push('/lab/result/${detail.id}');
    }
  }
}

String _submissionMessage(Object error) {
  if (error is ApiException && error.code == 'timeout') {
    return '请求超时，结果可能已创建；重试将使用同一幂等键。';
  }
  return '实验运行失败，输入已保留，请重试。';
}
