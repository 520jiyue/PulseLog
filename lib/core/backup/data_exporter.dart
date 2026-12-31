import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// 明文可迁移导出工具（CSV / JSON）。
///
/// 注意：导出结果不包含加密保护，UI 层必须向用户明确提示明文隐私风险。
class DataExporter {
  DataExporter(this._db);

  final AppDatabase _db;

  Future<String> exportJson({required String profileId}) async {
    final visits = await (_db.select(_db.medicalVisits)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull()))
        .get();
    final vitals = await (_db.select(_db.vitalRecords)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull()))
        .get();
    final reports = await (_db.select(_db.labReports)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull()))
        .get();

    final reportIds = reports.map((r) => r.id).toSet();
    final allResults = await (_db.select(_db.labResults)
          ..where((t) => t.deletedAt.isNull()))
        .get();
    final results =
        allResults.where((r) => reportIds.contains(r.reportId)).toList();
    final waterLogs = await (_db.select(_db.waterLogs)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull()))
        .get();
    final mealLogs = await (_db.select(_db.mealLogs)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull()))
        .get();

    final payload = {
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'warning': '明文导出文件包含个人健康隐私，请妥善保管并避免上传至公开网盘。',
      'schema_version': _db.schemaVersion,
      'water_logs': waterLogs.map((w) => w.toJson()).toList(),
      'meal_logs': mealLogs.map((m) => m.toJson()).toList(),
      'medical_visits': visits.map((v) => v.toJson()).toList(),
      'vital_records': vitals.map((v) => v.toJson()).toList(),
      'lab_reports': reports.map((r) => r.toJson()).toList(),
      'lab_results': results.map((r) => r.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<String> exportVitalsCsv({required String profileId}) async {
    final vitals = await (_db.select(_db.vitalRecords)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.recordedAt)]))
        .get();

    final buf = StringBuffer()
      ..writeln('recorded_at_utc,tz_offset_minutes,metric_type,value,unit,measurement_group_id,context_json,note');
    for (final v in vitals) {
      final iso = DateTime.fromMillisecondsSinceEpoch(v.recordedAt, isUtc: true)
          .toIso8601String();
      buf.writeln([
        iso,
        v.tzOffsetMinutes,
        _csvCell(v.metricType),
        v.valueNum,
        _csvCell(v.unit),
        _csvCell(v.measurementGroupId ?? ''),
        _csvCell(v.contextJson ?? ''),
        _csvCell(v.note),
      ].join(','));
    }
    return buf.toString();
  }

  String _csvCell(String raw) {
    // CSV 引号只处理分隔符。表格软件还会把公式前缀解释为指令。
    final text = raw.trimLeft();
    final literal = text.startsWith(RegExp(r'[=+@＝＋＠－-]')) ? "'$raw" : raw;
    final escaped = literal.replaceAll('"', '""');
    if (escaped.contains(',') ||
        escaped.contains('"') ||
        escaped.contains('\n') ||
        escaped.contains('\r')) {
      return '"$escaped"';
    }
    return escaped;
  }
}
