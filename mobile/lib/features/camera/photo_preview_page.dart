import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocheck/core/network/api_client.dart';
import 'package:geocheck/core/state/load_state.dart';
import 'package:geocheck/core/theme/app_theme.dart';
import 'package:geocheck/core/widgets/common.dart';
import 'package:geocheck/features/camera/photo_draft_controller.dart';
import 'package:geocheck/features/camera/photo_saver.dart';
import 'package:geocheck/features/laboratory/experiment_models.dart';
import 'package:material_ui/material_ui.dart';

final class PhotoPreviewPage extends ConsumerStatefulWidget {
  const PhotoPreviewPage({super.key});

  @override
  ConsumerState<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

final class _PhotoPreviewPageState extends ConsumerState<PhotoPreviewPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(photoDraftControllerProvider.notifier).loadEligible(),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(photoDraftControllerProvider);
    if (draft == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('照片预览')),
        body: EmptyState('没有待处理的照片，请先拍摄。'),
      );
    }
    final linked = draft.selectedExperiment != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('照片预览'),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(photoDraftControllerProvider.notifier).clear();
              Navigator.of(context).pop();
            },
            child: const Text('重拍'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              draft.renderedJpeg,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: '带实验水印的照片成品',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              SourceLabel(
                linked ? '已关联实验' : '未关联实验',
                icon: linked ? Icons.link : Icons.link_off,
              ),
              const Spacer(),
              Text(
                linked ? '实验来源：模拟样本' : '只能保存到本地',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<String?>(
            key: const Key('experimentSelector'),
            initialValue: draft.selectedExperiment?.id,
            decoration: InputDecoration(
              labelText: '关联已评估实验',
              helperText: '上传后照片归属该实验；未关联不允许上传。',
              errorText: draft.eligible.status == LoadStatus.error
                  ? '实验列表加载失败，请重试'
                  : null,
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('不关联实验'),
              ),
              for (final experiment in draft.eligibleExperiments)
                DropdownMenuItem<String?>(
                  value: experiment.id,
                  child: Text(
                    '实验 #${experiment.id} · '
                    '${experiment.mode == ExperimentMode.synthetic ? '模拟样本' : '设备观测'}',
                  ),
                ),
            ],
            onChanged: draft.uploading || draft.receipt != null
                ? null
                : (value) => unawaited(_select(value)),
          ),
          const SizedBox(height: AppSpacing.lg),
          PrimaryButton(
            key: const Key('saveLocallyButton'),
            label: draft.saving ? '保存中…' : '保存本地',
            loading: draft.saving,
            onPressed: () => unawaited(_save()),
          ),
          const SizedBox(height: AppSpacing.md),
          PrimaryButton(
            label: draft.receipt != null
                ? '已上传'
                : draft.uploading
                ? '上传中…'
                : '关联并上传',
            loading: draft.uploading,
            onPressed: draft.canUpload ? () => unawaited(_upload()) : null,
          ),
          if (draft.localSaveCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Text('已保存 ${draft.localSaveCount} 次到本地相册'),
            ),
          if (draft.saveError != null)
            _Message(
              text: draft.saveError is PhotoSaveException
                  ? (draft.saveError! as PhotoSaveException).message
                  : '保存失败，请检查相册权限后重试',
            ),
          if (draft.uploadError != null)
            _Message(text: _uploadMessage(draft.uploadError!)),
          if (draft.receipt != null) ...[
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader('服务端完整性校验'),
            const SizedBox(height: AppSpacing.sm),
            SelectableText(
              'SHA-256\n${draft.receipt!.sha256}',
              style: const TextStyle(fontFamily: 'monospace'),
            ),
            const SizedBox(height: AppSpacing.sm),
            const Text('哈希由服务端对收到的字节计算，只用于完整性检查，不证明拍摄地点或时间。'),
          ],
        ],
      ),
    );
  }

  Future<void> _select(String? id) async {
    try {
      await ref
          .read(photoDraftControllerProvider.notifier)
          .selectExperiment(id);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_uploadMessage(error))));
      }
    }
  }

  Future<void> _save() async {
    final ok = await ref.read(photoDraftControllerProvider.notifier).save();
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('照片已保存到相册')));
    }
  }

  Future<void> _upload() async {
    final ok = await ref.read(photoDraftControllerProvider.notifier).upload();
    if (!mounted || ok) return;
    final error = ref.read(photoDraftControllerProvider)?.uploadError;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${_uploadMessage(error)} 重试会沿用同一幂等键。')),
    );
  }
}

final class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Semantics(
        liveRegion: true,
        child: Text(text, style: TextStyle(color: context.palette.error)),
      ),
    );
  }
}

String _uploadMessage(Object? error) {
  if (error == null) return '上传失败，请稍后重试。';
  if (error is PhotoDraftException) return error.message;
  if (error is ApiException) {
    if (error.code == 'timeout') {
      return '上传超时，结果可能已写入服务端。';
    }
    if (error.code == 'photo_exists') return '该实验已有一张照片。';
    if (error.code == 'invalid_state') return '该实验仍需先完成评估。';
    return error.message;
  }
  return '上传失败，请稍后重试。';
}
