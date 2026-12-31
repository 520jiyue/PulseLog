import 'dart:convert';

/// 只保留有明确单位的夜间汇总，不保存平台原始响应或账号信息。
abstract final class SleepMetrics {
  static const _ranges = {
    'avg_hr': (1, 300),
    'min_hr': (1, 300),
    'max_hr': (1, 300),
    'avg_spo2': (1, 100),
    'min_spo2': (1, 100),
    'max_spo2': (1, 100),
    'awake_count': (0, 1440),
  };

  static String? encode(Map<String, dynamic> source) {
    final stats = <String, num>{};
    for (final entry in _ranges.entries) {
      final value = source[entry.key];
      if (value is num && value.isFinite && value >= entry.value.$1 && value <= entry.value.$2) {
        stats[entry.key] = value;
      }
    }
    return stats.isEmpty ? null : jsonEncode({'night_v1': stats});
  }

  static Map<String, num> decode(String? raw) {
    if (raw == null) return const {};
    try {
      final data = jsonDecode(raw);
      if (data is! Map || data['night_v1'] is! Map) return const {};
      final values = data['night_v1'] as Map;
      return {
        for (final key in _ranges.keys)
          if (values[key] is num) key: values[key] as num,
      };
    } on FormatException {
      return const {};
    }
  }
}
