import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/features/medical_records/lab_reports/lab_report_repository.dart';
import 'package:pulse_log/features/vitals/vital_models.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';

void main() {
  test('computeHistoricalBmi 按称重当时已知最近身高计算，无身高时不推算', () {
    final bmi = computeHistoricalBmi(
      heights: const [
        HeightSample(recordedAtMs: 200, heightCm: 170),
        HeightSample(recordedAtMs: 400, heightCm: 175),
      ],
      weights: const [
        WeightSample(recordedAtMs: 100, tzOffsetMinutes: 480, weightKg: 65), // 无已知身高，应跳过
        WeightSample(recordedAtMs: 250, tzOffsetMinutes: 480, weightKg: 68), // 使用 170cm
        WeightSample(recordedAtMs: 500, tzOffsetMinutes: 480, weightKg: 70), // 使用 175cm
      ],
    );

    expect(bmi.length, equals(2));
    expect(bmi[0].heightCm, equals(170));
    expect(bmi[0].bmi, closeTo(23.5, 0.1));
    expect(bmi[1].heightCm, equals(175));
    expect(bmi[1].bmi, closeTo(22.9, 0.1));
  });

  test('downsamplePoints 保留首尾与极端值且不超过上限', () {
    final raw = List<TrendPoint>.generate(
      500,
      (i) => TrendPoint(
        timestampMs: i * 1000,
        tzOffsetMinutes: 480,
        value: i == 250 ? 999.0 : (i % 10).toDouble(),
      ),
    );
    final sampled = downsamplePoints(raw, maxPoints: 60);
    expect(sampled.length, lessThanOrEqualTo(60));
    expect(sampled.first.timestampMs, equals(raw.first.timestampMs));
    expect(sampled.last.timestampMs, equals(raw.last.timestampMs));
    expect(sampled.any((p) => p.value == 999.0), isTrue);
  });

  test('血压成组写入与整组软删除，且检验趋势严格过滤单位与人工确认状态', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final defaults = await ProfileRepository(db).ensureDefaults();
      final vitalsRepo = VitalsRepository(db);
      final labRepo = LabReportRepository(db);

      final groupId = await vitalsRepo.recordBloodPressure(
        profileId: defaults.profileId,
        sourceId: defaults.manualSourceId,
        systolic: 122,
        diastolic: 78,
        recordedAt: DateTime.utc(2026, 12, 10),
        tzOffsetMinutes: 480,
      );
      var rows = await vitalsRepo.watchAllVitals(defaults.profileId).first;
      expect(rows.length, equals(2));
      expect(rows.every((r) => r.measurementGroupId == groupId), isTrue);

      await vitalsRepo.softDeleteBloodPressureGroup(groupId);
      rows = await vitalsRepo.watchAllVitals(defaults.profileId).first;
      expect(rows, isEmpty);

      // 创建 3 条同名检验项：1 条已确认 mmol/L，1 条单位不同 mg/dL，1 条未确认 OCR 草稿
      await labRepo.createReport(
        profileId: defaults.profileId,
        title: '生化1',
        reportDate: DateTime.utc(2026, 12, 1),
        tzOffsetMinutes: 480,
        results: const [
          LabResultDraft(
            itemCode: 'GLU',
            itemNameRaw: '空腹血糖',
            valueNum: 5.1,
            unit: 'mmol/L',
            confirmed: true,
          ),
        ],
      );
      final r2Id = await labRepo.createReport(
        profileId: defaults.profileId,
        title: '生化2-OCR草稿',
        reportDate: DateTime.utc(2026, 12, 15),
        tzOffsetMinutes: 480,
        results: const [
          LabResultDraft(
            itemCode: 'GLU',
            itemNameRaw: '空腹血糖',
            valueNum: 5.6,
            unit: 'mmol/L',
            confirmed: false,
          ),
          LabResultDraft(
            itemCode: 'GLU',
            itemNameRaw: '空腹血糖',
            valueNum: 98,
            unit: 'mg/dL',
            confirmed: true,
          ),
        ],
      );

      // 确认前仅返回 1 条 mmol/L 已确认数据
      var trend = await labRepo.getComparableTrend(
        profileId: defaults.profileId,
        itemNameOrCode: 'GLU',
        unit: 'mmol/L',
      );
      expect(trend.length, equals(1));
      expect(trend.first.value, equals(5.1));

      // 人工确认 OCR 结果后，trend 增加到 2 条（mg/dL 仍被隔离）
      final r2Items = await labRepo.watchResults(r2Id).first;
      final unconfirmed = r2Items.firstWhere((e) => e.confirmedAt == null);
      await labRepo.confirmResult(unconfirmed.id);

      trend = await labRepo.getComparableTrend(
        profileId: defaults.profileId,
        itemNameOrCode: 'GLU',
        unit: 'mmol/L',
      );
      expect(trend.length, equals(2));
      expect(trend.last.value, equals(5.6));
    } finally {
      await db.close();
    }
  });
}
