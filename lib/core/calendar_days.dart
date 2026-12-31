/// Natural days ending on the selected date. Missing records remain null.
List<int?> dailyTotals<T>(
  DateTime end,
  List<T> entries,
  DateTime Function(T) local,
  int Function(T) amount, {
  int days = 7,
}) {
  final totals = List<int?>.filled(days, null);
  final last = DateTime.utc(end.year, end.month, end.day);
  for (final item in entries) {
    final time = local(item);
    final i = days - 1 - last.difference(DateTime.utc(time.year, time.month, time.day)).inDays;
    if (i >= 0 && i < days) totals[i] = (totals[i] ?? 0) + amount(item);
  }
  return totals;
}
