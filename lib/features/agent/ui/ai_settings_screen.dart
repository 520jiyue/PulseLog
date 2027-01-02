import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import '../models/agent_models.dart';
import '../services/agent_controller.dart';
import '../services/ai_config_store.dart';
import '../services/ai_provider_client.dart';
import 'ai_model_picker.dart';

const _custom = AiPreset(id: 'custom', label: '自定义服务', baseUrl: '');

(IconData, Color, Color) _brand(String? id) => switch (id) {
  'openai' => (Icons.hub_rounded, PulseColors.archive, PulseColors.archiveLight),
  'gemini_compat' => (Icons.auto_awesome_rounded, PulseColors.water, PulseColors.sleepLight),
  'deepseek' => (Icons.waves_rounded, PulseColors.waterDeep, PulseColors.waterLight),
  'qwen' => (Icons.all_inclusive_rounded, PulseColors.sleepHeroStart, PulseColors.sleepLight),
  'siliconflow' => (Icons.bolt_rounded, PulseColors.dietHeroStart, PulseColors.dietWarm),
  'openrouter' => (Icons.alt_route_rounded, PulseColors.archive, PulseColors.water),
  'ollama' => (Icons.computer_rounded, PulseColors.workoutHeroStart, PulseColors.workoutLight),
  _ => (Icons.dns_rounded, PulseColors.sleep, PulseColors.waterLight),
};

Widget _badge(String? id) {
  final (icon, a, b) = _brand(id);
  return SolidIconBadge(icon: icon, startColor: a, endColor: b, size: 40, iconSize: 22, radius: 13);
}

class AiSettingsScreen extends ConsumerStatefulWidget {
  const AiSettingsScreen({super.key});
  @override
  ConsumerState<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends ConsumerState<AiSettingsScreen> {
  final _url = TextEditingController(), _key = TextEditingController();
  final _keyFocus = FocusNode();
  AiConfig? _saved;
  AiPreset? _service;
  String _model = '';
  bool _hidden = true, _legacy = false, _loadFailed = false, _verified = false;
  String? _task, _error;

  bool get _busy => _task != null;
  AiConfig get _draft => _saved!.copyWith(
    provider: AiProviderKind.openaiCompatible,
    baseUrl: AiConfigStore.endpoint(_url.text),
    modelName: _model,
    apiKey: _key.text.trim(),
  );
  bool get _unchanged =>
      _saved!.provider == _draft.provider &&
      _saved!.baseUrl == _draft.baseUrl &&
      _saved!.modelName == _model &&
      _saved!.apiKey == _draft.apiKey;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    _keyFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cfg = await ref.read(aiConfigStoreProvider)!.load();
      if (!mounted) return;
      setState(() {
        _saved = cfg;
        _legacy = cfg.provider != AiProviderKind.openaiCompatible;
        if (!_legacy && cfg.baseUrl.isNotEmpty) {
          _service =
              kAiPresets
                  .where((p) => p.baseUrl == AiConfigStore.endpoint(cfg.baseUrl))
                  .firstOrNull ??
              _custom;
          _url.text = cfg.baseUrl;
          _key.text = cfg.apiKey;
          _model = cfg.modelName;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  void _reset({bool address = false}) {
    _verified = false;
    _error = null;
    if (address) {
      _key.clear();
      _hidden = true;
      _model = '';
    }
  }

  Future<void> _chooseService() async {
    FocusScope.of(context).unfocus();
    final selected = await showPulseSheet<AiPreset>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 16, 14),
            child: Text(
              '选择服务商',
              style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          for (final s in [...kAiPresets, _custom])
            ListTile(
              leading: _badge(s.id),
              title: Text(s.label),
              subtitle: Text(
                s == _custom
                    ? 'OpenAI 兼容地址'
                    : s.id == 'ollama'
                    ? '模拟器连接电脑 · 可修改地址'
                    : Uri.parse(s.baseUrl).host,
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: PulseColors.mutedOf(ctx)),
              ),
              trailing: s == _service
                  ? const Icon(Icons.check_circle_rounded, color: PulseColors.water)
                  : null,
              onTap: () => Navigator.pop(ctx, s),
            ),
        ],
      ),
    );
    if (!mounted || selected == null || selected == _service) return;
    setState(() {
      _legacy = false;
      _service = selected;
      _url.text = selected.baseUrl;
      _reset(address: true);
    });
  }

