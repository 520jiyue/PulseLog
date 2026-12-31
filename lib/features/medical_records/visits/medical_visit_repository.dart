import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../../core/vault/attachment_vault.dart';
import 'visit_models.dart';

/// 病历档案与附件仓储。
///
/// 所有增删改都在 SQLite 事务内同步写入 `sync_outbox`，软删除保留数据行供后续同步与恢复。
class MedicalVisitRepository {
  MedicalVisitRepository(this._db, this._vault);

  final AppDatabase _db;
  final AttachmentVault _vault;
  static const _uuid = Uuid();

  /// 实时监听病历列表（支持中文关键词搜索、就诊类型与标签筛选）。
  Stream<List<VisitSummary>> watchVisits({
    required String profileId,
    String query = '',
    VisitType? visitType,
    String? tag,
  }) {
    final sql = StringBuffer(
      'SELECT v.*, '
      '(SELECT COUNT(*) FROM medical_attachments a '
      ' WHERE a.visit_id = v.id AND a.deleted_at IS NULL) AS attachment_count '
      'FROM medical_visits v '
      'WHERE v.profile_id = ? AND v.deleted_at IS NULL ',
    );
    final variables = <Variable<Object>>[Variable.withString(profileId)];
    if (visitType != null) {
      sql.write('AND v.visit_type = ? ');
      variables.add(Variable.withString(visitType.code));
    }
    sql.write('ORDER BY v.visit_date DESC');

    final trimmedQuery = query.trim().toLowerCase();
    final trimmedTag = tag?.trim();

    return _db
        .customSelect(
          sql.toString(),
          variables: variables,
          readsFrom: {_db.medicalVisits, _db.medicalAttachments},
        )
        .watch()
        .map((rows) {
      final result = <VisitSummary>[];
      for (final row in rows) {
        final visit = _db.medicalVisits.map(row.data);
        if (trimmedTag != null && trimmedTag.isNotEmpty) {
          if (!decodeTags(visit.tagsJson).contains(trimmedTag)) continue;
        }
        if (trimmedQuery.isNotEmpty) {
          final haystack = [
            visit.hospital,
            visit.department,
            visit.doctorName,
            visit.chiefComplaint,
            visit.diagnosis,
            visit.notes,
            decodeTags(visit.tagsJson).join(' '),
          ].join('\n').toLowerCase();
          if (!haystack.contains(trimmedQuery)) continue;
        }
        result.add(
          VisitSummary(
            visit: visit,
            attachmentCount: row.read<int>('attachment_count'),
          ),
        );
      }
      return result;
    });
  }

  /// 获取单条病历。
  Future<MedicalVisit?> getVisitById(String visitId) {
    return (_db.select(_db.medicalVisits)
          ..where((t) => t.id.equals(visitId) & t.deletedAt.isNull()))
        .getSingleOrNull();
  }

  /// 监听单条病历及其活跃附件。
  Stream<List<VisitAttachmentItem>> watchAttachments(String visitId) {
    final query = _db.select(_db.medicalAttachments).join([
      innerJoin(
        _db.blobs,
        _db.blobs.id.equalsExp(_db.medicalAttachments.blobId),
      ),
    ])
      ..where(
        _db.medicalAttachments.visitId.equals(visitId) &
            _db.medicalAttachments.deletedAt.isNull(),
      )
      ..orderBy([OrderingTerm.desc(_db.medicalAttachments.createdAt)]);

    return query.watch().map(
          (rows) => rows
              .map(
                (row) => VisitAttachmentItem(
                  attachment: row.readTable(_db.medicalAttachments),
                  blob: row.readTable(_db.blobs),
                ),
              )
              .toList(),
        );
  }

