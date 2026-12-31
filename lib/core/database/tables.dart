import 'package:drift/drift.dart';

import 'sync_columns.dart';

/// 本机私有元数据表（不同步到云端，也不进入备份中的设备身份）。
class AppMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}

/// 个人健康档案表（首版单档案，所有业务记录按 profileId 隔离）。
class UserProfiles extends Table with SyncColumns {
  TextColumn get displayName => text()();

  /// ISO-8601 日期字符串（YYYY-MM-DD），可空。
  TextColumn get birthDate => text().nullable()();

  TextColumn get biologicalSex => text().nullable()();
  RealColumn get defaultHeightCm => real().nullable()();
  TextColumn get bloodType => text().nullable()();
  TextColumn get allergiesJson => text().withDefault(const Constant('[]'))();
  TextColumn get chronicConditionsJson => text().withDefault(const Constant('[]'))();
  TextColumn get emergencyContact => text().nullable()();
}

/// 指标定义字典表（管理单位、精度与展示类型）。
class MetricDefinitions extends Table {
  TextColumn get code => text()();
  TextColumn get displayName => text()();

  /// 例如: body, cardiovascular, metabolic, respiratory
  TextColumn get category => text()();
  TextColumn get canonicalUnit => text()();
  IntColumn get decimalPlaces => integer().withDefault(const Constant(1))();

  /// 例如: line, paired_bp, discrete
  TextColumn get displayKind => text().withDefault(const Constant('line'))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {code};
}

/// 病历就诊记录表。
class MedicalVisits extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();

  /// 就诊时间（UTC 毫秒）。
  IntColumn get visitDate => integer()();

  /// 当地时区相对 UTC 的偏移分钟数（如东八区 +480）。
  IntColumn get tzOffsetMinutes => integer()();

  TextColumn get hospital => text()();
  TextColumn get department => text().withDefault(const Constant(''))();
  TextColumn get doctorName => text().withDefault(const Constant(''))();

  /// outpatient / emergency / inpatient / checkup / follow_up
  TextColumn get visitType => text().withDefault(const Constant('outpatient'))();
  TextColumn get chiefComplaint => text().withDefault(const Constant(''))();
  TextColumn get diagnosis => text().withDefault(const Constant(''))();
  TextColumn get notes => text().withDefault(const Constant(''))();
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();
}

/// 内容寻址文件对象表（与附件引用解耦，避免误删回收）。
class Blobs extends Table with SyncColumns {
  TextColumn get sha256 => text().unique()();
  TextColumn get vaultRelPath => text()();
  IntColumn get byteSize => integer()();
}

