import 'package:drift/drift.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';

/// 饮品类型。
enum DrinkType {
  water('water', '白水', Icons.water_drop_outlined),
  tea('tea', '茶', Icons.emoji_food_beverage_outlined),
  coffee('coffee', '咖啡', Icons.coffee_outlined),
  other('other', '其他饮品', Icons.local_drink_outlined);

  const DrinkType(this.code, this.label, this.icon);

  final String code;
  final String label;
  final IconData icon;

  static DrinkType fromCode(String code) =>
      DrinkType.values.firstWhere((e) => e.code == code, orElse: () => DrinkType.water);
}

/// 餐次类型。
enum MealType {
  breakfast('breakfast', '早餐', Icons.free_breakfast_outlined),
  lunch('lunch', '午餐', Icons.lunch_dining_outlined),
  dinner('dinner', '晚餐', Icons.dinner_dining_outlined),
  snack('snack', '加餐', Icons.cookie_outlined),
  unknown('unknown', '未指定', Icons.restaurant_outlined);

  const MealType(this.code, this.label, this.icon);

  final String code;
  final String label;
  final IconData icon;

  static MealType fromCode(String code) =>
      MealType.values.firstWhere((e) => e.code == code, orElse: () => MealType.unknown);
}

DateTime _toLocalDate(int utcMs, int tzOffsetMinutes) {
  final dt = DateTime.fromMillisecondsSinceEpoch(
    utcMs,
    isUtc: true,
  ).add(Duration(minutes: tzOffsetMinutes));
  return DateTime(dt.year, dt.month, dt.day);
}

DateTime waterLocalTime(WaterLog log) => DateTime.fromMillisecondsSinceEpoch(
  log.recordedAt,
  isUtc: true,
).add(Duration(minutes: log.tzOffsetMinutes));

DateTime mealLocalTime(MealLog log) => DateTime.fromMillisecondsSinceEpoch(
  log.recordedAt,
  isUtc: true,
).add(Duration(minutes: log.tzOffsetMinutes));

/// 计算指定本地日期的喝水总量（ml）。
int sumWaterForDay(List<WaterLog> logs, DateTime localDay) {
  final target = DateTime(localDay.year, localDay.month, localDay.day);
  var total = 0;
  for (final l in logs) {
    if (_toLocalDate(l.recordedAt, l.tzOffsetMinutes) == target) {
      total += l.amountMl;
    }
  }
  return total;
}

/// 计算指定本地日期的饮食记录与已知热量总和。
({List<MealLog> meals, double totalCalories, bool hasCalories}) summarizeMealsForDay(
  List<MealLog> logs,
  DateTime localDay,
) {
  final target = DateTime(localDay.year, localDay.month, localDay.day);
  final dayMeals = logs
      .where((l) => _toLocalDate(l.recordedAt, l.tzOffsetMinutes) == target)
      .toList();
  var totalCal = 0.0;
  var hasCal = false;
  for (final m in dayMeals) {
    if (m.caloriesKcal != null) {
      totalCal += m.caloriesKcal!;
      hasCal = true;
    }
  }
  return (meals: dayMeals, totalCalories: totalCal, hasCalories: hasCal);
}

/// 喝水与饮食高频日常记录仓储。
class DailyHabitsRepository {
  DailyHabitsRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();
  // Virtual local timestamps use the offset recorded for each row, not the current device timezone.
  Expression<bool> _localRange(DateTime day, int days) {
    final end = DateTime.utc(day.year, day.month, day.day + 1);
    const local = CustomExpression<int>('(recorded_at + tz_offset_minutes * 60000)');
    return local.isBiggerOrEqualValue(end.subtract(Duration(days: days)).millisecondsSinceEpoch) &
        local.isSmallerThanValue(end.millisecondsSinceEpoch);
  }

  Stream<List<({DateTime day, bool water})>> watchActivityDays(String profileId) {
    return _db
        .customSelect(
          """
      SELECT DISTINCT (recorded_at + tz_offset_minutes * 60000) / 86400000 AS day,1 AS water
      FROM water_logs WHERE profile_id=? AND deleted_at IS NULL
      UNION ALL
      SELECT DISTINCT (recorded_at + tz_offset_minutes * 60000) / 86400000 AS day,0 AS water
      FROM meal_logs WHERE profile_id=? AND deleted_at IS NULL
    """,
          variables: [Variable.withString(profileId), Variable.withString(profileId)],
          readsFrom: {_db.waterLogs, _db.mealLogs},
        )
        .watch()
        .map(
          (rows) => rows
              .map(
                (r) => (
                  day: DateTime.fromMillisecondsSinceEpoch(
                    r.read<int>('day') * 86400000,
                    isUtc: true,
                  ),
                  water: r.read<int>('water') == 1,
                ),
              )
              .toList(),
        );
  }