  /// 新建病历记录。
  Future<String> createVisit({
    required String profileId,
    required VisitDraft draft,
  }) async {
    final hospital = draft.hospital.trim();
    if (hospital.isEmpty) {
      throw ArgumentError.value(draft.hospital, 'hospital', '医院名称不能为空');
    }

    return _db.transaction(() async {
      final id = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final visitDateMs = draft.visitDate.toUtc().millisecondsSinceEpoch;
      final tagsJson = encodeTags(draft.tags);

      await _db.into(_db.medicalVisits).insert(
            MedicalVisitsCompanion.insert(
              id: id,
              profileId: profileId,
              visitDate: visitDateMs,
              tzOffsetMinutes: draft.tzOffsetMinutes,
              hospital: hospital,
              department: Value(draft.department.trim()),
              doctorName: Value(draft.doctorName.trim()),
              visitType: Value(draft.visitType.code),
              chiefComplaint: Value(draft.chiefComplaint.trim()),
              diagnosis: Value(draft.diagnosis.trim()),
              notes: Value(draft.notes.trim()),
              tagsJson: Value(tagsJson),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );

      await _db.enqueueOutbox(
        entityTable: 'medical_visits',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'visit_date': visitDateMs,
          'tz_offset_minutes': draft.tzOffsetMinutes,
          'hospital': hospital,
          'department': draft.department.trim(),
          'doctor_name': draft.doctorName.trim(),
          'visit_type': draft.visitType.code,
          'chief_complaint': draft.chiefComplaint.trim(),
          'diagnosis': draft.diagnosis.trim(),
          'notes': draft.notes.trim(),
          'tags_json': tagsJson,
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );

      return id;
    });
  }

  /// 更新已有病历。
  Future<void> updateVisit({
    required String visitId,
    required VisitDraft draft,
  }) async {
    final hospital = draft.hospital.trim();
    if (hospital.isEmpty) {
      throw ArgumentError.value(draft.hospital, 'hospital', '医院名称不能为空');
    }

    await _db.transaction(() async {
      final existing = await getVisitById(visitId);
      if (existing == null) {
        throw StateError('病历不存在或已删除: $visitId');
      }

      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final visitDateMs = draft.visitDate.toUtc().millisecondsSinceEpoch;
      final tagsJson = encodeTags(draft.tags);

      await (_db.update(_db.medicalVisits)..where((t) => t.id.equals(visitId)))
          .write(
        MedicalVisitsCompanion(
          visitDate: Value(visitDateMs),
          tzOffsetMinutes: Value(draft.tzOffsetMinutes),
          hospital: Value(hospital),
          department: Value(draft.department.trim()),
          doctorName: Value(draft.doctorName.trim()),
          visitType: Value(draft.visitType.code),
          chiefComplaint: Value(draft.chiefComplaint.trim()),
          diagnosis: Value(draft.diagnosis.trim()),
          notes: Value(draft.notes.trim()),
          tagsJson: Value(tagsJson),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );

      await _db.enqueueOutbox(
        entityTable: 'medical_visits',
        entityId: visitId,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': visitId,
          'profile_id': existing.profileId,
          'visit_date': visitDateMs,
          'tz_offset_minutes': draft.tzOffsetMinutes,
          'hospital': hospital,
          'department': draft.department.trim(),
          'doctor_name': draft.doctorName.trim(),
          'visit_type': draft.visitType.code,
          'chief_complaint': draft.chiefComplaint.trim(),
          'diagnosis': draft.diagnosis.trim(),
          'notes': draft.notes.trim(),
          'tags_json': tagsJson,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }

  /// 软删除病历及其关联附件引用（Blob 文件保留给回收周期与同步确认）。
  Future<void> softDeleteVisit(String visitId) async {
    await _db.transaction(() async {
      final existing = await getVisitById(visitId);
      if (existing == null) return;

      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.medicalVisits)..where((t) => t.id.equals(visitId)))
          .write(
        MedicalVisitsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );

      await _db.enqueueOutbox(
        entityTable: 'medical_visits',
        entityId: visitId,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {
          'id': visitId,
          'deleted_at': now,
          'updated_at': now,
          'device_id': deviceId,
        },
      );

      final attachments = await (_db.select(_db.medicalAttachments)
            ..where((t) => t.visitId.equals(visitId) & t.deletedAt.isNull()))
          .get();

      for (final a in attachments) {
        await (_db.update(_db.medicalAttachments)
              ..where((t) => t.id.equals(a.id)))
            .write(
          MedicalAttachmentsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            deviceId: Value(deviceId),
          ),
        );
        await _db.enqueueOutbox(
          entityTable: 'medical_attachments',
          entityId: a.id,
          operation: SyncOperation.delete,
          baseVersion: a.syncVersion,
          payload: {
            'id': a.id,
            'deleted_at': now,
            'updated_at': now,
            'device_id': deviceId,
          },
        );
      }
    });
  }

  /// 添加附件：写入内容寻址保险库（自动去重 + 若启用 cipher 则静态加密），并记录 Blob 与附件引用。
  Future<String> attachBytes({
    required String visitId,
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    AttachmentCategory category = AttachmentCategory.report,
  }) async {
    final ext = p.extension(fileName);
    final vaultFile = await _vault.putBytes(bytes, extension: ext);

    return _db.transaction(() async {
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      // 复用已有 Blob 或创建新 Blob 记录。
      var blob = await (_db.select(_db.blobs)
            ..where((t) => t.sha256.equals(vaultFile.sha256Hex)))
          .getSingleOrNull();

      if (blob == null) {
        final blobId = _uuid.v4();
        await _db.into(_db.blobs).insert(
              BlobsCompanion.insert(
                id: blobId,
                sha256: vaultFile.sha256Hex,
                vaultRelPath: vaultFile.relativePath,
                byteSize: vaultFile.byteSize,
                createdAt: now,
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _db.enqueueOutbox(
          entityTable: 'blobs',
          entityId: blobId,
          operation: SyncOperation.upsert,
          payload: {
            'id': blobId,
            'sha256': vaultFile.sha256Hex,
            'vault_rel_path': vaultFile.relativePath,
            'byte_size': vaultFile.byteSize,
            'created_at': now,
            'updated_at': now,
            'sync_version': 0,
            'device_id': deviceId,
          },
        );
        blob = await (_db.select(_db.blobs)
              ..where((t) => t.id.equals(blobId)))
            .getSingle();
      }

      final attachmentId = _uuid.v4();
      await _db.into(_db.medicalAttachments).insert(
            MedicalAttachmentsCompanion.insert(
              id: attachmentId,
              visitId: visitId,
              blobId: blob.id,
              category: Value(category.code),
              fileName: fileName,
              mimeType: mimeType,
              fileSize: vaultFile.byteSize,
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );

      await _db.enqueueOutbox(
        entityTable: 'medical_attachments',
        entityId: attachmentId,
        operation: SyncOperation.upsert,
        payload: {
          'id': attachmentId,
          'visit_id': visitId,
          'blob_id': blob.id,
          'category': category.code,
          'file_name': fileName,
          'mime_type': mimeType,
          'file_size': vaultFile.byteSize,
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );

      return attachmentId;
    });
  }

  /// 软删除单条附件引用（不立即物理删除 Blob 文件）。
  Future<void> removeAttachment(String attachmentId) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.medicalAttachments)
            ..where((t) => t.id.equals(attachmentId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;

      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.medicalAttachments)
            ..where((t) => t.id.equals(attachmentId)))
          .write(
        MedicalAttachmentsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'medical_attachments',
        entityId: attachmentId,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {
          'id': attachmentId,
          'deleted_at': now,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }

  /// 读取附件解密后的明文字节。
  Future<Uint8List> readAttachmentBytes(VisitAttachmentItem item) {
    return _vault.readBytes(item.blob.vaultRelPath);
  }
}
