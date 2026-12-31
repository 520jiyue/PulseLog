import 'package:material_ui/material_ui.dart';

DateTime localDay(DateTime day) => DateTime(day.year, day.month, day.day);
bool isToday(DateTime day) => localDay(day) == localDay(DateTime.now());

Future<DateTime?> pickRecordTime(
  BuildContext context,
  DateTime? day,
  String label, {
  bool always = false,
  DateTime? initial,
}) async {
  final now = DateTime.now();
  if (day == null || (!always && isToday(day))) return now;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial ?? now),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
    helpText: '${day.month}月${day.day}日 · $label',
    cancelText: '取消',
    confirmText: '确定',
    hourLabelText: '时',
    minuteLabelText: '分',
  );
  if (time == null) return null;
  return DateTime(day.year, day.month, day.day, time.hour, time.minute);
}

DateTime wallClockToUtc(DateTime local, int offset) => DateTime.utc(
  local.year,
  local.month,
  local.day,
  local.hour,
  local.minute,
).subtract(Duration(minutes: offset));
