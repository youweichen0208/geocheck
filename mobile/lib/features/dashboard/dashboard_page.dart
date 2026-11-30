import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/core/utils/date_format.dart';
import 'package:geocheck/core/widgets/common.dart';
import 'package:geocheck/features/dashboard/dashboard_controller.dart';
import 'package:geocheck/features/dashboard/device_location_provider.dart';
import 'package:geocheck/features/dashboard/network_connectivity.dart';
import 'package:geocheck/features/dashboard/observation_models.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(dashboardControllerProvider);
    final networkType = ref.watch(networkTypeProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('GeoCheck'),
        actions: [
          IconButton(
            tooltip: '设置',
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text('位置与网络观测', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: AppSpacing.lg),
          _ConnectionIndicator(state: state),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader('GPS 定位'),
          const SizedBox(height: AppSpacing.sm),
          ObservationCard(child: _LocationContent(state.location)),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader('网络信息'),
          const SizedBox(height: AppSpacing.sm),
          ObservationCard(
            child: _NetworkContent(
              state.network,
              networkType ?? DeviceNetworkType.unknown,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          PrimaryButton(
            label: '重新检测',
            loading: state.isRefreshing,
            onPressed: () => unawaited(_refresh(ref)),
          ),
        ],
      ),
    );
  }

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(networkTypeProvider);
    await ref.read(dashboardControllerProvider.notifier).refresh();
  }
}

final class _ConnectionIndicator extends StatelessWidget {
  const _ConnectionIndicator({required this.state});

  final DashboardState state;

  @override
  Widget build(BuildContext context) {
    final connected = state.isConnected;
    final checking = state.isRefreshing && !connected;
    final label = checking
        ? '正在检测服务'
        : connected
        ? '服务已连接'
        : state.health.status == LoadStatus.error
        ? '服务连接失败'
        : '服务尚未检测';
    final latest = state.network.data?.capturedAt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            Icon(
              connected ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
              color: connected
                  ? context.palette.primary
                  : context.palette.textSecondary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (latest != null)
                    Text('最近观测 ${formatTime(latest)}')
                  else
                    const Text('GPS 与网络结果互不影响'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _LocationContent extends StatelessWidget {
  const _LocationContent(this.state);

  final LoadState<DeviceLocationObservation> state;

  @override
  Widget build(BuildContext context) {
    final value = state.data;
    if (value == null) {
      if (state.status == LoadStatus.loading) {
        return const Center(child: CircularProgressIndicator());
      }
      return ErrorState(
        state.error == null ? '尚未发起定位' : _errorMessage(state.error!),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SourceLabel('设备观测', icon: Icons.my_location),
        const SizedBox(height: AppSpacing.md),
        const MetricRow('经纬度', '已隐藏'),
        MetricRow('定位精度', '±${value.accuracyMeters.toStringAsFixed(0)} m'),
        MetricRow('采集时间', formatDateTime(value.capturedAt)),
        if (state.isStale) const Text('旧结果 · 请重新检测'),
      ],
    );
  }
}

final class _NetworkContent extends StatelessWidget {
  const _NetworkContent(this.state, this.networkType);

  final LoadState<NetworkObservation> state;
  final DeviceNetworkType networkType;

  @override
  Widget build(BuildContext context) {
    final value = state.data;
    if (value == null) {
      if (state.status == LoadStatus.loading) {
        return const Center(child: CircularProgressIndicator());
      }
      return ErrorState(
        state.error == null ? '尚未发起网络观测' : _errorMessage(state.error!),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value.observedIpMasked ?? '未获取到 IP',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontFamily: 'monospace'),
        ),
        Text(
          value.resolved
              ? [
                  value.estimate.country,
                  value.estimate.city,
                ].whereType<String>().join(' · ')
              : '地理位置未知',
        ),
        const SizedBox(height: AppSpacing.md),
        MetricRow('网络类型', networkTypeLabel(networkType)),
        const MetricRow('来源', '服务端观测'),
        if (value.previewOnly) const Text('仅预览 · 未保存'),
        if (state.isStale) const Text('旧结果 · 请重新检测'),
      ],
    );
  }
}

String _errorMessage(Object error) {
  if (error is LocationReadException) return error.message;
  return '请求失败，请检查服务连接后重试';
}
