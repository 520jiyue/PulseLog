import 'sleep_workout_models.dart';

/// Local, single-session extraction. Keep the original description for sets,
/// loads and other details which don't have their own editable field.
abstract final class WorkoutDescription {
  static final _duration = RegExp(
    r'(?<![\d.-])(?:(\d+(?:\.\d+)?|一|两|二)个?(?:小时|h)(半)?|半个?小时)(?:(\d+)(?:分钟|分(?!钟|组)|min))?|(?<![\d.-])(\d+)(?:分钟|min)',
  );
  static final _distance = RegExp(r'(?<![\d.-])(\d+(?:\.\d+)?)(公里|千米|km|米(?!/|每)|m(?![a-z]))');
  static final _calories = RegExp(r'(?<![\d.-])(\d+(?:\.\d+)?)(?:千卡|大卡|kcal)');
  static final _average = RegExp(r'(?:平均|均值|均)(?:心率|心跳)[:：为是]?(\d{2,3})(?![\d.])');
  static final _peak = RegExp(r'(?:最高|最大|峰值)(?:心率|心跳)[:：为是]?(\d{2,3})(?![\d.])');
  static final _shortPeak = RegExp(r'(?:最高|最大|峰值)[:：为是]?(\d{2,3})(?![\d.]|公斤|kg|米|千卡|大卡)');

  static Map<String, Object> parse(String input) {
    final text = input.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final type = WorkoutActivityType.detect(text);
    final patch = <String, Object>{
      if (type != WorkoutActivityType.other) 'activity_type': type.code,
    };
    final durations = _duration.allMatches(text.replaceAll('个半小时', '小时半'));
    if (durations.length == 1) {
      final m = durations.single;
      final hours = switch (m[1]) {
        '一' => 1.0,
        '两' || '二' => 2.0,
        null => m[4] == null ? .5 : 0.0,
        final s => double.tryParse(s) ?? 0.0,
      };
      final minutes =
          hours * 60 + (m[2] != null ? 30 : 0) + (int.tryParse(m[3] ?? m[4] ?? '') ?? 0);
      if (minutes >= 1 && minutes <= 1440 && minutes == minutes.round()) {
        patch['duration_minutes'] = minutes.toInt();
      }
    }
    final distances = _distance.allMatches(text);
    if (distances.length == 1) {
      final m = distances.single;
      final value = double.tryParse(m[1]!);
      if (value != null && value.isFinite) {
        patch['distance_meters'] = value * ((m[2] == '米' || m[2] == 'm') ? 1 : 1000);
      }
    }
    final calories = double.tryParse(_calories.firstMatch(text)?[1] ?? '');
    if (calories != null && calories.isFinite) patch['calories_kcal'] = calories;
    final avg = int.tryParse(_average.firstMatch(text)?[1] ?? '');
    final peak = int.tryParse(
      (_peak.firstMatch(text) ?? (avg != null ? _shortPeak.firstMatch(text) : null))?[1] ?? '',
    );
    if (avg != null && avg > 0 && avg <= 300) patch['avg_hr'] = avg;
    if (peak != null && peak > 0 && peak <= 300) patch['max_hr'] = peak;
    return patch;
  }
}