  static const defaultWaterGoalMl = 2000;

  Future<int> getWaterGoalMl() async {
    final row = await (_db.select(
      _db.appMeta,
    )..where((t) => t.key.equals(AppMetaKeys.dailyWaterGoalMl))).getSingleOrNull();
    return int.tryParse(row?.value ?? '') ?? defaultWaterGoalMl;
  }

  Stream<int> watchWaterGoalMl() {
    return (_db.select(_db.appMeta)..where((t) => t.key.equals(AppMetaKeys.dailyWaterGoalMl)))
        .watchSingleOrNull()
        .map((row) => int.tryParse(row?.value ?? '') ?? defaultWaterGoalMl);
  }

  Future<void> setWaterGoalMl(int goalMl) async {
    if (goalMl <= 0) {
      throw ArgumentError.value(goalMl, 'goalMl', '喝水目标必须大于 0');
    }
    await _db
        .into(_db.appMeta)
        .insert(
          AppMetaCompanion.insert(
            key: AppMetaKeys.dailyWaterGoalMl,
            value: goalMl.toString(),
            updatedAt: _db.nowMs(),
          ),
          mode: InsertMode.insertOrReplace,
        );
  }

  Future<String> recordWater({
    required String profileId,
    required int amountMl,
    DrinkType drinkType = DrinkType.water,
    DateTime? recordedAt,
    int? tzOffsetMinutes,
    String note = '',
  }) async {
    if (amountMl <= 0) {
      throw ArgumentError.value(amountMl, 'amountMl', '饮水量必须大于 0');
    }
    return _db.transaction(() async {
      final id = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final dt = recordedAt ?? DateTime.now();
      final utcMs = dt.toUtc().millisecondsSinceEpoch;
      final tz = tzOffsetMinutes ?? dt.timeZoneOffset.inMinutes;

      await _db
          .into(_db.waterLogs)
          .insert(
            WaterLogsCompanion.insert(
              id: id,
              profileId: profileId,
              amountMl: amountMl,
              drinkType: Value(drinkType.code),
              recordedAt: utcMs,
              tzOffsetMinutes: tz,
              note: Value(note.trim()),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );
      await _db.enqueueOutbox(
        entityTable: 'water_logs',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'amount_ml': amountMl,
          'drink_type': drinkType.code,
          'recorded_at': utcMs,
          'tz_offset_minutes': tz,
          'note': note.trim(),
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );
      return id;
    });
  }

  Future<void> softDeleteWater(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.waterLogs,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.waterLogs)..where((t) => t.id.equals(id))).write(
        WaterLogsCompanion(deletedAt: Value(now), updatedAt: Value(now), deviceId: Value(deviceId)),
      );
      await _db.enqueueOutbox(
        entityTable: 'water_logs',
        entityId: id,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {'id': id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
      );
    });
  }

  /// 以有记录的当地日期分页，避免在同日中途截断，导致合计偏小。
  Stream<List<WaterLog>> watchRecentWaterDays(String profileId, {required int days}) {
    assert(days > 0);
    final t = _db.waterLogs;
    const local = CustomExpression<int>('(recorded_at + tz_offset_minutes * 60000)');
    const midnight = CustomExpression<int>(
      "strftime('%s', (recorded_at + tz_offset_minutes * 60000) / 1000.0, "
      "'unixepoch', 'start of day') * 1000",
    );
    final active = t.profileId.equals(profileId) & t.deletedAt.isNull();
    final oldest = _db.selectOnly(t, distinct: true)
      ..addColumns([midnight])
      ..where(active)
      ..orderBy([OrderingTerm.desc(midnight)])
      ..limit(1, offset: days - 1);
    final since = coalesce<int>([subqueryExpression<int>(oldest), const Constant(-8640000000000000)]);
    return (_db.select(t)
          ..where((_) => active & local.isBiggerOrEqual(since))
          ..orderBy([(_) => OrderingTerm.desc(local), (_) => OrderingTerm.desc(t.id)]))
        .watch();
  }

  Stream<List<WaterLog>> watchWaterLogs(
    String profileId, {
    DateTime? day,
    int days = 1,
    int? limit,
  }) {
    final query = _db.select(_db.waterLogs)
      ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)]);
    if (day != null) query.where((t) => _localRange(day, days));
    if (limit != null) query.limit(limit);
    return query.watch();
  }

  Future<String> recordMeal({
    required String profileId,
    required MealType mealType,
    String timePrecision = 'exact',
    required String summary,
    double? caloriesKcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    String? photoBlobId,
    DateTime? recordedAt,
    int? tzOffsetMinutes,
    String note = '',
  }) async {
    final trimmed = summary.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(summary, 'summary', '请填写吃了什么');
    }
    return _db.transaction(() async {
      final id = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final dt = recordedAt ?? DateTime.now();
      final utcMs = dt.toUtc().millisecondsSinceEpoch;
      final tz = tzOffsetMinutes ?? dt.timeZoneOffset.inMinutes;

      await _db
          .into(_db.mealLogs)
          .insert(
            MealLogsCompanion.insert(
              id: id,
              profileId: profileId,
              mealType: mealType.code,
              timePrecision: Value(timePrecision),
              summary: trimmed,
              caloriesKcal: Value(caloriesKcal),
              proteinG: Value(proteinG),
              carbsG: Value(carbsG),
              fatG: Value(fatG),
              photoBlobId: Value(photoBlobId),
              recordedAt: utcMs,
              tzOffsetMinutes: tz,
              note: Value(note.trim()),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );
      await _db.enqueueOutbox(
        entityTable: 'meal_logs',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'meal_type': mealType.code,
          'time_precision': timePrecision,
          'summary': trimmed,
          'calories_kcal': caloriesKcal,
          'protein_g': proteinG,
          'carbs_g': carbsG,
          'fat_g': fatG,
          'photo_blob_id': photoBlobId,
          'recorded_at': utcMs,
          'tz_offset_minutes': tz,
          'note': note.trim(),
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );
      return id;
    });
  }

  Future<void> softDeleteMeal(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.mealLogs,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.mealLogs)..where((t) => t.id.equals(id))).write(
        MealLogsCompanion(deletedAt: Value(now), updatedAt: Value(now), deviceId: Value(deviceId)),
      );
      await _db.enqueueOutbox(
        entityTable: 'meal_logs',
        entityId: id,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {'id': id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
      );
    });
  }

  Future<void> restoreWater(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.waterLogs,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.waterLogs)..where((t) => t.id.equals(id))).write(
        WaterLogsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'water_logs',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': id,
          'profile_id': existing.profileId,
          'amount_ml': existing.amountMl,
          'drink_type': existing.drinkType,
          'recorded_at': existing.recordedAt,
          'tz_offset_minutes': existing.tzOffsetMinutes,
          'note': existing.note,
          'created_at': existing.createdAt,
          'updated_at': now,
          'deleted_at': null,
          'sync_version': existing.syncVersion,
          'device_id': deviceId,
        },
      );
    });
  }

  Future<void> restoreMeal(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.mealLogs,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.mealLogs)..where((t) => t.id.equals(id))).write(
        MealLogsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'meal_logs',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': id,
          'profile_id': existing.profileId,
          'meal_type': existing.mealType,
          'time_precision': existing.timePrecision,
          'summary': existing.summary,
          'calories_kcal': existing.caloriesKcal,
          'protein_g': existing.proteinG,
          'carbs_g': existing.carbsG,
          'fat_g': existing.fatG,
          'photo_blob_id': existing.photoBlobId,
          'recorded_at': existing.recordedAt,
          'tz_offset_minutes': existing.tzOffsetMinutes,
          'note': existing.note,
          'created_at': existing.createdAt,
          'updated_at': now,
          'deleted_at': null,
          'sync_version': existing.syncVersion,
          'device_id': deviceId,
        },
      );
    });
  }

  Stream<List<MealLog>> watchMealLogs(String profileId, {DateTime? day, int days = 1, int? limit}) {
    final query = _db.select(_db.mealLogs)
      ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull())
      ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)]);
    if (day != null) query.where((t) => _localRange(day, days));
    if (limit != null) query.limit(limit);
    return query.watch();
  }
}
