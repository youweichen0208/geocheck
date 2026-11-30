import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/widgets/common.dart';
import 'package:geocheck/features/history/history_controller.dart';
import 'package:geocheck/features/report/report_page.dart';
import 'package:material_ui/material_ui.dart';

final class HistoryDetailPage extends ConsumerWidget {
  const HistoryDetailPage({required this.experimentId, super.key});

  final String experimentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(experimentDetailProvider(experimentId));
    return Scaffold(
      appBar: AppBar(
        title: const Text('记录详情'),
        actions: [
          IconButton(
            tooltip: '删除记录',
            onPressed: () => _confirmDelete(context, ref),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: ErrorState(
            '记录详情加载失败',
            onRetry: () =>
                ref.invalidate(experimentDetailProvider(experimentId)),
          ),
        ),
        data: (value) => ReportView(detail: value),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除实验记录？'),
        content: const Text('将删除服务端记录及关联图片。本地已保存的照片不会被删除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final deleted = await ref
        .read(historyControllerProvider.notifier)
        .delete(experimentId);
    if (!context.mounted) return;
    if (deleted) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('删除失败，记录仍保留，请重试')));
    }
  }
}
