import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/core/utils/date_format.dart';
import 'package:geocheck/core/widgets/common.dart';
import 'package:geocheck/features/history/history_controller.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/report/report_page.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

final class _HistoryPageState extends ConsumerState<HistoryPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(historyControllerProvider.notifier).refresh());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(historyControllerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('历史记录')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _modeChip(context, ref, '全部', HistoryModeFilter.all),
                _modeChip(context, ref, '设备实验', HistoryModeFilter.observed),
                _modeChip(context, ref, '模拟实验', HistoryModeFilter.synthetic),
                DropdownButton<HistoryResultFilter>(
                  value: state.resultFilter,
                  items: const [
                    DropdownMenuItem(
                      value: HistoryResultFilter.all,
                      child: Text('全部结果'),
                    ),
                    DropdownMenuItem(
                      value: HistoryResultFilter.compatible,
                      child: Text('范围相容'),
                    ),
                    DropdownMenuItem(
                      value: HistoryResultFilter.different,
                      child: Text('位置差异'),
                    ),
                    DropdownMenuItem(
                      value: HistoryResultFilter.unknown,
                      child: Text('证据不足'),
                    ),
                    DropdownMenuItem(
                      value: HistoryResultFilter.unevaluated,
                      child: Text('未评估'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      ref
                          .read(historyControllerProvider.notifier)
                          .setResultFilter(value);
                    }
                  },
                ),
              ],
            ),
          ),
          Expanded(child: _RecordList(state: state)),
        ],
      ),
    );
  }

  ChoiceChip _modeChip(
    BuildContext context,
    WidgetRef ref,
    String label,
    HistoryModeFilter value,
  ) {
    final selected = ref.watch(historyControllerProvider).modeFilter == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onSelected: (_) {
        ref.read(historyControllerProvider.notifier).setModeFilter(value);
      },
    );
  }
}

final class _RecordList extends ConsumerWidget {
  const _RecordList({required this.state});

  final HistoryState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = state.filteredRecords;
    return RefreshIndicator(
      onRefresh: () => ref.read(historyControllerProvider.notifier).refresh(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          if (state.records.status == LoadStatus.loading &&
              state.records.data == null)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (state.records.status == LoadStatus.error && records.isEmpty)
            ErrorState(
              '记录加载失败',
              onRetry: () => unawaited(
                ref.read(historyControllerProvider.notifier).refresh(),
              ),
            )
          else if (records.isEmpty)
            const EmptyState('没有符合筛选条件的实验记录')
          else
            ..._grouped(records),
          if (state.records.isStale)
            const Text('显示的是旧记录 · 下拉刷新', textAlign: TextAlign.center),
        ],
      ),
    );
  }

  List<Widget> _grouped(List<ExperimentSummary> records) {
    final widgets = <Widget>[];
    String? group;
    for (final record in records) {
      final nextGroup = formatDateGroup(record.createdAt, DateTime.now());
      if (nextGroup != group) {
        group = nextGroup;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpacing.md,
              bottom: AppSpacing.sm,
            ),
            child: Text(
              group,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        );
      }
      widgets.add(_HistoryEntry(record: record));
      widgets.add(const SizedBox(height: AppSpacing.sm));
    }
    return widgets;
  }
}

final class _HistoryEntry extends StatelessWidget {
  const _HistoryEntry({required this.record});

  final ExperimentSummary record;

  @override
  Widget build(BuildContext context) {
    final synthetic = record.mode == ExperimentMode.synthetic;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/history/${record.id}'),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      synthetic ? '位置一致性实验' : '设备位置实验',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              Text(
                '#${record.id}',
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                children: [
                  Text(synthetic ? '模拟样本' : '设备观测'),
                  Text(
                    record.result == null ? '未评估' : resultLabel(record.result!),
                  ),
                  Text(formatTime(record.createdAt)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
