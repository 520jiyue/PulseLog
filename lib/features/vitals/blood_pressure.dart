import '../../core/database/app_database.dart';
import 'vital_models.dart';

List<BloodPressureGroup> groupBloodPressures(List<VitalRecord> rows) {
  final map = <String, ({VitalRecord? sys, VitalRecord? dia})>{};
  for (final r in rows) {
    final gid = r.measurementGroupId;
    if (gid == null || gid.isEmpty || r.deletedAt != null) continue;
    if (r.metricType != 'systolic_bp' && r.metricType != 'diastolic_bp') {
      continue;
    }
    final prev = map[gid] ?? (sys: null, dia: null);
    map[gid] = r.metricType == 'systolic_bp' ? (sys: r, dia: prev.dia) : (sys: prev.sys, dia: r);
  }

  final list = <BloodPressureGroup>[];
  for (final e in map.entries) {
    if (e.value.sys == null || e.value.dia == null) continue;
    final sys = e.value.sys!;
    final dia = e.value.dia!;
    if (sys.recordedAt != dia.recordedAt ||
        sys.profileId != dia.profileId ||
        sys.sourceId != dia.sourceId ||
        sys.unit != 'mmHg' ||
        dia.unit != 'mmHg') {
      continue;
    }
    list.add(
      BloodPressureGroup(
        groupId: e.key,
        recordedAtMs: sys.recordedAt,
        tzOffsetMinutes: sys.tzOffsetMinutes,
        systolic: sys.valueNum,
        diastolic: e.value.dia!.valueNum,
        sourceId: sys.sourceId,
        note: sys.note,
      ),
    );
  }
  list.sort((a, b) => b.recordedAtMs.compareTo(a.recordedAtMs));
  return list;
}
