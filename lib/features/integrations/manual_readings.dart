import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/record_time.dart';
import '../vitals/vital_models.dart';

class ManualReadings extends ConsumerStatefulWidget {
  const ManualReadings({super.key, required this.metrics});
  final Map<VitalMetricKind, Color> metrics;

  @override
  ConsumerState<ManualReadings> createState() => _ManualReadingsState();
}

class _ManualReadingsState extends ConsumerState<ManualReadings> {
  final _form = GlobalKey<FormState>();
  late final _fields = {for (final kind in widget.metrics.keys) kind: TextEditingController()};
  DateTime _when = _nowToMinute();
  static DateTime _nowToMinute() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour, now.minute);
  }

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _date() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: DateTime(1950),
      lastDate: DateTime.now(),
    );
    if (!mounted || day == null) return;
    setState(() => _when = DateTime(day.year, day.month, day.day, _when.hour, _when.minute));
  }

  Future<void> _time() async {
    final time = await pickRecordTime(context, _when, '测量时间', always: true, initial: _when);
    if (mounted && time != null) setState(() => _when = time);
  }

  String? _validate(VitalMetricKind kind, String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null ||
        !value.isFinite ||
        value <= 0 ||
        !RegExp(r'^\d+(\.\d+)?$').hasMatch(text)) {
      return '请输入正数';
    }
    if (text.contains('.') && text.split('.').last.length > kind.decimalPlaces) {
      return kind.decimalPlaces == 0 ? '请输入整数' : '最多 ${kind.decimalPlaces} 位小数';
    }
    if (kind == VitalMetricKind.spo2 && value > 100) return '不能超过 100%';
    return null;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final readings = {
      for (final e in _fields.entries)
        if (e.value.text.trim().isNotEmpty) e.key: double.parse(e.value.text.trim()),
    };
    if (readings.isEmpty) {
      setState(() => _error = '请填写至少一项');
      return;
    }
    if (_when.isAfter(DateTime.now())) {
      setState(() => _error = '请选择已经过去的测量时间');
      return;
    }
    final repo = ref.read(vitalsRepositoryProvider);
    final profile = ref.read(activeProfileIdProvider);
    final source = ref.read(manualSourceIdProvider);
    if (repo == null || profile == null || source == null) {
      setState(() => _error = '档案加载中，请稍后再试');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await repo.recordManualReadings(
        profileId: profile,
        manualSourceId: source,
        readings: readings,
        localTime: _when,
      );
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, readings.length);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '未保存，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = PulseColors.mutedOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      child: Form(
        key: _form,
        onChanged: () {
          if (_error != null) setState(() => _error = null);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('手动补记', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text('只填有读数的项目，保存为手动记录', style: TextStyle(color: muted, fontSize: 13)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: _saving ? null : _date,
                  icon: const Icon(Icons.calendar_today_rounded, size: 17),
                  label: Text(isToday(_when) ? '今天' : DateFormat('yyyy/M/d').format(_when)),
                ),
                TextButton.icon(
                  onPressed: _saving ? null : _time,
                  icon: const Icon(Icons.schedule_rounded, size: 17),
                  label: Text(DateFormat('HH:mm').format(_when)),
                ),
              ],
            ),
            for (final kind in _fields.keys)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextFormField(
                  key: ValueKey(kind.code),
                  controller: _fields[kind],
                  enabled: !_saving,
                  keyboardType: TextInputType.numberWithOptions(decimal: kind.decimalPlaces > 0),
                  textInputAction: kind == _fields.keys.last
                      ? TextInputAction.done
                      : TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: kind.label,
                    suffixText: kind.unit,
                    prefixIcon: Icon(kind.icon, color: widget.metrics[kind], size: 21),
                  ),
                  validator: (v) => _validate(kind, v),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 18),
            FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? '正在保存' : '保存记录')),
          ],
        ),
      ),
    );
  }
}
