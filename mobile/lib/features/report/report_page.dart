import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/core/utils/date_format.dart';
import 'package:geocheck/core/widgets/common.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:geocheck/features/laboratory/experiment_repository.dart';
import 'package:geocheck/features/settings/settings_controller.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final experimentDetailProvider = FutureProvider.autoDispose
    .family<ExperimentDetail, String>((ref, id) {
      return ref.watch(experimentRepositoryProvider).detail(id);
    });

final class ReportPage extends ConsumerWidget {
  const ReportPage({required this.experimentId, super.key});

  final String experimentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(experimentDetailProvider(experimentId));
    return Scaffold(
      appBar: AppBar(title: const Text('实验结果')),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: ErrorState(
            '实验详情加载失败',
            onRetry: () =>
                ref.invalidate(experimentDetailProvider(experimentId)),
          ),
        ),
        data: (value) => ReportView(detail: value, showActions: true),
      ),
    );
  }
}

final class ReportView extends ConsumerWidget {
  const ReportView({required this.detail, super.key, this.showActions = false});

  final ExperimentDetail detail;
  final bool showActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider).value;
    final evaluation = detail.evaluation;
    final result = evaluation?.result ?? ExperimentResult.unknown;
    final synthetic = detail.mode == ExperimentMode.synthetic;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        Text(
          '#${detail.id}',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontFamily: 'monospace'),
        ),
        const SizedBox(height: AppSpacing.md),
        Card(
          color: context.palette.surfaceMuted,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(_resultIcon(result)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        resultLabel(result),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(synthetic ? '模拟数据 · 不代表实际位置' : '设备观测 · 不代表出勤证明'),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        RelationDiagram(result: result),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader('证据详情'),
        const SizedBox(height: AppSpacing.sm),
        ObservationCard(
          child: Column(
            children: [
              MetricRow('GPS 样本', detail.location == null ? '未获取' : '已获取'),
              MetricRow('IP 地理样本', detail.network == null ? '未获取' : '已获取'),
              MetricRow(
                '估计误差范围',
                detail.network?.radiusKm == null
                    ? '未知'
                    : '${detail.network!.radiusKm} km',
              ),
              MetricRow('数据来源', synthetic ? '模拟样本' : '设备观测'),
              if (detail.location != null)
                MetricRow(
                  '实验坐标',
                  settings?.showSensitiveCoordinates ?? false
                      ? '${detail.location!.latitude.toStringAsFixed(6)}, '
                            '${detail.location!.longitude.toStringAsFixed(6)}'
                      : '已隐藏',
                  monospace: true,
                ),
              if (detail.network != null)
                MetricRow('脱敏 IP', detail.network!.maskedIp, monospace: true),
              if (evaluation?.distanceKm != null)
                MetricRow(
                  '估计距离',
                  '${evaluation!.distanceKm!.toStringAsFixed(3)} km',
                ),
              if (evaluation != null)
                MetricRow('规则版本', evaluation.ruleVersion, monospace: true),
              MetricRow('创建时间', formatDateTime(detail.createdAt)),
            ],
          ),
        ),
        if (evaluation != null && evaluation.reasons.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader('结果说明'),
          const SizedBox(height: AppSpacing.sm),
          Text(evaluation.reasons.map(reasonLabel).join('\n')),
        ],
        const SizedBox(height: AppSpacing.lg),
        const Text('IP 地理位置存在误差，估计半径不是严格边界。此结果不能作为真实位置、出勤或设备真实性的证明。'),
        if (detail.photo != null) ...[
          const SizedBox(height: AppSpacing.lg),
          const SectionHeader('照片完整性'),
          const SizedBox(height: AppSpacing.sm),
          SelectableText(
            'SHA-256\n${detail.photo!.sha256}',
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        ],
        if (showActions) ...[
          const SizedBox(height: AppSpacing.xl),
          OutlinedButton(
            onPressed: () => context.go('/history'),
            child: const Text('查看记录'),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: () => context.go('/lab'),
            child: const Text('返回实验室'),
          ),
        ],
      ],
    );
  }
}

String resultLabel(ExperimentResult result) => switch (result) {
  ExperimentResult.compatible => '范围相容',
  ExperimentResult.different => '位置差异',
  ExperimentResult.unknown => '证据不足',
};

IconData _resultIcon(ExperimentResult result) => switch (result) {
  ExperimentResult.compatible => Icons.join_inner,
  ExperimentResult.different => Icons.compare_arrows,
  ExperimentResult.unknown => Icons.help_outline,
};

String reasonLabel(String reason) => switch (reason) {
  'no_location' => '• 没有可用的位置样本',
  'no_network' => '• 没有可用的网络样本',
  'geoip_unresolved' => '• IP 地理位置无法解析',
  'geoip_no_radius' => '• 缺少 GeoIP 估计半径',
  'gps_low_quality' => '• GPS 精度不足以进行分析',
  'within_tolerance_band' => '• 超出范围但仍在规则容差带内',
  'distance_over_threshold' => '• 距离超出规则阈值',
  'radius_not_boundary' => '• GeoIP 半径是估计范围，不是边界',
  _ => '• 其他规则说明（$reason）',
};

final class RelationDiagram extends StatelessWidget {
  const RelationDiagram({required this.result, super.key});

  final ExperimentResult result;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${resultLabel(result)}，位置关系示意图，非地图',
      child: SizedBox(
        height: 180,
        child: CustomPaint(
          painter: _RelationPainter(result, context.palette),
          child: const Center(
            child: Padding(
              padding: EdgeInsets.only(top: 132),
              child: Text('位置关系示意图 · 非地图'),
            ),
          ),
        ),
      ),
    );
  }
}

final class _RelationPainter extends CustomPainter {
  const _RelationPainter(this.result, this.palette);

  final ExperimentResult result;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final geoPaint = Paint()
      ..color = palette.primary.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;
    final gpsPaint = Paint()
      ..color = palette.warning.withValues(alpha: 0.24)
      ..style = PaintingStyle.fill;
    final radius = size.height * 0.34;
    final separation = switch (result) {
      ExperimentResult.compatible => radius * 0.7,
      ExperimentResult.different => radius * 2.4,
      ExperimentResult.unknown => radius * 1.5,
    };
    final geoCenter = Offset(
      size.width / 2 - separation / 2,
      size.height * 0.42,
    );
    final gpsCenter = Offset(
      size.width / 2 + separation / 2,
      size.height * 0.42,
    );
    canvas.drawCircle(geoCenter, radius, geoPaint);
    if (result != ExperimentResult.unknown) {
      canvas.drawCircle(gpsCenter, radius * 0.45, gpsPaint);
    }
    canvas.drawCircle(geoCenter, 4, Paint()..color = palette.primary);
    if (result != ExperimentResult.unknown) {
      canvas.drawCircle(gpsCenter, 4, Paint()..color = palette.warning);
    }
  }

  @override
  bool shouldRepaint(_RelationPainter oldDelegate) =>
      oldDelegate.result != result;
}
