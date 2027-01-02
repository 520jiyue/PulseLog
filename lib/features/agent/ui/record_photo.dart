import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import '../models/agent_models.dart';
import '../services/agent_controller.dart';
import '../services/ai_provider_client.dart';
import '../services/photo_recognition.dart';
import 'ai_settings_screen.dart';

final pickRecordImageProvider = Provider<Future<RecordImage?> Function(ImageSource)>(
  (ref) => (source) async {
    final file = await ImagePicker().pickImage(
      source: source,
      maxHeight: 1600,
      maxWidth: 1600,
      imageQuality: 88,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    if (await file.length() > 8 * 1024 * 1024) {
      throw const AiProviderException('图片太大，请选择 8 MB 以内的图片');
    }
    return RecordImage.fromBytes(await file.readAsBytes());
  },
);

typedef PhotoSelection = ({MealPhotoResult result, RecordImage? mealImage});

class RecordPhotoBar extends ConsumerStatefulWidget {
  const RecordPhotoBar({super.key, required this.onApply, this.openCamera = false});
  final bool openCamera;
  final ValueChanged<PhotoSelection> onApply;
  @override
  ConsumerState<RecordPhotoBar> createState() => _RecordPhotoBarState();
}

class _RecordPhotoBarState extends ConsumerState<RecordPhotoBar> {
  bool picking = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.openCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) pick(ImageSource.camera);
      });
    }
  }

  Future<void> pick(ImageSource source) async {
    if (picking || ref.read(maintenanceProvider)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      picking = true;
      error = null;
    });
    try {
      final image = await ref.read(pickRecordImageProvider)(source);
      if (!mounted || image == null || ref.read(maintenanceProvider)) return;
      final selection = await showPulseSheet<PhotoSelection>(
        context: context,
        builder: (_) => _PhotoReview(image: image),
      );
      if (mounted && selection != null && !ref.read(maintenanceProvider)) widget.onApply(selection);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AiProviderException
              ? e.message
              : source == ImageSource.camera
              ? '无法拍照，请检查相机权限或从相册选择'
              : '无法读取图片，请重新选择',
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    final color = dark ? PulseColors.diet : PulseColors.dietHeroStart;
    Widget action(ImageSource source, IconData icon, String label) => TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      onPressed: picking ? null : () => pick(source),
      icon: Icon(icon, size: 21),
      label: Text(label),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: color.withValues(alpha: dark ? .14 : .085),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: action(ImageSource.camera, Icons.add_a_photo_rounded, '拍照识别'),
              ),
              Container(width: 1, height: 22, color: color.withValues(alpha: .25)),
              Expanded(
                flex: 2,
                child: action(ImageSource.gallery, Icons.photo_library_outlined, '相册'),
              ),
            ],
          ),
        ),
        if (error != null)
          Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }
}

class _PhotoReview extends ConsumerStatefulWidget {
  const _PhotoReview({required this.image});
  final RecordImage image;
  @override
  ConsumerState<_PhotoReview> createState() => _PhotoReviewState();
}

class _PhotoReviewState extends ConsumerState<_PhotoReview> {
  bool loading = false;
  String? error;
  MealPhotoResult? result;
  bool keepPhoto = false;

  Future<void> analyze(AiConfig config) async {
    if (loading || ref.read(maintenanceProvider)) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final parsed = await PhotoRecognition.analyze(
        image: widget.image,
        config: config,
        client: ref.read(aiProviderClientProvider),
      );
      if (!mounted) return;
      setState(() {
        result = parsed;
        keepPhoto = config.saveMealPhotos;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AiProviderException && e.message.startsWith('没认出')
              ? e.message
              : '识别失败，请检查网络和模型是否支持图片',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(aiConfigFutureProvider);
    final cfg = settings.value;
    final ready =
        cfg != null && cfg.isConfigured && cfg.provider == AiProviderKind.openaiCompatible;
    final parsed = result;
    const accent = PulseColors.dietHeroStart;
    final color = PulseColors.isDark(context) ? PulseColors.diet : accent;
    final theme = Theme.of(context);
    final info = theme.textTheme.bodySmall?.copyWith(
      color: PulseColors.mutedOf(context),
      height: 1.45,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '识别餐食',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: '取消识别',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: MediaQuery.sizeOf(context).height * (parsed == null ? .31 : .22),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Image.memory(
              widget.image.bytes,
              fit: BoxFit.contain,
              cacheWidth: 960,
              errorBuilder: (_, _, _) => const Center(child: Text('图片预览失败，请重新选择')),
            ),
          ),
          const SizedBox(height: 14),
          if (parsed == null) ...[
            if (ready) ...[
              Text(
                cfg.modelName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '开始后仅将这张图发往 ${Uri.tryParse(cfg.baseUrl)?.host} 识别。'
                '${cfg.saveMealPhotos ? '保存饮食时加密留存照片。' : '照片仅用于本次识别。'}',
                style: info,
              ),
            ] else if (!settings.isLoading)
              Text('先选择能看图的模型，配置后可继续识别。', style: info),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: TextStyle(color: theme.colorScheme.error)),
              ),
          ] else ...[
            Text(
              parsed.title,
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (parsed.details.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 5,
                  children: [
                    for (final value in parsed.details)
                      Text(value, style: theme.textTheme.labelLarge?.copyWith(color: color)),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text('营养为估算值。填入将替换菜名和营养数据，餐次与日期不变。', style: info),
          ],
          const SizedBox(height: 16),
          if (loading || settings.isLoading) LinearProgressIndicator(color: accent),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size(0, 50)),
            onPressed: loading || settings.isLoading
                ? null
                : () {
                    if (parsed != null) {
                      Navigator.pop<PhotoSelection>(context, (
                        result: parsed,
                        mealImage: keepPhoto ? widget.image : null,
                      ));
                    } else if (ready) {
                      analyze(cfg);
                    } else {
                      Navigator.of(context)
                          .push(PulsePageRoute<void>(builder: (_) => const AiSettingsScreen()));
                    }
                  },
            icon: Icon(
              parsed != null
                  ? Icons.check_rounded
                  : ready
                  ? Icons.auto_awesome_rounded
                  : Icons.tune_rounded,
              size: 19,
            ),
            label: Text(
              parsed != null
                  ? '填入表单'
                  : loading
                  ? '识别中…'
                  : !ready
                  ? '去配置 AI'
                  : error != null
                  ? '重新识别'
                  : '开始识别',
            ),
          ),
        ],
      ),
    );
  }
}
