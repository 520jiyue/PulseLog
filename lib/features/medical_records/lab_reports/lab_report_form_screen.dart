import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import 'lab_report_repository.dart';

class _EditableLabItem {
  _EditableLabItem();

  final nameCtrl = TextEditingController();
  final valueCtrl = TextEditingController();
  final unitCtrl = TextEditingController();
  final refLowCtrl = TextEditingController();
  final refHighCtrl = TextEditingController();
  AbnormalFlag flag = AbnormalFlag.normal;

  void dispose() {
    nameCtrl.dispose();
    valueCtrl.dispose();
    unitCtrl.dispose();
    refLowCtrl.dispose();
    refHighCtrl.dispose();
  }
}

/// 新建结构化检验报告页（支持数值与文本结果并存、原报告参考上下限）。
class LabReportFormScreen extends ConsumerStatefulWidget {
  const LabReportFormScreen({super.key});

  @override
  ConsumerState<LabReportFormScreen> createState() =>
      _LabReportFormScreenState();
}

class _LabReportFormScreenState extends ConsumerState<LabReportFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _hospitalCtrl = TextEditingController();
  final List<_EditableLabItem> _items = [_EditableLabItem()];

  late DateTime _reportDate;
  late int _tzOffsetMinutes;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _reportDate = DateTime(now.year, now.month, now.day);
    _tzOffsetMinutes = now.timeZoneOffset.inMinutes;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _hospitalCtrl.dispose();
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _reportDate,
      firstDate: DateTime(1950),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() => _reportDate = picked);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final repo = ref.read(labReportRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return;

    final drafts = <LabResultDraft>[];
    for (final item in _items) {
      final name = item.nameCtrl.text.trim();
      final rawValue = item.valueCtrl.text.trim();
      if (name.isEmpty || rawValue.isEmpty) continue;
      final numVal = double.tryParse(rawValue);
      drafts.add(
        LabResultDraft(
          itemNameRaw: name,
          valueNum: numVal,
          valueText: numVal == null ? rawValue : null,
          unit: item.unitCtrl.text.trim(),
          refLow: double.tryParse(item.refLowCtrl.text.trim()),
          refHigh: double.tryParse(item.refHighCtrl.text.trim()),
          abnormalFlag: item.flag,
          confirmed: true,
        ),
      );
    }

    setState(() => _saving = true);
    try {
      await repo.createReport(
        profileId: profileId,
        title: _titleCtrl.text,
        hospital: _hospitalCtrl.text,
        reportDate: _reportDate
            .subtract(Duration(minutes: _tzOffsetMinutes))
            .toUtc(),
        tzOffsetMinutes: _tzOffsetMinutes,
        results: drafts,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('新增检验报告'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            TextFormField(
              controller: _titleCtrl,
              decoration: const InputDecoration(
                labelText: '报告名称 *',
                hintText: '例如：血常规、肝功能五项',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请输入报告名称' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _hospitalCtrl,
              decoration: const InputDecoration(
                labelText: '检查医院',
                hintText: '选填',
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: '报告日期',
                  suffixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(DateFormat('yyyy年MM月dd日').format(_reportDate)),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Text('检验项目明细', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: () =>
                      setState(() => _items.add(_EditableLabItem())),
                  icon: const Icon(Icons.add),
                  label: const Text('加一项'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _items.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _items[i].nameCtrl,
                                decoration: const InputDecoration(
                                  labelText: '项目名称',
                                  hintText: '如 白细胞计数 / 尿蛋白',
                                ),
                              ),
                            ),
                            if (_items.length > 1)
                              IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(() {
                                  _items.removeAt(i).dispose();
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _items[i].valueCtrl,
                                decoration: const InputDecoration(
                                  labelText: '结果（数值或文本）',
                                  hintText: '如 6.5 或 阴性',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: _items[i].unitCtrl,
                                decoration: const InputDecoration(
                                  labelText: '单位',
                                  hintText: '10^9/L',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _items[i].refLowCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText: '参考下限',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: _items[i].refHighCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText: '参考上限',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final f in [
                              AbnormalFlag.normal,
                              AbnormalFlag.high,
                              AbnormalFlag.low,
                              AbnormalFlag.critical,
                            ])
                              ChoiceChip(
                                label: Text(f.label),
                                selected: _items[i].flag == f,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) =>
                                    setState(() => _items[i].flag = f),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
