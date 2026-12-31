import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/backup/data_exporter.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';

void main() {
  test('CSV 将可能解释为公式的外部文本按字面值导出，原始备注和数字保持不变', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final defaults = await ProfileRepository(db).ensureDefaults();
    const notes = ['=1+1', '+12', '-12', '@tag', '＝1', '普通,备注"示例'];
    for (final (i, note) in notes.indexed) {
      await VitalsRepository(db).recordVital(
        profileId: defaults.profileId,
        sourceId: defaults.manualSourceId,
        metricType: 'weight',
        value: 68.5,
        unit: 'kg',
        recordedAt: DateTime.utc(2026, 12, 5, 10, i),
        tzOffsetMinutes: -60,
        note: note,
      );
    }
    final csv = await DataExporter(db).exportVitalsCsv(profileId: defaults.profileId);
    final rows = csv.trimRight().split('\n').skip(1).toList();
    expect(rows.length, notes.length);
    for (var i = 0; i < notes.length - 1; i++) {
      expect(rows[i], endsWith(",'${notes[i]}"));
      expect(rows[i], contains(',-60,weight,68.5,kg,'));
    }
    expect(rows.last, endsWith(',"普通,备注""示例"'));
    expect((await db.select(db.vitalRecords).get()).map((r) => r.note), unorderedEquals(notes));
  });
}
