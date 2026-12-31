import '../../core/widgets/record_time.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import 'vital_models.dart';
import '../../core/widgets/pulse_ui.dart';
import 'weight_input.dart';

/// 手动录入基础体征页面（支持体重、身高、血压成组、静息心率、血氧、血糖场景、体温）。
class VitalFormScreen extends ConsumerStatefulWidget {
  const VitalFormScreen({super.key, this.initialTime, this.initialMetric = VitalMetricKind.weight});

  final VitalMetricKind initialMetric;

  final DateTime? initialTime;
  @override
  ConsumerState<VitalFormScreen> createState() => _VitalFormScreenState();
}

class _VitalFormScreenState extends ConsumerState<VitalFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _valueCtrl = TextEditingController();
  final _diastolicCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  late VitalMetricKind _metric;
  late DateTime _recordedAt;
  late int _tzOffsetMinutes;
  String _glucoseContext = GlucoseContexts.fasting;
  bool _saving = false;
  final _drafts = <VitalMetricKind, String>{};
  void _select(VitalMetricKind next) {
    if (next == _metric || _saving) return;
    FocusScope.of(context).unfocus();
    _drafts[_metric] = _valueCtrl.text;
    setState(() {
      _metric = next;
      _valueCtrl.text = _drafts[next] ?? '';
    });
  }

  void _updateTime(DateTime time) {
    if (!mounted) return;
    setState(() {
      _recordedAt = time;
      _tzOffsetMinutes = time.timeZoneOffset.inMinutes;
    });
  }

  Future<void> _pickTime() async {
    final time = await pickRecordTime(
      context,
      _recordedAt,
      '测量时间',
      always: true,
      initial: _recordedAt,
    );
    if (time != null) _updateTime(time);
  }

  static const _recordable = [
    VitalMetricKind.weight,
    VitalMetricKind.height,
    VitalMetricKind.bloodPressure,
    VitalMetricKind.restingHr,
    VitalMetricKind.spo2,
    VitalMetricKind.bloodGlucose,
    VitalMetricKind.temperature,
  ];

  @override
  void initState() {
    super.initState();
    _metric = _recordable.contains(widget.initialMetric)
        ? widget.initialMetric
        : VitalMetricKind.weight;
    final now = widget.initialTime ?? DateTime.now();
    _recordedAt = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    _tzOffsetMinutes = now.timeZoneOffset.inMinutes;
  }

  @override
  void dispose() {
    _valueCtrl.dispose();
    _diastolicCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _recordedAt,
      firstDate: DateTime(1950),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked != null) {
      _updateTime(
        DateTime(picked.year, picked.month, picked.day, _recordedAt.hour, _recordedAt.minute),
      );
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final repo = ref.read(vitalsRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    final sourceId = ref.read(manualSourceIdProvider);
    if (repo == null || profileId == null || sourceId == null) return;

    setState(() => _saving = true);
    try {
      final utc = wallClockToUtc(_recordedAt, _tzOffsetMinutes);

      if (_metric == VitalMetricKind.bloodPressure) {
        final sys = double.parse(_valueCtrl.text.trim());
        final dia = double.parse(_diastolicCtrl.text.trim());
        await repo.recordBloodPressure(
          profileId: profileId,
          sourceId: sourceId,
          systolic: sys,
          diastolic: dia,
          recordedAt: utc,
          tzOffsetMinutes: _tzOffsetMinutes,
          note: _noteCtrl.text,
        );
      } else {
        final val = double.parse(_valueCtrl.text.trim());
        final ctx = _metric == VitalMetricKind.bloodGlucose
            ? {'meal_state': _glucoseContext}
            : null;
        await repo.recordVital(
          profileId: profileId,
          sourceId: sourceId,
          metricType: _metric.code,
          value: val,
          unit: _metric.unit,
          recordedAt: utc,
          tzOffsetMinutes: _tzOffsetMinutes,
          context: ctx,
          note: _noteCtrl.text,
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validatePositiveNum(String? raw, String label) {
    final parsed = double.tryParse((raw ?? '').trim());
    if (parsed == null || !parsed.isFinite || parsed <= 0) return '请输入有效的$label';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isWeight = _metric == VitalMetricKind.weight;
    final previous = isWeight
        ? ref
              .watch(weightTrendProvider(localDay(_recordedAt)))
              .value
              ?.where(
                (r) =>
                    r.recordedAt <=
                    wallClockToUtc(_recordedAt, _tzOffsetMinutes).millisecondsSinceEpoch,
              )
              .firstOrNull
              ?.valueNum
        : null;
    final isBp = _metric == VitalMetricKind.bloodPressure;

    return Scaffold(
      appBar: AppBar(
        title: const Text('记录体征'),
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PillFilterStrip<VitalMetricKind>(
                items: [for (final kind in _recordable) (kind, kind.label)],
                selected: _metric,
                onSelected: _select,
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: _saving ? null : _pickDate,
                    icon: const Icon(Icons.calendar_today_outlined, size: 17),
                    label: Text(DateFormat('yyyy年M月d日').format(_recordedAt)),
                  ),
                  TextButton.icon(
                    onPressed: _saving ? null : _pickTime,
                    icon: const Icon(Icons.schedule_rounded, size: 18),
                    label: Text(DateFormat('HH:mm').format(_recordedAt)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (isWeight)
                WeightInput(
                  controller: _valueCtrl,
                  previous: previous,
                  validator: (v) => _validatePositiveNum(v, '体重'),
                )
              else if (isBp)
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _valueCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: '收缩压 (高压)',
                          suffixText: 'mmHg',
                        ),
                        validator: (v) => _validatePositiveNum(v, '收缩压'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _diastolicCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: '舒张压 (低压)',
                          suffixText: 'mmHg',
                        ),
                        validator: (v) => _validatePositiveNum(v, '舒张压'),
                      ),
                    ),
                  ],
                )
              else
                TextFormField(
                  controller: _valueCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  key: ValueKey(_metric),
                  decoration: InputDecoration(labelText: _metric.label, suffixText: _metric.unit),
                  validator: (v) => _validatePositiveNum(v, _metric.label),
                ),
              if (_metric == VitalMetricKind.bloodGlucose) ...[
                const SizedBox(height: 16),
                Text('测量场景', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final state in GlucoseContexts.all)
                      ChoiceChip(
                        label: Text(state),
                        selected: _glucoseContext == state,
                        onSelected: (_) => setState(() => _glucoseContext = state),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: '备注', hintText: '如晨起空腹、运动后测量等'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