/// 病历附件引用表（指向 Blobs，可被多条记录或安全回收策略管理）。
class MedicalAttachments extends Table with SyncColumns {
  TextColumn get visitId => text().references(MedicalVisits, #id)();
  TextColumn get blobId => text().references(Blobs, #id)();

  /// report / prescription / imaging / receipt / other
  TextColumn get category => text().withDefault(const Constant('report'))();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  IntColumn get fileSize => integer()();
  TextColumn get ocrText => text().nullable()();
}

/// 结构化检验报告表。
class LabReports extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();
  TextColumn get visitId => text().nullable().references(MedicalVisits, #id)();
  TextColumn get attachmentId => text().nullable().references(MedicalAttachments, #id)();
  TextColumn get hospital => text().withDefault(const Constant(''))();
  IntColumn get reportDate => integer()();
  IntColumn get tzOffsetMinutes => integer()();
  TextColumn get title => text()();

  /// draft / confirmed
  TextColumn get reviewStatus => text().withDefault(const Constant('confirmed'))();
}

/// 检验报告明细项（数值或文本并存，保留原报告参考区间）。
class LabResults extends Table with SyncColumns {
  TextColumn get reportId => text().references(LabReports, #id)();
  TextColumn get itemCode => text().nullable()();
  TextColumn get itemNameRaw => text()();
  RealColumn get valueNum => real().nullable()();
  TextColumn get valueText => text().nullable()();
  TextColumn get unit => text().withDefault(const Constant(''))();
  RealColumn get refLow => real().nullable()();
  RealColumn get refHigh => real().nullable()();

  /// normal / high / low / critical / unknown
  TextColumn get abnormalFlag => text().withDefault(const Constant('unknown'))();

  /// OCR 结果需人工确认后写入 confirmedAt，才能进入趋势分析。
  IntColumn get confirmedAt => integer().nullable()();
}

/// 用药记录表（区分历史处方与当前用药，替代 medications_json 双写）。
class Medications extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();
  TextColumn get visitId => text().nullable().references(MedicalVisits, #id)();
  TextColumn get name => text()();
  TextColumn get dosage => text().withDefault(const Constant(''))();
  TextColumn get frequency => text().withDefault(const Constant(''))();
  IntColumn get startDate => integer()();
  IntColumn get endDate => integer().nullable()();

  /// active / completed / stopped
  TextColumn get status => text().withDefault(const Constant('active'))();
  TextColumn get note => text().withDefault(const Constant(''))();
}

/// 复查计划与提醒表。
class FollowUps extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();
  TextColumn get visitId => text().nullable().references(MedicalVisits, #id)();
  IntColumn get dueDate => integer()();
  TextColumn get content => text()();

  /// pending / done / cancelled
  TextColumn get reminderStatus => text().withDefault(const Constant('pending'))();
}

/// 可同步的数据来源元数据表（不包含本机游标或凭据）。
class DataSources extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();

  /// manual / health_connect / health_kit / xiaomi_export / huawei_export / garmin_fit / open_health_sync
  TextColumn get providerKey => text()();
  TextColumn get displayName => text()();

  /// 跨源去重统计优先级，数值越大优先级越高。
  IntColumn get priority => integer().withDefault(const Constant(100))();
  TextColumn get configJson => text().withDefault(const Constant('{}'))();
}

/// 本机来源同步游标状态表（仅本地保存，不进 sync_outbox，防止多端互相覆盖）。
class SourceSyncStates extends Table {
  TextColumn get sourceId => text().references(DataSources, #id)();

  /// vitals / sleep / workouts
  TextColumn get recordType => text()();
  TextColumn get lastSyncCursor => text().nullable()();
  IntColumn get lastSyncAt => integer().nullable()();

  /// idle / syncing / error / cursor_expired
  TextColumn get status => text().withDefault(const Constant('idle'))();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column> get primaryKey => {sourceId, recordType};
}

/// 基础体征记录表（血压用 measurementGroupId 成组；血糖用 contextJson 记录餐前/餐后）。
class VitalRecords extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();
  TextColumn get sourceId => text().references(DataSources, #id)();
  TextColumn get measurementGroupId => text().nullable()();
  TextColumn get contextJson => text().nullable()();
  TextColumn get metricType => text().references(MetricDefinitions, #code)();
  RealColumn get valueNum => real()();
  TextColumn get unit => text()();
  IntColumn get recordedAt => integer()();
  IntColumn get tzOffsetMinutes => integer()();

  /// 外部来源记录 ID；手录为 null（允许同一时刻多条手录）。
  TextColumn get externalId => text().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

/// 睡眠记录表（主睡眠与午睡分离，按醒来地日期归日）。
class SleepSessions extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();
  TextColumn get sourceId => text().references(DataSources, #id)();
  IntColumn get startAt => integer()();
  IntColumn get endAt => integer()();
  IntColumn get tzOffsetMinutes => integer()();
  IntColumn get endOffsetMinutes => integer()();

  /// main / nap
  TextColumn get sleepType => text().withDefault(const Constant('main'))();
  IntColumn get totalMinutes => integer()();
  IntColumn get deepMinutes => integer().withDefault(const Constant(0))();
  IntColumn get lightMinutes => integer().withDefault(const Constant(0))();
  IntColumn get remMinutes => integer().withDefault(const Constant(0))();
  IntColumn get awakeMinutes => integer().withDefault(const Constant(0))();
  RealColumn get sleepScore => real().nullable()();
  TextColumn get stagesJson => text().nullable()();
  TextColumn get externalId => text().nullable()();
}

/// 运动记录表。
class WorkoutRecords extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();
  TextColumn get sourceId => text().references(DataSources, #id)();
  TextColumn get activityType => text()();
  IntColumn get startAt => integer()();
  IntColumn get endAt => integer().nullable()();
  IntColumn get tzOffsetMinutes => integer()();
  IntColumn get durationSeconds => integer()();
  RealColumn get distanceMeters => real().nullable()();
  RealColumn get caloriesKcal => real().nullable()();
  RealColumn get avgHr => real().nullable()();
  RealColumn get maxHr => real().nullable()();
  TextColumn get routeRelPath => text().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get externalId => text().nullable()();
}

/// 喝水打卡记录表（高频日常域）。
class WaterLogs extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();
  IntColumn get amountMl => integer()();

  /// water / tea / coffee / other
  TextColumn get drinkType => text().withDefault(const Constant('water'))();
  IntColumn get recordedAt => integer()();
  IntColumn get tzOffsetMinutes => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

/// 饮食记录表（高频日常域；热量与三大营养素均为选填）。
class MealLogs extends Table with SyncColumns {
  TextColumn get profileId => text().references(UserProfiles, #id)();

  /// breakfast / lunch / dinner / snack
  TextColumn get mealType => text()();
  // date = 未提供时间，period = 时段预填，exact = 用户明确指定。
  TextColumn get timePrecision => text().withDefault(const Constant('exact'))();
  TextColumn get summary => text()();
  RealColumn get caloriesKcal => real().nullable()();
  RealColumn get proteinG => real().nullable()();
  RealColumn get carbsG => real().nullable()();
  RealColumn get fatG => real().nullable()();
  TextColumn get photoBlobId => text().nullable().references(Blobs, #id)();
  IntColumn get recordedAt => integer()();
  IntColumn get tzOffsetMinutes => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
}

/// AI 助手本地会话表（仅本地持久化，不存 API Key，不默认进 sync_outbox）。
class AgentConversations extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text().references(UserProfiles, #id)();
  TextColumn get title => text().withDefault(const Constant('新对话'))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// AI 助手本地消息与结构化草稿卡状态表。
class AgentMessages extends Table {
  TextColumn get id => text()();
  TextColumn get conversationId => text().references(AgentConversations, #id)();

  /// user / assistant / system
  TextColumn get role => text()();
  TextColumn get content => text()();
  TextColumn get imageBlobId => text().nullable().references(Blobs, #id)();

  /// 可选结构化草稿列表 JSON（包含 pending / confirmed / discarded 状态）。
  TextColumn get draftsJson => text().nullable()();
  TextColumn get modelName => text().nullable()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// 本地待同步变更队列（仅本地维护，恢复备份后需清空并重建同步基线）。
class SyncOutbox extends Table {
  IntColumn get seq => integer().autoIncrement()();
  TextColumn get operationId => text().unique()();
  IntColumn get baseVersion => integer().withDefault(const Constant(0))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  IntColumn get nextRetryAt => integer().nullable()();
  TextColumn get lastError => text().nullable()();

  /// pending / in_flight / synced / conflict / failed
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get entityTable => text()();
  TextColumn get entityId => text()();

  /// upsert / delete
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  IntColumn get createdAt => integer()();
  IntColumn get syncedAt => integer().nullable()();
}
