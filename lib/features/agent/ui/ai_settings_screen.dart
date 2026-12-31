import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import '../models/agent_models.dart';
import '../services/agent_controller.dart';
import '../services/ai_config_store.dart';
import '../services/ai_provider_client.dart';

/// BYOK AI 助手配置页（API Key 仅存入系统密钥库，绝不写入数据库或备份）。
class AiSettingsScreen extends ConsumerStatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  ConsumerState<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends ConsumerState<AiSettingsScreen> {
  final _baseUrlCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();

  AiProviderKind _provider = AiProviderKind.openaiCompatible;
  bool _saveMealPhotos = true;
  bool _shareDailySummary = true;
  bool _obscureKey = true;
  bool _loaded = false;
  bool _busy = false;
  String? _testMessage;
  String? _presetHint;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final store = ref.read(aiConfigStoreProvider);
    if (store == null) return;
    final cfg = await store.load();
    if (!mounted) return;
    setState(() {
      _provider = cfg.provider;
      _baseUrlCtrl.text = cfg.baseUrl;
      _modelCtrl.text = cfg.modelName;
      _keyCtrl.text = cfg.apiKey;
      _saveMealPhotos = cfg.saveMealPhotos;
      _shareDailySummary = cfg.shareDailySummary;
      _loaded = true;
    });
  }

  AiConfig _currentDraft() => AiConfig(
    provider: _provider,
    baseUrl: _baseUrlCtrl.text.trim(),
    modelName: _modelCtrl.text.trim(),
    apiKey: _keyCtrl.text.trim(),
    saveMealPhotos: _saveMealPhotos,
    shareDailySummary: _shareDailySummary,
  );

  void _applyPreset(AiPreset preset) {
    setState(() {
      if (AiConfigStore.endpoint(_baseUrlCtrl.text) != AiConfigStore.endpoint(preset.baseUrl) ||
          _provider != AiProviderKind.openaiCompatible) {
        _keyCtrl.clear();
      }
      _provider = AiProviderKind.openaiCompatible;
      _baseUrlCtrl.text = preset.baseUrl;
      _modelCtrl.text = preset.modelName;
      _presetHint = preset.hint;
      _testMessage = null;
    });
  }

  Future<void> _save({bool showToast = true}) async {
    final store = ref.read(aiConfigStoreProvider);
    if (store == null) return;
    final draft = _currentDraft();
    final err = AiConfigStore.validateBaseUrl(draft.baseUrl);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }
    setState(() => _busy = true);
    try {
      final previous = await store.load();
      await store.save(draft);
      if (!mounted) return;
      if (AiConfigStore.binding(previous.provider, previous.baseUrl) !=
          AiConfigStore.binding(draft.provider, draft.baseUrl)) {
        ref.invalidate(agentControllerProvider);
      }
      ref.invalidate(aiConfigFutureProvider);
      if (mounted && showToast) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('AI 配置已保存（API Key 仅存于系统密钥库）'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testConnection() async {
    final draft = _currentDraft();
    final urlErr = AiConfigStore.validateBaseUrl(draft.baseUrl);
    if (urlErr != null) {
      setState(() {
        _testOk = false;
        _testMessage = urlErr;
      });
      return;
    }
    setState(() {
      _busy = true;
      _testMessage = null;
    });
    try {
      final client = draft.provider == AiProviderKind.geminiNative
          ? GeminiNativeAdapter()
          : ref.read(aiProviderClientProvider);
      final reply = await client.testConnection(draft);
      if (!mounted) return;
      setState(() {
        _testOk = true;
        _testMessage = '连接成功：$reply';
      });
      await _save(showToast: false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testOk = false;
        _testMessage = e.toString();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final configured = _currentDraft().isConfigured;

    return Scaffold(
      appBar: AppBar(title: const Text('AI 助手设置')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
              children: [
                GradientHeroCard(
                  badgeIcon: Icons.auto_awesome_rounded,
                  badgeLabel: '自备密钥 · 直连模型',
                  startColor: PulseColors.sleepHeroStart,
                  endColor: PulseColors.waterHeroEnd,
                  headline: Text(
                    configured ? _modelCtrl.text.trim() : '尚未配置 AI 模型',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  subtitle: '密钥仅保存在本机系统安全库，不进数据库与备份文件',
                ),
                const SizedBox(height: 22),

                const SectionTitle(title: '常用一键预设'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in kAiPresets)
                      ActionChip(label: Text(preset.label), onPressed: () => _applyPreset(preset)),
                  ],
                ),
                if (_presetHint != null) ...[
                  const SizedBox(height: 10),
                  PulseNoticeBanner(
                    icon: Icons.info_outline_rounded,
                    tone: PulseNoticeTone.info,
                    message: _presetHint!,
                  ),
                ],
                const SizedBox(height: 20),

                const SectionTitle(title: '接口配置'),
                BentoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PillSegmentBar<AiProviderKind>(
                        items: const [
                          (AiProviderKind.openaiCompatible, 'OpenAI 兼容'),
                          (AiProviderKind.geminiNative, 'Gemini 原生'),
                        ],
                        selected: _provider,
                        onSelected: (v) => setState(() {
                          if (_provider != v) _keyCtrl.clear();
                          _provider = v;
                          _testMessage = null;
                        }),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _baseUrlCtrl,
                        onChanged: (_) => _keyCtrl.clear(),
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          labelText: 'Base URL',
                          hintText: 'https://api.openai.com/v1',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _modelCtrl,
                        decoration: const InputDecoration(
                          labelText: '模型名称（建议选支持识图的模型）',
                          hintText: '如 gemini-2.5-flash / gpt-4o-mini / qwen-vl-plus',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _keyCtrl,
                        obscureText: _obscureKey,
                        decoration: InputDecoration(
                          labelText: 'API Key（本地 Ollama 可留空）',
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: Icon(
                                  _obscureKey
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 20,
                                ),
                                onPressed: () => setState(() => _obscureKey = !_obscureKey),
                              ),
                              if (_keyCtrl.text.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 19),
                                  onPressed: () => setState(() => _keyCtrl.clear()),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_testMessage != null) ...[
                        const SizedBox(height: 12),
                        PulseNoticeBanner(
                          icon: _testOk
                              ? Icons.check_circle_outline_rounded
                              : Icons.error_outline_rounded,
                          tone: _testOk ? PulseNoticeTone.info : PulseNoticeTone.error,
                          message: _testMessage!,
                        ),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _busy ? null : _testConnection,
                              child: const Text('测试连接'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: _busy ? null : _save,
                              child: const Text('保存配置'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                const SectionTitle(title: '隐私边界'),
                GroupedListCard(
                  dividerIndent: 62,
                  children: [
                    SwitchListTile(
                      secondary: const SolidIconBadge(
                        icon: Icons.photo_library_rounded,
                        startColor: PulseColors.diet,
                        endColor: PulseColors.dietWarm,
                      ),
                      title: const Text('餐食照片加密保存至本机'),
                      subtitle: const Text('关闭后仅用于当次分析，不占本机空间'),
                      value: _saveMealPhotos,
                      onChanged: (v) async {
                        setState(() => _saveMealPhotos = v);
                        await _save(showToast: false);
                      },
                    ),
                    SwitchListTile(
                      secondary: const SolidIconBadge(
                        icon: Icons.insights_rounded,
                        startColor: PulseColors.water,
                        endColor: PulseColors.waterLight,
                      ),
                      title: const Text('允许携带近 7 天日常摘要'),
                      subtitle: const Text('仅含饮水/饮食/睡眠/运动脱敏汇总'),
                      value: _shareDailySummary,
                      onChanged: (v) async {
                        setState(() => _shareDailySummary = v);
                        await _save(showToast: false);
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          const SolidIconBadge(
                            icon: Icons.lock_rounded,
                            startColor: PulseColors.archive,
                            endColor: PulseColors.archiveLight,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '不自动读取医疗档案',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: ink,
                                  ),
                                ),
                                Text(
                                  '发送内容包括你输入的文字、当次照片和本次会话最近的消息。关闭摘要只停用自动汇总。',
                                  style: TextStyle(fontSize: 12, color: muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
