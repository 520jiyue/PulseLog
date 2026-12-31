import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';

/// 检验结果异常标记。
enum AbnormalFlag {
  normal('normal', '正常'),
  high('high', '偏高'),
  low('low', '偏低'),
  critical('critical', '危急'),
  unknown('unknown', '未知');

  const AbnormalFlag(this.code, this.label);

  final String code;
  final String label;

  static AbnormalFlag fromCode(String code) => AbnormalFlag.values.firstWhere(
        (e) => e.code == code,
        orElse: () => AbnormalFlag.unknown,
      );
}

class LabResultDraft {
  const LabResultDraft({
    this.itemCode,
    required this.itemNameRaw,
    this.valueNum,
    this.valueText,
    this.unit = '',
    this.refLow,
    this.refHigh,
    this.abnormalFlag = AbnormalFlag.normal,
    this.confirmed = true,
  });

  final String? itemCode;
  final String itemNameRaw;
  final double? valueNum;
  final String? valueText;
  final String unit;
  final double? refLow;
  final double? refHigh;
  final AbnormalFlag abnormalFlag;

  /// 手录默认已确认；OCR 解析结果应设为 false，待人工确认后再进入趋势图。
  final bool confirmed;
}

class LabReportSummary {
  const LabReportSummary({
    required this.report,
    required this.resultCount,
    required this.abnormalCount,
    required this.unconfirmedCount,
  });

  final LabReport report;
  final int resultCount;
  final int abnormalCount;
  final int unconfirmedCount;

  DateTime get localDateTime =>
      DateTime.fromMillisecondsSinceEpoch(report.reportDate, isUtc: true)
          .add(Duration(minutes: report.tzOffsetMinutes));
}

