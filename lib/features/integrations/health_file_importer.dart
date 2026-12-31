import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'wearable_connector.dart';

/// 纯 Dart 穿戴导出文件解析器（支持标准 GPX 轨迹与通用健康 CSV）。
abstract final class HealthFileImporter {
  /// 解析 `.gpx` 运动轨迹文件（支持佳明、高驰、Keep、两步路、Apple Watch 导出）。
  static SyncBatch parseGpx(String xmlContent, {String? fileName}) {
    final trkptRegex = RegExp(
      r'<trkpt\s+[^>]*lat="([-\d.]+)"[^>]*lon="([-\d.]+)"[^>]*>([\s\S]*?)</trkpt>',
      caseSensitive: false,
    );
    final timeRegex = RegExp(r'<time>\s*([^<]+?)\s*</time>', caseSensitive: false);
    final hrRegex = RegExp(
      r'<(?:\w+:)?hr>\s*(\d+(?:\.\d+)?)\s*</(?:\w+:)?hr>',
      caseSensitive: false,
    );
    final nameRegex = RegExp(r'<name>\s*([^<]+?)\s*</name>', caseSensitive: false);
    final typeRegex = RegExp(r'<type>\s*([^<]+?)\s*</type>', caseSensitive: false);

    final matches = trkptRegex.allMatches(xmlContent).toList();
    if (matches.isEmpty) {
      throw const FormatException('GPX 文件中未找到轨迹点（trkpt）');
    }

    double? prevLat;
    double? prevLon;
    double totalDistMeters = 0;
    DateTime? firstTime;
    DateTime? lastTime;
    final hrs = <double>[];

    for (final m in matches) {
      final lat = double.tryParse(m.group(1) ?? '');
      final lon = double.tryParse(m.group(2) ?? '');
      final body = m.group(3) ?? '';

      if (lat != null && lon != null) {
        if (prevLat != null && prevLon != null) {
          totalDistMeters += _haversineMeters(prevLat, prevLon, lat, lon);
        }
        prevLat = lat;
        prevLon = lon;
      }

      final tMatch = timeRegex.firstMatch(body);
      if (tMatch != null) {
        final dt = DateTime.tryParse(tMatch.group(1)!);
        if (dt != null) {
          firstTime ??= dt;
          lastTime = dt;
        }
      }

      final hrMatch = hrRegex.firstMatch(body);
      if (hrMatch != null) {
        final hr = double.tryParse(hrMatch.group(1)!);
        if (hr != null && hr > 20 && hr < 260) {
          hrs.add(hr);
        }
      }
    }

    final start = firstTime ?? DateTime.now().toUtc();
    final end = lastTime ?? start.add(const Duration(minutes: 1));
    final durationSec = end.difference(start).inSeconds.clamp(60, 86400);

    final rawLabel =
        '${typeRegex.firstMatch(xmlContent)?.group(1) ?? ''} ${nameRegex.firstMatch(xmlContent)?.group(1) ?? ''} ${fileName ?? ''}'
            .toLowerCase();
    final activityType = _guessActivityType(rawLabel);

    final avgHr = hrs.isEmpty ? null : hrs.reduce((a, b) => a + b) / hrs.length;
    final maxHr = hrs.isEmpty ? null : hrs.reduce(math.max);

    final extId =
        'gpx_${sha256.convert(utf8.encode('${start.toUtc().toIso8601String()}_${totalDistMeters.round()}_$durationSec')).toString().substring(0, 16)}';

    return SyncBatch(
      workouts: [
        WorkoutDraft(
          activityType: activityType,
          startAt: start.toUtc(),
          tzOffsetMinutes: start.isUtc
              ? DateTime.now().timeZoneOffset.inMinutes
              : start.timeZoneOffset.inMinutes,
          durationSeconds: durationSec,
          distanceMeters: totalDistMeters > 10 ? totalDistMeters : null,
          avgHr: avgHr,
          maxHr: maxHr,
          externalId: extId,
        ),
      ],
    );
  }

  /// 解析通用健康 CSV（首行表头支持中英文常见列名：`recorded_at/时间, metric_type/指标, value/数值, unit/单位`）。
  static SyncBatch parseHealthCsv(String csvContent) {
    final lines = csvContent
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.length < 2) {
      throw const FormatException('CSV 文件至少需要表头与一行数据');
    }

