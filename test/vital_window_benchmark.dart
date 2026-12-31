import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';

void main() {
  test('今日体征与最近 30 次体重，内存 SQLite', () async {
    for (final days in [7, 365, 1095]) {
      final db = AppDatabase(NativeDatabase.memory());

      final d = await ProfileRepository(db).ensureDefaults();
      final repo = VitalsRepository(db);
      final id = d.profileId;
      final day = DateTime.utc(2026, 11, 15);
      final start = day.millisecondsSinceEpoch;
      final end = start + 86400000;

      // 每天 96 条模拟血氧和 1 条体重，选取倒数第二天以覆盖未来数据截断。
      await db.customStatement(
        """
 WITH RECURSIVE seq(n) AS (VALUES(0) UNION ALL SELECT n+1 FROM seq WHERE n+1 < ?)
 INSERT INTO vital_records(id,profile_id,source_id,metric_type,value_num,unit,recorded_at,tz_offset_minutes,created_at,updated_at,device_id)
 SELECT 'r'||n,?,?, CASE WHEN n%97=96 THEN 'weight' ELSE 'spo2' END, CASE WHEN n%97=96 THEN 70 ELSE 98 END,
 CASE WHEN n%97=96 THEN 'kg' ELSE '%' END, ?+(n/97)*86400000+(n%97)*890000,480,0,0,'fixture' FROM seq
 """,
        [days * 97, id, d.manualSourceId, start - 28800000 - (days - 2) * 86400000],
      );
      Future<List<String>> baseline() async {
        final all = await repo.watchAllVitals(id).first;
        final weights =
            all
                .where(
                  (r) => r.metricType == 'weight' && r.recordedAt + r.tzOffsetMinutes * 60000 < end,
                )
                .toList()
              ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
        final logs = all.where((r) {
          final at = r.recordedAt + r.tzOffsetMinutes * 60000;
          return at >= start && at < end;
        });
        return [...logs.map((v) => v.id), ...weights.reversed.take(30).map((v) => v.id)];
      }

      final expected = await baseline();
      expect(expected.length, 97 + (days - 1).clamp(0, 30));
      Future<List<String>> window() async {
        final result = await Future.wait([
          repo.watchTimeline(id, day: day).first,
          repo.watchWeightTrend(id, day).first,
        ]);
        return [
          for (final group in result)
            for (final r in group) r.id,
        ];
      }

      // 每轮重新订阅，首轮预热不计时。校验顺序和 ID，不将设备相关的耗时作为断言。
      final tasks = {'full': baseline, 'window': window};
      for (final e in tasks.entries) {
        final samples = <int>[];
        for (var j = 0; j < 10; j++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          final timer = Stopwatch()..start();
          final actual = await e.value();
          timer.stop();
          expect(actual, orderedEquals(expected));
          if (j > 0) samples.add(timer.elapsedMicroseconds);
        }
        samples.sort();
        // ignore: avoid_print
        print('$days days, ${e.key} median ${samples[4]} us  $samples');
      }
      await db.close();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
