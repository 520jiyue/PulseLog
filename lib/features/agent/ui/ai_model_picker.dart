import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import '../services/ai_provider_client.dart';

/// Each sheet owns one endpoint/key snapshot. Closing it drops the results.
class AiModelPicker extends StatefulWidget {
  const AiModelPicker({
    super.key,
    required this.fetch,
    required this.selected,
    required this.service,
  });
  final Future<List<AiModelOption>> Function() fetch;
  final String selected;
  final String service;

  @override
  State<AiModelPicker> createState() => _AiModelPickerState();
}

class _AiModelPickerState extends State<AiModelPicker> {
  final _search = TextEditingController();
  List<AiModelOption> _items = [];
  bool _loading = false, _images = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.fetch();
      if (!mounted) return;
      _items = [
        ...result.where((m) => m.id == widget.selected),
        ...result.where((m) => m.id != widget.selected),
      ];
      if (!_items.any((m) => m.imageInput)) _images = false;
    } catch (e) {
      _error = e is AiProviderException ? e.message : '获取失败，请检查网络后重试';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _manual() async {
    final id = await enterModelId(
      context,
      _search.text.trim().isEmpty ? widget.selected : _search.text.trim(),
    );
    if (mounted && id != null) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final matches = _items
        .where(
          (m) =>
              (!_images || m.imageInput) &&
              (query.isEmpty ||
                  m.id.toLowerCase().contains(query) ||
                  m.name.toLowerCase().contains(query)),
        )
        .toList();
    final theme = Theme.of(context);
    final accent = PulseColors.isDark(context) ? PulseColors.waterLight : PulseColors.waterDeep;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .77,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 8, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '选择模型',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        widget.service,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: PulseColors.mutedOf(context),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(onPressed: _manual, child: const Text('手动填写')),
                IconButton(
                  tooltip: '刷新模型',
                  onPressed: _loading ? null : _refresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              autocorrect: false,
              decoration: InputDecoration(
                hintText: '搜索模型名称或 ID',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(_search.clear),
                      ),
              ),
            ),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${matches.length} 个模型',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: PulseColors.mutedOf(context),
                      ),
                    ),
                  ),
                  if (_items.any((m) => m.imageInput))
                    FilterChip(
                      avatar: const Icon(Icons.image_outlined, size: 17),
                      label: const Text('可识图'),
                      selected: _images,
                      onSelected: (v) => setState(() => _images = v),
                    ),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(bottom: 12),
              itemCount: matches.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  if (_error != null || (matches.isEmpty && !_loading)) {
                    final empty = _items.isEmpty;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
                      child: Column(
                        children: [
                          Icon(
                            _error != null ? Icons.cloud_off_rounded : Icons.search_off_rounded,
                            size: 36,
                            color: PulseColors.mutedOf(context),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _error ?? (empty ? '服务没有返回可选模型' : '未找到匹配的模型'),
                            textAlign: TextAlign.center,
                          ),
                          if (_error != null || empty)
                            TextButton(onPressed: _refresh, child: const Text('重新获取')),
                        ],
                      ),
                    );
                  }
                  return const SizedBox.shrink();
                }
                final model = matches[i - 1];
                final active = model.id == widget.selected;
                return ListTile(
                  selected: active,
                  selectedColor: accent,
                  selectedTileColor: accent.withValues(alpha: .07),
                  leading: Icon(
                    model.imageInput ? Icons.image_outlined : Icons.layers_outlined,
                    color: model.imageInput ? accent : null,
                    semanticLabel: model.imageInput ? '可识图' : null,
                  ),
                  title: Text(
                    model.name.isEmpty ? model.id : model.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: active ? accent : PulseColors.inkOf(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: model.name.isEmpty
                      ? null
                      : Text(
                          model.id,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: PulseColors.mutedOf(context),
                          ),
                        ),
                  trailing: active ? Icon(Icons.check_circle_rounded, color: accent) : null,
                  onTap: () => Navigator.pop(context, model.id),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> enterModelId(BuildContext context, String initial) {
  var id = initial.trim();
  return showPulseSheet<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        void submit() {
          if (id.isNotEmpty) Navigator.pop(ctx, id);
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('手动填写', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: initial,
                autofocus: true,
                autocorrect: false,
                onChanged: (v) => update(() => id = v.trim()),
                onFieldSubmitted: (_) => submit(),
                decoration: const InputDecoration(labelText: '模型 ID'),
              ),
              const SizedBox(height: 16),
              FilledButton(onPressed: id.isEmpty ? null : submit, child: const Text('使用此模型')),
            ],
          ),
        );
      },
    ),
  );
}