    final header = _splitCsvLine(lines.first)
        .map((e) => e.trim().toLowerCase().replaceAll('"', ''))
        .toList();

    int colOf(List<String> aliases) {
      for (final a in aliases) {
        final idx = header.indexWhere((h) => h == a || h.contains(a));
        if (idx >= 0) return idx;
      }
      return -1;
    }

    final timeIdx = colOf(['recorded_at', 'timestamp', 'date', 'time', '时间', '日期']);
    final metricIdx = colOf(['metric_type', 'metric', 'type', '指标', '类型']);
    final valueIdx = colOf(['value', 'num', '数值', '值']);
    final unitIdx = colOf(['unit', '单位']);

    if (timeIdx < 0 || metricIdx < 0 || valueIdx < 0) {
      throw const FormatException('CSV 缺少必要列（需包含时间、指标类型、数值列）');
    }

    final vitals = <VitalDraft>[];
    for (var i = 1; i < lines.length; i++) {
      final cols = _splitCsvLine(lines[i]);
      if (cols.length <= math.max(timeIdx, math.max(metricIdx, valueIdx))) {
        continue;
      }

      final dt = DateTime.tryParse(cols[timeIdx].trim().replaceAll('"', ''));
      final rawMetric = cols[metricIdx].trim().toLowerCase().replaceAll('"', '');
      final value = double.tryParse(cols[valueIdx].trim().replaceAll('"', ''));
      if (dt == null || value == null) continue;

      final mapped = _mapMetric(rawMetric);
      if (mapped == null) continue;

      final unit = (unitIdx >= 0 && unitIdx < cols.length && cols[unitIdx].trim().isNotEmpty)
          ? cols[unitIdx].trim().replaceAll('"', '')
          : mapped.$2;

      final extId =
          'csv_${sha256.convert(utf8.encode('${dt.toUtc().toIso8601String()}_${mapped.$1}_$value')).toString().substring(0, 16)}';

      vitals.add(
        VitalDraft(
          metricType: mapped.$1,
          value: value,
          unit: unit,
          recordedAt: dt.toUtc(),
          tzOffsetMinutes: dt.isUtc
              ? DateTime.now().timeZoneOffset.inMinutes
              : dt.timeZoneOffset.inMinutes,
          externalId: extId,
        ),
      );
    }

    if (vitals.isEmpty) {
      throw const FormatException('CSV 中未解析出有效的体征指标记录');
    }

    return SyncBatch(vitals: vitals);
  }

  static (String code, String defaultUnit)? _mapMetric(String raw) {
    if (raw == 'weight' || raw.contains('体重')) return ('weight', 'kg');
    if (raw == 'height' || raw.contains('身高')) return ('height', 'cm');
    if (raw == 'resting_hr' || raw.contains('静息心率') || raw == 'rhr') {
      return ('resting_hr', 'bpm');
    }
    if (raw == 'spo2' || raw.contains('血氧')) return ('spo2', '%');
    if (raw == 'systolic_bp' || raw.contains('收缩压')) {
      return ('systolic_bp', 'mmHg');
    }
    if (raw == 'diastolic_bp' || raw.contains('舒张压')) {
      return ('diastolic_bp', 'mmHg');
    }
    if (raw == 'body_temp' || raw == 'temperature' || raw.contains('体温')) {
      return ('temperature', '°C');
    }
    if (raw == 'blood_glucose' || raw.contains('血糖')) {
      return ('blood_glucose', 'mmol/L');
    }
    return null;
  }

  static String _guessActivityType(String raw) {
    if (raw.contains('cycle') ||
        raw.contains('bike') ||
        raw.contains('ride') ||
        raw.contains('骑')) {
      return 'cycling';
    }
    if (raw.contains('swim') || raw.contains('泳')) return 'swimming';
    if (raw.contains('walk') || raw.contains('hike') || raw.contains('徒步') || raw.contains('步行')) {
      return 'walking';
    }
    if (raw.contains('strength') || raw.contains('力量') || raw.contains('健身')) {
      return 'strength';
    }
    return 'running';
  }

  static List<String> _splitCsvLine(String line) {
    final out = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if (ch == ',' && !inQuotes) {
        out.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    out.add(buf.toString());
    return out;
  }

  static double _haversineMeters(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _degToRad(double deg) => deg * math.pi / 180.0;
}
