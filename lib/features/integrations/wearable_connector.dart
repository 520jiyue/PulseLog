/// 穿戴与健康平台可插拔适配层（Phase 6 接口预留，Phase 7 按需接入开源实现）。
enum ConnectorKind { platformApi, fileImport, remoteBridge }

class VitalDraft {
  const VitalDraft({
    required this.metricType,
    required this.value,
    required this.unit,
    required this.recordedAt,
    required this.tzOffsetMinutes,
    required this.externalId,
    this.context,
  });

  final String metricType;
  final double value;
  final String unit;
  final DateTime recordedAt;
  final int tzOffsetMinutes;
  final String externalId;
  final Map<String, Object?>? context;
}

class SleepDraft {
  const SleepDraft({
    required this.startAt,
    required this.endAt,
    required this.startTzOffsetMinutes,
    required this.endTzOffsetMinutes,
    required this.externalId,
    this.isNap = false,
    this.deepMinutes = 0,
    this.lightMinutes = 0,
    this.remMinutes = 0,
    this.awakeMinutes = 0,
    this.sleepScore,
    this.stagesJson,
  });

  final DateTime startAt;
  final DateTime endAt;
  final int startTzOffsetMinutes;
  final int endTzOffsetMinutes;
  final String externalId;
  final bool isNap;
  final int deepMinutes;
  final int lightMinutes;
  final int remMinutes;
  final int awakeMinutes;
  final double? sleepScore;
  final String? stagesJson;
}

class WorkoutDraft {
  const WorkoutDraft({
    required this.activityType,
    required this.startAt,
    required this.tzOffsetMinutes,
    required this.durationSeconds,
    required this.externalId,
    this.distanceMeters,
    this.caloriesKcal,
    this.avgHr,
    this.maxHr,
  });

  final String activityType;
  final DateTime startAt;
  final int tzOffsetMinutes;
  final int durationSeconds;
  final String externalId;
  final double? distanceMeters;
  final double? caloriesKcal;
  final double? avgHr;
  final double? maxHr;
}

class SyncBatch {
  const SyncBatch({
    this.vitals = const [],
    this.sleepSessions = const [],
    this.workouts = const [],
    this.deletedExternalIds = const [],
    this.coverage = const {},
    this.hasMore = false,
    this.nextCursor,
  });

  final List<VitalDraft> vitals;
  final List<SleepDraft> sleepSessions;
  final List<WorkoutDraft> workouts;
  final List<String> deletedExternalIds;
  final Map<String, int> coverage;
  final bool hasMore;
  final String? nextCursor;
}

/// 后续接入 `health` / `health_connector` / `fit_tool` / `gpx` / `open-health-sync` 只需实现该接口。
abstract interface class WearableConnector {
  String get providerKey;
  String get displayName;
  ConnectorKind get kind;

  Future<bool> isAvailable();
  Future<bool> requestAuthorization();
  Future<SyncBatch> fetchSince({String? cursor, DateTime? startTime, DateTime? endTime});
}

/// 预留占位连接器描述（用于数据源中心展示待接入生态）。
class ReservedConnectorSlot {
  const ReservedConnectorSlot({
    required this.providerKey,
    required this.displayName,
    required this.kind,
    required this.referenceProject,
    required this.note,
  });

  final String providerKey;
  final String displayName;
  final ConnectorKind kind;
  final String referenceProject;
  final String note;
}

abstract final class ConnectorRegistry {
  static const reservedSlots = [
    ReservedConnectorSlot(
      providerKey: 'health_connect',
      displayName: 'Android Health Connect',
      kind: ConnectorKind.platformApi,
      referenceProject: 'health / health_connector',
      note: '同步步数、心率、睡眠与运动数据',
    ),
    ReservedConnectorSlot(
      providerKey: 'health_kit',
      displayName: 'Apple HealthKit',
      kind: ConnectorKind.platformApi,
      referenceProject: 'health / health_connector',
      note: 'iOS 系统健康中心自动读取',
    ),
    ReservedConnectorSlot(
      providerKey: 'fit_gpx_import',
      displayName: 'FIT / GPX 运动文件导入',
      kind: ConnectorKind.fileImport,
      referenceProject: 'fit_tool / gpx',
      note: '兼容佳明、高驰轨迹与心率明细',
    ),
    ReservedConnectorSlot(
      providerKey: 'vendor_export',
      displayName: '华为 / Apple / 其他导出包',
      kind: ConnectorKind.fileImport,
      referenceProject: 'vitaloop-app / open-health-sync / health-advisor',
      note: '作为无云直连品牌的离线兜底导入',
    ),
  ];
}
