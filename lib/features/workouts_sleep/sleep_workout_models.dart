import '../../core/calendar_days.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';

/// 睡眠类型（主睡眠与午睡分离统计）。
enum SleepType {
  main('main', '主睡眠'),
  nap('nap', '午睡/小憩');

  const SleepType(this.code, this.label);

  final String code;
  final String label;

  static SleepType fromCode(String code) => code == 'nap' ? SleepType.nap : SleepType.main;
}

/// 运动类型字典。
enum WorkoutActivityType {
  running('running', '跑步', Icons.directions_run, '跑走户外', 'run|户外跑|慢跑|跑了|跑完|刚跑|快跑|马拉松'),
  walking('walking', '步行', Icons.directions_walk, '跑走户外', 'walk|走路|散步|快走|健走|走了'),
  incline('incline', '爬坡', Icons.trending_up, '跑走户外', 'incline|坡走|坡度走|inclined walking'),
  treadmill('treadmill', '跑步机', Icons.directions_run, '跑走户外', 'indoor run|室内跑'),
  trailRunning('trail_running', '越野跑', Icons.terrain, '跑走户外', 'trail run|越野'),
  hiking('hiking', '徒步', Icons.hiking, '跑走户外', 'hike|hiking|远足'),
  mountain('mountain', '登山', Icons.landscape, '跑走户外', 'mountaineering|爬山|mountain climbing'),
  stairs('stairs', '爬楼梯', Icons.stairs, '跑走户外', '楼梯机|登阶|台阶机|爬楼|stair'),
  cycling('cycling', '骑行', Icons.directions_bike, '跑走户外', 'cycling|cycle|bike|ride|骑车|骑了|骑'),
  rockClimbing('rock_climbing', '攀岩', Icons.terrain, '跑走户外', 'rock climbing|抱石'),
  strength(
    'strength',
    '力量训练',
    Icons.fitness_center,
    '健身房',
    'strength|weight training|free training|健身|举铁|力量|自由训练|抗阻|weightlifting|weight',
  ),
  chest('chest', '胸部训练', Icons.fitness_center, '健身房', '练胸|卧推|胸肌'),
  back('back', '背部训练', Icons.fitness_center, '健身房', '练背|引体向上|背肌'),
  legs('legs', '腿部训练', Icons.fitness_center, '健身房', '练腿|深蹲|腿举|下肢训练'),
  glutes('glutes', '臀部训练', Icons.fitness_center, '健身房', '练臀|臀推'),
  shoulders('shoulders', '肩部训练', Icons.fitness_center, '健身房', '练肩|推举'),
  arms('arms', '手臂训练', Icons.fitness_center, '健身房', '练手臂|弯举|练臂'),
  core('core', '核心训练', Icons.fitness_center, '健身房', '卷腹|练腹|平板支撑|腹肌'),
  fullBody('full_body', '全身训练', Icons.fitness_center, '健身房', '全身力量|全身练'),
  bodyweight('bodyweight', '自重训练', Icons.accessibility_new, '健身房', '俯卧撑|徒手训练|自重'),
  hiit('hiit', 'HIIT', Icons.bolt, '健身房', '高强度间歇|间歇训练|tabata'),
  elliptical('elliptical', '椭圆机', Icons.directions_walk, '健身房', 'elliptical'),
  spinning(
    'spinning',
    '动感单车',
    Icons.directions_bike,
    '健身房',
    'spinning|indoor cycling|indoor cycle|indoor bike|室内骑行|健身车',
  ),
  rowing('rowing', '划船机', Icons.rowing, '健身房', 'rowing|室内划船'),
  jumpRope(
    'jump_rope',
    '跳绳',
    Icons.sports_gymnastics,
    '健身房',
    '跳了绳|rope skipping|jump rope|skipping',
  ),
  boxing('boxing', '拳击', Icons.sports_mma, '健身房', '拳击|搏击|boxing'),
  aerobics('aerobics', '有氧操', Icons.sports_gymnastics, '健身房', '健身操|有氧训练|aerobic'),
  yoga('yoga', '瑜伽', Icons.self_improvement, '舒展恢复', 'yoga'),
  stretching('stretching', '拉伸', Icons.self_improvement, '舒展恢复', '舒展|stretch|放松训练'),
  pilates('pilates', '普拉提', Icons.self_improvement, '舒展恢复', 'pilates'),
  rehab('rehab', '康复训练', Icons.accessibility_new, '舒展恢复', '康复练习|康复运动|康复训练|rehab'),
  taiChi('tai_chi', '太极', Icons.self_improvement, '舒展恢复', '太极拳|八段锦'),
  dance('dance', '舞蹈', Icons.music_note, '舒展恢复', '跳舞|dance|街舞'),
  badminton('badminton', '羽毛球', Icons.sports_tennis, '球类', 'badminton'),
  basketball('basketball', '篮球', Icons.sports_basketball, '球类', 'basketball'),
  football('football', '足球', Icons.sports_soccer, '球类', 'soccer|football'),
  tableTennis('table_tennis', '乒乓球', Icons.sports_tennis, '球类', '乒乓|table tennis|ping pong'),
  tennis('tennis', '网球', Icons.sports_tennis, '球类', 'tennis'),
  volleyball('volleyball', '排球', Icons.sports_volleyball, '球类', 'volleyball'),
  golf('golf', '高尔夫', Icons.sports_golf, '球类', 'golf'),
  ball('ball', '其他球类', Icons.sports, '球类', '球类|打球'),
  swimming('swimming', '游泳', Icons.pool, '水上冰雪', 'swim|蛙泳|自由泳|游了|泳'),
  kayaking('kayaking', '皮划艇', Icons.kayaking, '水上冰雪', 'kayak'),
  skiing('skiing', '滑雪', Icons.downhill_skiing, '水上冰雪', 'skiing|snowboard'),
  skating('skating', '滑冰', Icons.ice_skating, '水上冰雪', 'skating|溜冰'),
  other('other', '其他运动', Icons.sports, '水上冰雪', '其他');