  bool _ready() {
    final draft = _draft;
    final reason = _service == null
        ? '请先选择服务商'
        : AiConfigStore.validateBaseUrl(draft.baseUrl) ??
              (!draft.isLocal && draft.apiKey.isEmpty ? '请先填写 API Key' : null);
    if (reason == null) return true;
    setState(() => _error = reason);
    if (reason.contains('API Key')) _keyFocus.requestFocus();
    return false;
  }

  Future<void> _chooseModel({bool manual = false}) async {
    if (_service == null) {
      await _chooseService();
      if (!mounted || _service == null) return;
    }
    if (!manual && !_ready()) return;
    FocusScope.of(context).unfocus();
    final config = _draft;
    final client = ref.read(aiProviderClientProvider);
    final model = manual
        ? await enterModelId(context, _model)
        : await showPulseSheet<String>(
            context: context,
            builder: (_) => AiModelPicker(
              service: Uri.parse(config.baseUrl).host,
              selected: _model,
              fetch: () => client.listModels(config),
            ),
          );
    if (mounted && model != null && model != _model) {
      setState(() {
        _reset();
        _model = model;
      });
    }
  }

  Future<void> _test() async {
    if (!_ready()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _reset();
      _task = 'test';
    });
    try {
      await ref.read(aiProviderClientProvider).testConnection(_draft);
      if (mounted) setState(() => _verified = true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e is AiProviderException ? e.message : '测试失败，请检查网络与服务地址');
      }
    } finally {
      if (mounted) setState(() => _task = null);
    }
  }

  Future<void> _save({AiConfig? preferences}) async {
    final draft = preferences ?? _draft;
    if (preferences == null && !_ready()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _task = preferences == null ? 'save' : 'privacy';
      _error = null;
    });
    try {
      final store = ref.read(aiConfigStoreProvider)!;
      if (preferences != null) {
        await store.savePrivacy(preferences);
      } else {
        await store.save(draft);
      }
      if (!mounted) return;
      if (AiConfigStore.binding(_saved!.provider, _saved!.baseUrl) !=
          AiConfigStore.binding(draft.provider, draft.baseUrl)) {
        ref.invalidate(agentControllerProvider);
      }
      ref.invalidate(aiConfigFutureProvider);
      setState(() => _saved = draft);
      if (preferences == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('AI 配置已保存'), behavior: SnackBarBehavior.floating),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = '保存失败，请重试');
    } finally {
      if (mounted) setState(() => _task = null);
    }
  }

  Future<void> _removeKey() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除已保存的密钥？'),
        content: const Text('此服务将暂停使用，聊天记录会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('移除')),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() => _task = 'clear');
    try {
      await ref.read(aiConfigStoreProvider)!.clearApiKey();
      if (!mounted) return;
      ref.invalidate(aiConfigFutureProvider);
      setState(() {
        _saved = _saved!.copyWith(apiKey: '');
        _key.clear();
        _reset();
      });
    } catch (_) {
      if (mounted) setState(() => _error = '移除失败，请重试');
    } finally {
      if (mounted) setState(() => _task = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    final theme = Theme.of(context);
    final muted = PulseColors.mutedOf(context);
    final compact =
        MediaQuery.sizeOf(context).width < 355 || MediaQuery.textScalerOf(context).scale(14) > 17;
    final title = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    final detail = theme.textTheme.bodySmall?.copyWith(color: muted);
    final custom = _service == _custom || _service?.id == 'ollama';
    final canUse = saved != null && _draft.isConfigured && !_busy;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 助手设置'),
        actions: [
          if (saved != null && saved.apiKey.isNotEmpty)
            PopupMenuButton<String>(
              enabled: !_busy,
              tooltip: '更多设置',
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'remove',
                  child: Text('移除 ${Uri.tryParse(saved.baseUrl)?.host ?? ''} 的密钥'),
                ),
              ],
              onSelected: (_) => _removeKey(),
            ),
        ],
      ),
      body: saved == null
          ? Center(
              child: _loadFailed
                  ? TextButton(
                      onPressed: () {
                        setState(() => _loadFailed = false);
                        _load();
                      },
                      child: const Text('配置读取失败，点此重试'),
                    )
                  : const CircularProgressIndicator(),
            )
          : SafeArea(
              top: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 26),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    children: [
                      if (_legacy) const Text('原生 Gemini 尚不可用，请选择 Gemini 兼容并重新填写密钥。'),
                      GroupedListCard(
                        dividerIndent: 16,
                        children: [
                          ListTile(
                            key: const ValueKey('ai-service'),
                            onTap: _busy ? null : _chooseService,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                            leading: _badge(_service?.id),
                            title: Text(_service?.label ?? '选择服务商', style: title),
                            subtitle: Text(
                              _service == null
                                  ? 'OpenAI、DeepSeek、通义千问等'
                                  : custom
                                  ? 'OpenAI 兼容接口'
                                  : Uri.parse(_service!.baseUrl).host,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: detail,
                            ),
                            trailing: const Icon(Icons.unfold_more_rounded),
                          ),
                          if (custom)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                              child: TextField(
                                controller: _url,
                                enabled: !_busy,
                                onChanged: (_) => setState(() => _reset(address: true)),
                                autocorrect: false,
                                enableSuggestions: false,
                                keyboardType: TextInputType.url,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(Icons.link_rounded),
                                  labelText: '服务地址',
                                  hintText: 'https://example.com/v1',
                                ),
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                            child: TextField(
                              key: const ValueKey('ai-key'),
                              controller: _key,
                              focusNode: _keyFocus,
                              enabled: !_busy && _service != null,
                              autocorrect: false,
                              enableSuggestions: false,
                              obscureText: _hidden,
                              onChanged: (_) => setState(_reset),
                              onSubmitted: (_) => _chooseModel(),
                              decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.key_rounded),
                                labelText: _draft.isLocal ? 'API Key（选填）' : 'API Key',
                                suffixIcon: IconButton(
                                  tooltip: _hidden ? '显示密钥' : '隐藏密钥',
                                  onPressed: () => setState(() => _hidden = !_hidden),
                                  icon: Icon(
                                    _hidden
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    size: 21,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, top: 8),
                        child: Row(
                          children: [
                            Icon(Icons.lock_outline_rounded, size: 14, color: muted),
                            const SizedBox(width: 5),
                            Expanded(child: Text('密钥仅存于本机系统密钥库', style: detail)),
                          ],
                        ),
                      ),
                      Row(
                        children: [
                          const SizedBox(width: 4),
                          Expanded(child: Text('对话模型', style: title)),
                          TextButton(
                            onPressed: _busy ? null : () => _chooseModel(manual: true),
                            child: const Text('手动填写'),
                          ),
                        ],
                      ),
                      _ModelTile(
                        model: _model,
                        verified: _verified,
                        saved: _unchanged && saved.isConfigured,
                        onTap: _busy ? null : () => _chooseModel(),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: PulseNoticeBanner(
                            icon: Icons.error_outline_rounded,
                            tone: PulseNoticeTone.error,
                            message: _error!,
                          ),
                        ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(0, 50),
                              ),
                              onPressed: canUse ? _test : null,
                              child: _task == 'test'
                                  ? const _Busy()
                                  : Text(_verified ? '重新测试' : '测试连接'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(0, 50),
                              ),
                              onPressed: canUse && !_unchanged ? () => _save() : null,
                              child: _task == 'save'
                                  ? const _Busy()
                                  : Text(_unchanged && saved.isConfigured ? '已保存' : '保存配置'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      const SectionTitle(title: '数据与隐私'),
                      GroupedListCard(
                        dividerIndent: compact ? 16 : 62,
                        children: [
                          SwitchListTile(
                            secondary: compact
                                ? null
                                : const SolidIconBadge(
                                    icon: Icons.photo_library_rounded,
                                    startColor: PulseColors.diet,
                                    endColor: PulseColors.dietWarm,
                                  ),
                            title: Text('加密保存餐食照片', style: theme.textTheme.titleSmall),
                            subtitle: Text('关闭后仅用于当次分析', style: detail),
                            value: saved.saveMealPhotos,
                            onChanged: _busy
                                ? null
                                : (v) => _save(preferences: saved.copyWith(saveMealPhotos: v)),
                          ),
                          SwitchListTile(
                            secondary: compact
                                ? null
                                : const SolidIconBadge(
                                    icon: Icons.insights_rounded,
                                    startColor: PulseColors.water,
                                    endColor: PulseColors.waterLight,
                                  ),
                            title: Text('共享近 7 天摘要', style: theme.textTheme.titleSmall),
                            subtitle: Text('按问题提供饮水、饮食、睡眠或运动汇总', style: detail),
                            value: saved.shareDailySummary,
                            onChanged: _busy
                                ? null
                                : (v) => _save(preferences: saved.copyWith(shareDailySummary: v)),
                          ),
                          ExpansionTile(
                            shape: const Border(),
                            collapsedShape: const Border(),
                            leading: compact
                                ? null
                                : const SolidIconBadge(
                                    icon: Icons.shield_rounded,
                                    startColor: PulseColors.archive,
                                    endColor: PulseColors.archiveLight,
                                  ),
                            title: Text('模型能看到什么？', style: theme.textTheme.titleSmall),
                            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            children: [
                              Text(
                                '获取模型列表不会发送健康记录。聊天会发送输入内容、当次照片和近期对话。关闭摘要后，历史消息仍可能包含你提过的数据。助手不会自动读取医疗档案。',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _Busy extends StatelessWidget {
  const _Busy();
  @override
  Widget build(BuildContext context) =>
      const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));
}

class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.model,
    required this.verified,
    required this.saved,
    required this.onTap,
  });
  final String model;
  final bool verified, saved;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    final ink = PulseColors.inkOf(context);
    final detail = verified
        ? (dark ? PulseColors.workoutLight : PulseColors.workoutHeroStart)
        : dark
        ? const Color(0xFFADC9FA)
        : const Color(0xFF435A85);
    final text = Theme.of(context).textTheme;
    final motion = !MediaQuery.disableAnimationsOf(context);
    return BentoCard(
      key: const ValueKey('ai-model'),
      onTap: onTap,
      gradient: LinearGradient(
        colors: dark
            ? const [Color(0xFF20284C), Color(0xFF122F45)]
            : const [Color(0xFFE4E5FF), Color(0xFFD9EFFF)],
      ),
      child: Row(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: verified ? 1 : .55),
            curve: Curves.easeOutCubic,
            duration: motion ? const Duration(milliseconds: 440) : Duration.zero,
            builder: (_, v, child) => SizedBox.square(
              dimension: 56,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  for (final (i, tone) in [
                    PulseColors.sleepHeroStart,
                    PulseColors.water,
                    PulseColors.waterLight,
                  ].indexed)
                    Transform.translate(
                      offset: Offset(0, (1 - i) * (7 + v * 5)),
                      child: Transform.scale(
                        scaleY: .62,
                        child: Transform.rotate(
                          angle: .785398,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.lerp(tone, Colors.white, i == 2 ? .35 : .14)!,
                                  i == 2 ? PulseColors.sleep : tone,
                                ],
                              ),
                              border: Border.all(color: Colors.white.withValues(alpha: .5)),
                              boxShadow: [
                                BoxShadow(
                                  offset: const Offset(3, 3),
                                  color: PulseColors.sleepHeroStart.withValues(alpha: .32),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(0, -6 - v * 6),
                    child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 18),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  model.isEmpty ? '选择模型' : model,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(color: ink, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (verified) ...[
                      Icon(Icons.check_circle_rounded, size: 15, color: detail),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        model.isEmpty
                            ? '点击获取服务商的模型列表'
                            : verified
                            ? '文字连接成功'
                            : saved
                            ? '当前使用 · 点击切换'
                            : '待保存 · 点击切换',
                        style: text.bodySmall?.copyWith(color: detail),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: detail),
        ],
      ),
    );
  }
}
