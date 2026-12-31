import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../app_database.dart';

/// 档案与默认手动数据源初始化仓储（所有写操作原子写入 sync_outbox）。
class ProfileRepository {
  ProfileRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  /// 确保单档案与默认 `manual` 数据源存在，返回 `(profileId, manualSourceId)`。
  Future<({String profileId, String manualSourceId})> ensureDefaults({
    String displayName = '我的健康档案',
  }) async {
    return _db.transaction(() async {
      final deviceId = await _db.getOrCreateDeviceId();
      final now = _db.nowMs();

      var profileId = await _readMeta(AppMetaKeys.activeProfileId);
      UserProfile? profile;
      if (profileId != null) {
        profile = await (_db.select(_db.userProfiles)
              ..where((t) => t.id.equals(profileId!) & t.deletedAt.isNull()))
            .getSingleOrNull();
      }
      if (profile == null) {
        profileId = _uuid.v4();
        await _db.into(_db.userProfiles).insert(
              UserProfilesCompanion.insert(
                id: profileId,
                displayName: displayName,
                createdAt: now,
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _writeMeta(AppMetaKeys.activeProfileId, profileId, now);
        await _db.enqueueOutbox(
          entityTable: 'user_profiles',
          entityId: profileId,
          operation: SyncOperation.upsert,
          payload: {
            'id': profileId,
            'display_name': displayName,
            'created_at': now,
            'updated_at': now,
            'sync_version': 0,
            'device_id': deviceId,
          },
        );
      } else {
        profileId = profile.id;
      }

      var manualSourceId = await _readMeta(AppMetaKeys.manualSourceId);
      DataSource? source;
      if (manualSourceId != null) {
        source = await (_db.select(_db.dataSources)
              ..where((t) => t.id.equals(manualSourceId!) & t.deletedAt.isNull()))
            .getSingleOrNull();
      }
      if (source == null) {
        manualSourceId = _uuid.v4();
        await _db.into(_db.dataSources).insert(
              DataSourcesCompanion.insert(
                id: manualSourceId,
                profileId: profileId,
                providerKey: 'manual',
                displayName: '手动录入',
                priority: const Value(200),
                createdAt: now,
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _writeMeta(AppMetaKeys.manualSourceId, manualSourceId, now);
        await _db.enqueueOutbox(
          entityTable: 'data_sources',
          entityId: manualSourceId,
          operation: SyncOperation.upsert,
          payload: {
            'id': manualSourceId,
            'profile_id': profileId,
            'provider_key': 'manual',
            'display_name': '手动录入',
            'priority': 200,
            'created_at': now,
            'updated_at': now,
            'sync_version': 0,
            'device_id': deviceId,
          },
        );
      } else {
        manualSourceId = source.id;
      }

      return (profileId: profileId, manualSourceId: manualSourceId);
    });
  }

  Future<UserProfile?> getActiveProfile() async {
    final profileId = await _readMeta(AppMetaKeys.activeProfileId);
    if (profileId == null) return null;
    return (_db.select(_db.userProfiles)
          ..where((t) => t.id.equals(profileId) & t.deletedAt.isNull()))
        .getSingleOrNull();
  }

  Stream<UserProfile?> watchActiveProfile(String profileId) {
    return (_db.select(_db.userProfiles)
          ..where((t) => t.id.equals(profileId) & t.deletedAt.isNull()))
        .watchSingleOrNull();
  }

  /// 更新个人基础健康卡（血型、过敏史、慢病、默认身高、紧急联系人）。
  Future<void> updateHealthCard({
    required String profileId,
    required String displayName,
    String? birthDate,
    String? biologicalSex,
    double? defaultHeightCm,
    String? bloodType,
    String allergiesJson = '[]',
    String chronicConditionsJson = '[]',
    String? emergencyContact,
  }) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.userProfiles)
            ..where((t) => t.id.equals(profileId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.userProfiles)..where((t) => t.id.equals(profileId)))
          .write(
        UserProfilesCompanion(
          displayName: Value(displayName.trim()),
          birthDate: Value(birthDate),
          biologicalSex: Value(biologicalSex),
          defaultHeightCm: Value(defaultHeightCm),
          bloodType: Value(bloodType),
          allergiesJson: Value(allergiesJson),
          chronicConditionsJson: Value(chronicConditionsJson),
          emergencyContact: Value(emergencyContact),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'user_profiles',
        entityId: profileId,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': profileId,
          'display_name': displayName.trim(),
          'birth_date': birthDate,
          'biological_sex': biologicalSex,
          'default_height_cm': defaultHeightCm,
          'blood_type': bloodType,
          'allergies_json': allergiesJson,
          'chronic_conditions_json': chronicConditionsJson,
          'emergency_contact': emergencyContact,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }

  Future<String?> _readMeta(String key) async {
    final row = await (_db.select(_db.appMeta)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> _writeMeta(String key, String value, int now) {
    return _db.into(_db.appMeta).insert(
          AppMetaCompanion.insert(key: key, value: value, updatedAt: now),
          mode: InsertMode.insertOrReplace,
        );
  }
}