  const WorkoutActivityType(this.code, this.label, this.icon, this.group, this.aliases);
  final String code, label, group, aliases;
  final IconData icon;

  static final codes = {for (final type in values) type.code: type};
  static String _normalize(String s) => s.toLowerCase().replaceAll(RegExp(r'[_\s-]'), '');
  static final _terms = [
    for (final type in values)
      for (final term in [type.label, type.code, ...type.aliases.split('|')])
        (_normalize(term), type),
  ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  static WorkoutActivityType fromCode(String code) => codes[code] ?? other;
  static WorkoutActivityType detect(String input) {
    final text = _normalize(input);
    for (final (term, type) in _terms) {
      if (text.contains(term)) return type;
    }
    return other;
  }

  bool matches(String search) =>
      _terms.any((p) => p.$2 == this && p.$1.contains(_normalize(search)));
  static final prompt = values.map((t) => '${t.code}=${t.label}').join('、');
}

/// 按醒来地时区计算的归日日期（年/月/日 00:00）。
DateTime sleepWakeLocalDate(SleepSession session) {
  final wakeLocal = DateTime.fromMillisecondsSinceEpoch(
    session.endAt,
    isUtc: true,
  ).add(Duration(minutes: session.endOffsetMinutes));
  return DateTime(wakeLocal.year, wakeLocal.month, wakeLocal.day);
}

/// 运动开始时的当地时间。
DateTime workoutStartLocal(WorkoutRecord record) {
  return DateTime.fromMillisecondsSinceEpoch(
    record.startAt,
    isUtc: true,
  ).add(Duration(minutes: record.tzOffsetMinutes));
}

/// 近 7 天主睡眠平均分钟数（不包含午睡）。
double? averageMainSleepMinutes(
  List<SleepSession> sessions, {
  required DateTime nowLocal,
  int days = 7,
}) {
  final nights = dailyTotals(
    nowLocal,
    sessions.where((s) => s.sleepType == SleepType.main.code).toList(),
    sleepWakeLocalDate,
    (s) => s.totalMinutes,
    days: days,
  ).whereType<int>().toList();
  if (nights.isEmpty) return null;
  return nights.reduce((a, b) => a + b) / nights.length;
}

/// 以记录所在地的自然日对齐，最后一天为所选日期。
List<double> workoutMinutesByDay(List<WorkoutRecord> records, DateTime end) {
  final days = List<double>.filled(7, 0);
  final last = DateTime.utc(end.year, end.month, end.day);
  for (final row in records) {
    final start = workoutStartLocal(row);
    final index = 6 - last.difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    if (index >= 0 && index < 7) days[index] += row.durationSeconds / 60;
  }
  return days;
}

/// 运动周期聚合摘要。
class WorkoutSummary {
  const WorkoutSummary({
    required this.count,
    required this.totalSeconds,
    required this.totalDistanceMeters,
    required this.totalCaloriesKcal,
  });

  final int count;
  final int totalSeconds;
  final double totalDistanceMeters;
  final double totalCaloriesKcal;

  int get totalMinutes => (totalSeconds / 60).round();
}

WorkoutSummary summarizeWorkouts(
  List<WorkoutRecord> records, {
  required DateTime nowLocal,
  int days = 7,
}) {
  final cutoff = DateTime(nowLocal.year, nowLocal.month, nowLocal.day - days + 1);
  final next = DateTime(nowLocal.year, nowLocal.month, nowLocal.day + 1);
  var count = 0;
  var seconds = 0;
  var distance = 0.0;
  var calories = 0.0;

  for (final r in records) {
    final d = workoutStartLocal(r);
    final date = DateTime(d.year, d.month, d.day);
    if (date.isBefore(cutoff) || !date.isBefore(next)) continue;
    count++;
    seconds += r.durationSeconds;
    distance += r.distanceMeters ?? 0;
    calories += r.caloriesKcal ?? 0;
  }

  return WorkoutSummary(
    count: count,
    totalSeconds: seconds,
    totalDistanceMeters: distance,
    totalCaloriesKcal: calories,
  );
}

String formatMinutesHm(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m 分钟';
  if (m == 0) return '$h 小时';
  return '$h 小时 $m 分';
}
