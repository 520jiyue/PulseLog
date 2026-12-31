import 'dart:convert';

import 'package:drift/drift.dart';

import 'dart:io';

import 'package:drift/native.dart';

import '../security/key_store.dart';

import 'package:uuid/uuid.dart';

import 'default_metrics.dart';
import 'tables.dart';

part 'app_database.g.dart';

/// 同步队列操作类型。
abstract final class SyncOperation {
  static const upsert = 'upsert';
  static const delete = 'delete';
}

/// 同步队列状态。
abstract final class OutboxStatus {
  static const pending = 'pending';
  static const inFlight = 'in_flight';
  static const synced = 'synced';
  static const conflict = 'conflict';
  static const failed = 'failed';
}

/// 本机元数据键。
abstract final class AppMetaKeys {
  static const deviceId = 'device_id';
  static const activeProfileId = 'active_profile_id';
  static const manualSourceId = 'manual_source_id';
  static const dailyWaterGoalMl = 'daily_water_goal_ml';
  static const aiProviderKind = 'ai_provider_kind';
  static const aiBaseUrl = 'ai_base_url';
  static const aiModelName = 'ai_model_name';
  static const aiSaveMealPhotos = 'ai_save_meal_photos';
  static const aiShareDailySummary = 'ai_share_daily_summary';
}

/// 可注入时钟，方便单元测试控制 UTC 时间戳。
typedef ClockNowMs = int Function();

int _defaultClockNowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

const _uuid = Uuid();

