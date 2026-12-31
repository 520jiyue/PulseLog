import 'package:drift/drift.dart';

/// 同步友好业务表公共元数据字段。
///
/// 所有可同步业务表统一使用 UUID v4 主键、UTC 毫秒时间戳、软删除与修订版本，
/// 便于后期对接 Rust 多端同步服务端。
mixin SyncColumns on Table {
  TextColumn get id => text()();

  /// UTC 毫秒时间戳。
  IntColumn get createdAt => integer()();

  /// UTC 毫秒时间戳。
  IntColumn get updatedAt => integer()();

  /// 软删除时间戳（UTC 毫秒），null 表示未删除。
  IntColumn get deletedAt => integer().nullable()();

  /// 服务端确认或本地递增的实体版本号。
  IntColumn get syncVersion => integer().withDefault(const Constant(0))();

  /// 创建/最近修改该行的设备标识（UUID v4）。
  TextColumn get deviceId => text()();

  @override
  Set<Column> get primaryKey => {id};
}