/// 检验报告与明细项仓储。
class LabReportRepository {
  LabReportRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<String> createReport({
    required String profileId,
    required String title,
    required DateTime reportDate,
    required int tzOffsetMinutes,
    String hospital = '',
    String? visitId,
    String? attachmentId,
    List<LabResultDraft> results = const [],
    String reviewStatus = 'confirmed',
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', '报告标题不能为空');
    }

    return _db.transaction(() async {
      final reportId = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final reportDateMs = reportDate.toUtc().millisecondsSinceEpoch;

      await _db.into(_db.labReports).insert(
            LabReportsCompanion.insert(
              id: reportId,
              profileId: profileId,
              visitId: Value(visitId),
              attachmentId: Value(attachmentId),
              hospital: Value(hospital.trim()),
              reportDate: reportDateMs,
              tzOffsetMinutes: tzOffsetMinutes,
              title: trimmedTitle,
              reviewStatus: Value(reviewStatus),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );

      await _db.enqueueOutbox(
        entityTable: 'lab_reports',
        entityId: reportId,
        operation: SyncOperation.upsert,
        payload: {
          'id': reportId,
          'profile_id': profileId,
          'visit_id': visitId,
          'attachment_id': attachmentId,
          'hospital': hospital.trim(),
          'report_date': reportDateMs,
          'tz_offset_minutes': tzOffsetMinutes,
          'title': trimmedTitle,
          'review_status': reviewStatus,
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );

      for (final item in results) {
        final resultId = _uuid.v4();
        final confirmedAt = item.confirmed ? now : null;
        await _db.into(_db.labResults).insert(
              LabResultsCompanion.insert(
                id: resultId,
                reportId: reportId,
                itemCode: Value(item.itemCode?.trim().isEmpty == true
                    ? null
                    : item.itemCode?.trim()),
                itemNameRaw: item.itemNameRaw.trim(),
                valueNum: Value(item.valueNum),
                valueText: Value(item.valueText?.trim().isEmpty == true
                    ? null
                    : item.valueText?.trim()),
                unit: Value(item.unit.trim()),
                refLow: Value(item.refLow),
                refHigh: Value(item.refHigh),
                abnormalFlag: Value(item.abnormalFlag.code),
                confirmedAt: Value(confirmedAt),
                createdAt: now,
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _db.enqueueOutbox(
          entityTable: 'lab_results',
          entityId: resultId,
          operation: SyncOperation.upsert,
          payload: {
            'id': resultId,
            'report_id': reportId,
            'item_code': item.itemCode,
            'item_name_raw': item.itemNameRaw.trim(),
            'value_num': item.valueNum,
            'value_text': item.valueText,
            'unit': item.unit.trim(),
            'ref_low': item.refLow,
            'ref_high': item.refHigh,
            'abnormal_flag': item.abnormalFlag.code,
            'confirmed_at': confirmedAt,
            'created_at': now,
            'updated_at': now,
            'sync_version': 0,
            'device_id': deviceId,
          },
        );
      }

      return reportId;
    });
  }

  /// 人工确认单条检验结果（OCR 门禁）。
  Future<void> confirmResult(String resultId) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.labResults)
            ..where((t) => t.id.equals(resultId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.labResults)..where((t) => t.id.equals(resultId)))
          .write(
        LabResultsCompanion(
          confirmedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'lab_results',
        entityId: resultId,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': resultId,
          'confirmed_at': now,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }

  /// 监听检验报告摘要列表。
  Stream<List<LabReportSummary>> watchReports(String profileId) {
    const sql =
        'SELECT r.*, '
        '(SELECT COUNT(*) FROM lab_results lr WHERE lr.report_id = r.id AND lr.deleted_at IS NULL) AS result_count, '
        "(SELECT COUNT(*) FROM lab_results lr WHERE lr.report_id = r.id AND lr.deleted_at IS NULL AND lr.abnormal_flag IN ('high','low','critical')) AS abnormal_count, "
        '(SELECT COUNT(*) FROM lab_results lr WHERE lr.report_id = r.id AND lr.deleted_at IS NULL AND lr.confirmed_at IS NULL) AS unconfirmed_count '
        'FROM lab_reports r '
        'WHERE r.profile_id = ? AND r.deleted_at IS NULL '
        'ORDER BY r.report_date DESC';

    return _db
        .customSelect(
          sql,
          variables: [Variable.withString(profileId)],
          readsFrom: {_db.labReports, _db.labResults},
        )
        .watch()
        .map(
          (rows) => rows
              .map(
                (row) => LabReportSummary(
                  report: _db.labReports.map(row.data),
                  resultCount: row.read<int>('result_count'),
                  abnormalCount: row.read<int>('abnormal_count'),
                  unconfirmedCount: row.read<int>('unconfirmed_count'),
                ),
              )
              .toList(),
        );
  }

  Stream<List<LabResult>> watchResults(String reportId) {
    return (_db.select(_db.labResults)
          ..where((t) => t.reportId.equals(reportId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .watch();
  }

  /// 仅返回「已人工确认 + 数值型 + 单位严格一致」的检验项历史趋势，
  /// 避免把不同单位或未确认的 OCR 结果混在一张图上。
  Future<List<({int reportDateMs, int tzOffsetMinutes, double value})>>
      getComparableTrend({
    required String profileId,
    required String itemNameOrCode,
    required String unit,
  }) async {
    const sql =
        'SELECT r.report_date, r.tz_offset_minutes, lr.value_num '
        'FROM lab_results lr '
        'INNER JOIN lab_reports r ON r.id = lr.report_id '
        'WHERE r.profile_id = ? '
        'AND r.deleted_at IS NULL '
        'AND lr.deleted_at IS NULL '
        'AND lr.confirmed_at IS NOT NULL '
        'AND lr.value_num IS NOT NULL '
        'AND lr.unit = ? '
        'AND (lr.item_code = ? OR lr.item_name_raw = ?) '
        'ORDER BY r.report_date ASC';

    final rows = await _db.customSelect(
      sql,
      variables: [
        Variable.withString(profileId),
        Variable.withString(unit),
        Variable.withString(itemNameOrCode),
        Variable.withString(itemNameOrCode),
      ],
    ).get();

    return rows
        .map(
          (row) => (
            reportDateMs: row.read<int>('report_date'),
            tzOffsetMinutes: row.read<int>('tz_offset_minutes'),
            value: row.read<double>('value_num'),
          ),
        )
        .toList();
  }

  Future<void> softDeleteReport(String reportId) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.labReports)
            ..where((t) => t.id.equals(reportId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.labReports)..where((t) => t.id.equals(reportId)))
          .write(
        LabReportsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'lab_reports',
        entityId: reportId,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {
          'id': reportId,
          'deleted_at': now,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }
}