@DriftDatabase(
  tables: [
    AppMeta,
    UserProfiles,
    MetricDefinitions,
    MedicalVisits,
    Blobs,
    MedicalAttachments,
    LabReports,
    LabResults,
    Medications,
    FollowUps,
    DataSources,
    SourceSyncStates,
    VitalRecords,
    SleepSessions,
    WorkoutRecords,
    WaterLogs,
    MealLogs,
    AgentConversations,
    AgentMessages,
    SyncOutbox,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor, {ClockNowMs? clockNowMs}) : _nowMs = clockNowMs ?? _defaultClockNowMs;

  /// 生产/开发设备端打开本地 SQLite 数据库。
  factory AppDatabase.encrypted(File file, Uint8List key) {
    if (key.length != 32) throw ArgumentError('数据库密钥无效');
    final hex = keyBytesToHex(key);
    return AppDatabase(
      NativeDatabase.createInBackground(
        file,
        setup: (connection) {
          if (connection.select('PRAGMA cipher_version').isEmpty) throw StateError('当前环境缺少加密数据库支持');
          connection.execute("PRAGMA key = \"x'$hex'\"");
          connection.execute('PRAGMA temp_store = MEMORY');
          connection.select('SELECT count(*) FROM sqlite_master');
        },
      ),
    );
  }

  // SQLCipher 在独立文件中重建快照，导出密钥与设备密钥分离。
  Future<void> exportCipher(File destination, Uint8List key) async {
    if (key.length != 32 || await destination.exists()) throw StateError('无效的快照参数');
    if ((await customSelect('PRAGMA cipher_version').get()).isEmpty) throw StateError('缺少加密数据库支持');
    final path = destination.path.replaceAll("'", "''");
    final sqlKey = "\"x'${keyBytesToHex(key)}'\"";
    await exclusively(() async {
      await customStatement("ATTACH DATABASE '$path' AS snapshot KEY $sqlKey");
      try {
        await customSelect("SELECT sqlcipher_export('snapshot')").get();
        await customStatement('PRAGMA snapshot.user_version = $schemaVersion');
      } finally {
        await customStatement('DETACH DATABASE snapshot');
      }
    });
  }

  final ClockNowMs _nowMs;

  @override
  int get schemaVersion => 4;

  int nowMs() => _nowMs();

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _createIndexes();
      await _seedMetricDefinitions();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(waterLogs);
        await m.createTable(mealLogs);
      }
      if (from >= 2 && from < 4) await m.addColumn(mealLogs, mealLogs.timePrecision);
      if (from < 3) {
        if (from == 2) await m.addColumn(mealLogs, mealLogs.photoBlobId);
        await m.createTable(agentConversations);
        await m.createTable(agentMessages);
        await _createIndexes();
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      // 确保升级或打开时字典与索引完整。
      await _createIndexes();
      await _seedMetricDefinitions();
    },
  );

  Future<void> _seedMetricDefinitions() async {
    await batch((b) {
      b.insertAllOnConflictUpdate(metricDefinitions, defaultMetricDefinitions());
    });
  }

  Future<void> _createIndexes() async {
    // 外部导入幂等唯一索引（仅对非空 external_id 生效，手录同刻多条不受影响）。
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_vitals_source_metric_ext '
      'ON vital_records (source_id, metric_type, external_id) '
      'WHERE external_id IS NOT NULL',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_sleep_source_ext '
      'ON sleep_sessions (source_id, external_id) '
      'WHERE external_id IS NOT NULL',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_workout_source_ext '
      'ON workout_records (source_id, external_id) '
      'WHERE external_id IS NOT NULL',
    );

    for (final table in ['water_logs', 'meal_logs', 'vital_records']) {
      await customStatement(
        'CREATE INDEX IF NOT EXISTS idx_${table}_local ON $table(profile_id,(recorded_at + tz_offset_minutes * 60000)) WHERE deleted_at IS NULL',
      );
    }
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_vitals_recent '
      'ON vital_records(profile_id, recorded_at DESC, measurement_group_id) '
      'WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_sleep_local '
      'ON sleep_sessions(profile_id,(end_at + end_offset_minutes * 60000)) WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_workouts_local '
      'ON workout_records(profile_id,(start_at + tz_offset_minutes * 60000)) WHERE deleted_at IS NULL',
    );
    // 高频查询索引。
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_visits_profile_date '
      'ON medical_visits (profile_id, visit_date DESC) '
      'WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_vitals_profile_metric_time '
      'ON vital_records (profile_id, metric_type, recorded_at DESC) '
      'WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_sleep_profile_end '
      'ON sleep_sessions (profile_id, end_at DESC) '
      'WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_workouts_profile_start '
      'ON workout_records (profile_id, start_at DESC) '
      'WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_water_profile_time '
      'ON water_logs (profile_id, recorded_at DESC) '
      'WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_meals_profile_time '
      'ON meal_logs (profile_id, recorded_at DESC) '
      'WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_outbox_status_seq '
      'ON sync_outbox (status, next_retry_at, seq)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_agent_messages_conv_time '
      'ON agent_messages (conversation_id, created_at ASC)',
    );
  }

  /// 读取或初始化本机 device_id（UUID v4）。
  Future<String> getOrCreateDeviceId() async {
    final existing = await (select(
      appMeta,
    )..where((t) => t.key.equals(AppMetaKeys.deviceId))).getSingleOrNull();
    if (existing != null) return existing.value;

    final newId = _uuid.v4();
    await into(appMeta).insert(
      AppMetaCompanion.insert(key: AppMetaKeys.deviceId, value: newId, updatedAt: nowMs()),
      mode: InsertMode.insertOrReplace,
    );
    return newId;
  }

  /// 在同一事务内追加一条同步变更记录。
  Future<int> enqueueOutbox({
    required String entityTable,
    required String entityId,
    required String operation,
    required Map<String, Object?> payload,
    int baseVersion = 0,
    String? operationId,
  }) {
    return into(syncOutbox).insert(
      SyncOutboxCompanion.insert(
        operationId: operationId ?? _uuid.v4(),
        baseVersion: Value(baseVersion),
        status: const Value(OutboxStatus.pending),
        entityTable: entityTable,
        entityId: entityId,
        operation: operation,
        payloadJson: jsonEncode(payload),
        createdAt: nowMs(),
      ),
    );
  }

  /// 读取当前待发送的 outbox 条目（按 seq 升序）。
  Future<List<SyncOutboxData>> listPendingOutbox({int limit = 100}) {
    final now = nowMs();
    return (select(syncOutbox)
          ..where(
            (t) =>
                t.status.equals(OutboxStatus.pending) &
                (t.nextRetryAt.isNull() | t.nextRetryAt.isSmallerOrEqualValue(now)),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.seq)])
          ..limit(limit))
        .get();
  }

  /// 恢复备份后必须调用：重建本机身份并清空旧队列，禁止直接重放旧 outbox。
  Future<void> resetLocalSyncIdentityAfterRestore() async {
    await transaction(() async {
      await delete(syncOutbox).go();
      await delete(sourceSyncStates).go();
      final newDeviceId = _uuid.v4();
      await into(appMeta).insert(
        AppMetaCompanion.insert(key: AppMetaKeys.deviceId, value: newDeviceId, updatedAt: nowMs()),
        mode: InsertMode.insertOrReplace,
      );
    });
  }
}

/// 小米首次成功同步后，演示来源不再参与个人体征、睡眠及运动查询。
extension PersonalSources on AppDatabase {
  Expression<bool> personalSource(Expression<String> source, String profile) {
    final demos = selectOnly(dataSources)
      ..addColumns([dataSources.id])
      ..where(dataSources.profileId.equals(profile) & dataSources.providerKey.equals('demo_seed'));
    final synced = selectOnly(dataSources)
      ..join([innerJoin(sourceSyncStates, sourceSyncStates.sourceId.equalsExp(dataSources.id))])
      ..addColumns([dataSources.id])
      ..where(
        dataSources.profileId.equals(profile) &
            dataSources.deletedAt.isNull() &
            (dataSources.providerKey.equals('xiaomi_mi_fitness') |
                dataSources.providerKey.like('xiaomi_mi_fitness:%')) &
            sourceSyncStates.lastSyncAt.isNotNull(),
      );
    return notExistsQuery(synced) | source.isNotInQuery(demos);
  }
}
