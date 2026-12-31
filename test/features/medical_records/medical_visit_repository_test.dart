import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/vault/attachment_cipher.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/features/medical_records/visits/medical_visit_repository.dart';
import 'package:pulse_log/features/medical_records/visits/visit_models.dart';

void main() {
  late AppDatabase db;
  late Directory tempDir;
  late AttachmentVault vault;
  late MedicalVisitRepository repo;
  late String profileId;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pulselog_visits_test_');
    final key = await getOrCreate256BitKey(InMemoryKeyStore(), 'vault_key');
    vault = AttachmentVault(
      Directory(p.join(tempDir.path, 'vault')),
      cipher: AttachmentCipher(key),
    );
    db = AppDatabase(NativeDatabase.memory());
    final defaults = await ProfileRepository(db).ensureDefaults();
    profileId = defaults.profileId;
    repo = MedicalVisitRepository(db, vault);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('病历增改删、中文搜索与类型筛选闭环且写入 outbox', () async {
    final v1 = await repo.createVisit(
      profileId: profileId,
      draft: VisitDraft(
        visitDate: DateTime.utc(2026, 12, 10),
        tzOffsetMinutes: 480,
        hospital: '北京协和医院',
        department: '呼吸内科',
        visitType: VisitType.outpatient,
        chiefComplaint: '咳嗽三天',
        diagnosis: '急性上呼吸道感染',
        tags: const ['呼吸', '复查'],
      ),
    );
    await repo.createVisit(
      profileId: profileId,
      draft: VisitDraft(
        visitDate: DateTime.utc(2026, 12, 20),
        tzOffsetMinutes: 480,
        hospital: '瑞金医院',
        department: '体检中心',
        visitType: VisitType.checkup,
        diagnosis: '年度体检正常',
        tags: const ['体检'],
      ),
    );

    final all = await repo.watchVisits(profileId: profileId).first;
    expect(all.length, equals(2));
    expect(all.first.visit.hospital, equals('瑞金医院'));

    final searchByDiag =
        await repo.watchVisits(profileId: profileId, query: '上呼吸道').first;
    expect(searchByDiag.length, equals(1));
    expect(searchByDiag.first.visit.id, equals(v1));

    final filterCheckup = await repo
        .watchVisits(profileId: profileId, visitType: VisitType.checkup)
        .first;
    expect(filterCheckup.length, equals(1));
    expect(filterCheckup.first.visit.hospital, equals('瑞金医院'));

    await repo.updateVisit(
      visitId: v1,
      draft: VisitDraft(
        visitDate: DateTime.utc(2026, 12, 10),
        tzOffsetMinutes: 480,
        hospital: '北京协和医院',
        department: '呼吸内科',
        visitType: VisitType.followUp,
        diagnosis: '症状已缓解',
        tags: const ['复查'],
      ),
    );

    final updated = await repo.getVisitById(v1);
    expect(updated!.diagnosis, equals('症状已缓解'));
    expect(updated.visitType, equals(VisitType.followUp.code));

    await repo.softDeleteVisit(v1);
    final afterDelete = await repo.watchVisits(profileId: profileId).first;
    expect(afterDelete.length, equals(1));
    expect(await repo.getVisitById(v1), isNull);

    final outbox = await db.listPendingOutbox();
    expect(
      outbox.where((e) => e.entityTable == 'medical_visits').length,
      equals(4), // 2 create + 1 update + 1 delete
    );
  });

  test('重复上传同内容附件复用 Blob 行并加密落盘，软删除病历级联软删除附件', () async {
    final visitId = await repo.createVisit(
      profileId: profileId,
      draft: VisitDraft(
        visitDate: DateTime.utc(2026, 12, 25),
        tzOffsetMinutes: 480,
        hospital: '华山医院',
      ),
    );

    final payload = Uint8List.fromList('模拟检验报告PDF内容'.codeUnits);
    await repo.attachBytes(
      visitId: visitId,
      bytes: payload,
      fileName: 'report_1.pdf',
      mimeType: 'application/pdf',
    );
    await repo.attachBytes(
      visitId: visitId,
      bytes: payload,
      fileName: 'report_copy.pdf',
      mimeType: 'application/pdf',
    );

    final blobs = await db.select(db.blobs).get();
    expect(blobs.length, equals(1));

    final items = await repo.watchAttachments(visitId).first;
    expect(items.length, equals(2));
    expect(await repo.readAttachmentBytes(items.first), equals(payload));

    final summary =
        (await repo.watchVisits(profileId: profileId).first).single;
    expect(summary.attachmentCount, equals(2));

    await repo.softDeleteVisit(visitId);
    final remaining = await repo.watchAttachments(visitId).first;
    expect(remaining, isEmpty);
  });
}
