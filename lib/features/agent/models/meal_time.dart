/// Wall clock and offset are saved together so a later confirmation cannot move the date.
class MealTime {
  const MealTime(this.utcMs, this.offset, this.precision);
  final int utcMs, offset;
  final String precision;
  DateTime get local =>
      DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true).add(Duration(minutes: offset));
  DateTime get instant => DateTime.fromMillisecondsSinceEpoch(utcMs, isUtc: true);
  factory MealTime.fromLocal(DateTime local, String precision) =>
      MealTime(local.millisecondsSinceEpoch, local.timeZoneOffset.inMinutes, precision);
  String get label {
    final t = local;
    final date = '${t.year}年${t.month}月${t.day}日';
    if (precision == 'date') return date;
    final clock = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return '$date $clock${precision == "period" ? "（预填）" : ""}';
  }

  Map<String, Object> toJson() => {'ms': utcMs, 'offset': offset, 'precision': precision};
  static MealTime? decode(Object? value) {
    if (value is! Map ||
        value['ms'] is! int ||
        value['offset'] is! int ||
        !const ['date', 'period', 'exact'].contains(value['precision'])) {
      return null;
    }
    return MealTime(value['ms'], value['offset'], value['precision']);
  }

  static int _number(String value) {
    final n = int.tryParse(value);
    if (n != null) return n;
    const digits = '零一二三四五六七八九';
    final parts = value.replaceAll('两', '二').split('十');
    if (parts.length == 1) return digits.indexOf(parts.first);
    return (parts.first.isEmpty ? 1 : digits.indexOf(parts.first)) * 10 +
        (parts.last.isEmpty ? 0 : digits.indexOf(parts.last));
  }

  static final _day = RegExp(r'大前天|前天|前晚|昨天|昨日|昨晚|昨早|今天|今日|今晚|今早|刚刚|刚才|现在');
  static final _calendar = RegExp(r'(?:(\d{4})[年/-])?(\d{1,2})[月/-](\d{1,2})[日号]?');
  static final _period = RegExp(r'凌晨|清晨|早上|上午|今早|昨早|早餐|早饭|中午|午餐|午饭|下午|傍晚|晚上|今晚|昨晚|前晚|晚餐|晚饭|夜宵');
  static final _clock = RegExp(
    r'([0-9零一二三四五六七八九十两]{1,3})[点時时:：](半|一刻|三刻|[0-9零一二三四五六七八九十两]{1,3})?分?',
  );
  static bool isDateAnswer(String text) {
    var rest = text.trim();
    for (final regex in [_calendar, _day, _clock, _period, RegExp(r'[这那顿餐我是吃的了在约大概吧啊，。！、 ]')]) {
      rest = rest.replaceAll(regex, '');
    }
    return rest.isEmpty && (_day.hasMatch(text) || _calendar.hasMatch(text));
  }

  static MealTime? parse(String text, DateTime sent, {bool requireDate = false}) {
    final day = _day.firstMatch(text)?.group(0);
    final calendar = _calendar.firstMatch(text);
    final period = _period.firstMatch(text)?.group(0);
    final clock = _clock.firstMatch(text);
    if (day == null && calendar == null && (requireDate || period == null && clock == null)) {
      return null;
    }
    final back = day == '大前天'
        ? 3
        : day?.startsWith('前') == true
        ? 2
        : day?.startsWith('昨') == true
        ? 1
        : 0;
    var date = DateTime(sent.year, sent.month, sent.day - back);
    if (calendar != null) {
      final month = int.parse(calendar[2]!), d = int.parse(calendar[3]!);
      final year = int.tryParse(calendar[1] ?? '') ?? sent.year;
      date = DateTime(year, month, d);
      if (date.month != month || date.day != d) return null;
    }
    int? h = switch (period) {
      '凌晨' => 1,
      '清晨' || '早上' || '今早' || '昨早' || '早餐' || '早饭' => 8,
      '上午' => 10,
      '中午' || '午餐' || '午饭' => 12,
      '下午' => 15,
      '傍晚' || '晚上' || '今晚' || '昨晚' || '前晚' || '晚餐' || '晚饭' => 18,
      '夜宵' => 22,
      _ => null,
    };
    var minute = 0;
    if (clock != null) {
      final evening = h != null && h >= 15;
      h = _number(clock[1]!);
      if (h < 12 && (evening || period == '中午' && h <= 4)) h += 12;
      if (period == '凌晨' && h == 12) h = 0;
      minute = switch (clock[2]) {
        null => 0,
        '半' => 30,
        '一刻' => 15,
        '三刻' => 45,
        final n => _number(n),
      };
      if (h < 0 || h > 23 || minute < 0 || minute > 59) return null;
    } else if (const ['刚刚', '刚才', '现在'].contains(day)) {
      return MealTime.fromLocal(sent, 'exact');
    }
    return MealTime.fromLocal(
      DateTime(date.year, date.month, date.day, h ?? 0, minute),
      clock != null
          ? 'exact'
          : h == null
          ? 'date'
          : 'period',
    );
  }
}
