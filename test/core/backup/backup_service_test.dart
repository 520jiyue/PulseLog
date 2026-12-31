import 'dart:io';
import 'dart:typed_data';

import 'package:pulse_log/features/daily_habits/daily_habits_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pulse_log/core/backup/backup_service.dart';
import 'package:pulse_log/core/backup/data_exporter.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/vault/attachment_cipher.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/features/medical_records/lab_reports/lab_report_repository.dart';
import 'package:pulse_log/features/medical_records/visits/medical_visit_repository.dart';
import 'package:pulse_log/features/medical_records/visits/visit_models.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';

class _FailedWrite extends AttachmentVault {
  _FailedWrite(super.directory);
  @override
  Future<VaultFile> putBytes(Uint8List bytes, {String extension = ''}) async {
    throw const FileSystemException('模拟空间不足');
  }
}

void main() {
  test('加密备份完整往返恢复到新设备密钥并重置同步身份', () async {
    final srcDir = await Directory.systemTemp.createTemp('pulselog_bk_src_');
    final dstDir = await Directory.systemTemp.createTemp('pulselog_bk_dst_');
    try {
      final srcDbFile = File(p.join(srcDir.path, 'pulselog.sqlite'));
      final srcDb = AppDatabase.encrypted(
        srcDbFile,
        Uint8List.fromList(List.generate(32, (i) => 70 + i)),
      );
      final oldVaultKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final srcVault = AttachmentVault(
        Directory(p.join(srcDir.path, 'vault')),
        cipher: AttachmentCipher(oldVaultKey),
      );

      final defaults = await ProfileRepository(srcDb).ensureDefaults();
      final oldDeviceId = await srcDb.getOrCreateDeviceId();

      final visitRepo = MedicalVisitRepository(srcDb, srcVault);
      final visitId = await visitRepo.createVisit(
        profileId: defaults.profileId,
        draft: VisitDraft(
          visitDate: DateTime.utc(2026, 12, 1),
          tzOffsetMinutes: 480,
          hospital: '协和医院',
          diagnosis: '体检复查',
        ),
      );
      final attachPlain = Uint8List.fromList('重要化验单内容-AES测试'.codeUnits);
      await visitRepo.attachBytes(
        visitId: visitId,
        bytes: attachPlain,
        fileName: 'lab.pdf',
        mimeType: 'application/pdf',
      );

      await VitalsRepository(srcDb).recordVital(
        profileId: defaults.profileId,
        sourceId: defaults.manualSourceId,
        metricType: 'weight',
        value: 68.5,
        unit: 'kg',
        recordedAt: DateTime.utc(2026, 12, 5),
        tzOffsetMinutes: 480,
      );

      await LabReportRepository(srcDb).createReport(
        profileId: defaults.profileId,
        title: '血常规',
        reportDate: DateTime.utc(2026, 12, 2),
        tzOffsetMinutes: 480,
        results: const [LabResultDraft(itemNameRaw: '白细胞计数', valueNum: 6.2, unit: '10^9/L')],
      );

      // 测试明文导出
      final exporter = DataExporter(srcDb);
      final jsonText = await exporter.exportJson(profileId: defaults.profileId);
      expect(jsonText, contains('协和医院'));
      final csvText = await exporter.exportVitalsCsv(profileId: defaults.profileId);
      expect(csvText, contains('metric_type'));
      expect(csvText, contains('68.5'));

      // 使用较低迭代数加速单元测试（仍在允许区间 10000..500000 内）
      final backupService = BackupService(kdfIterations: 10000);
      const passphrase = 'StrongPassword#2026';
      await expectLater(
        BackupService(maxUncompressedBytes: 32)
            .exportEncrypted(db: srcDb, vault: srcVault, passphrase: passphrase),
        throwsA(isA<BackupException>()),
      );
      final habits = DailyHabitsRepository(srcDb);
      await habits.recordWater(
        profileId: defaults.profileId,
        amountMl: 300,
        recordedAt: DateTime(2026, 5, 12, 10),
      );
      await habits.recordMeal(
        profileId: defaults.profileId,
        mealType: MealType.unknown,
        summary: '鸡蛋',
        timePrecision: 'date',
        recordedAt: DateTime(2026, 5, 12),
      );
      final envelope = await backupService.exportEncrypted(
        db: srcDb,
        vault: srcVault,
        passphrase: passphrase,
      );
      final blob = await srcDb.select(srcDb.blobs).getSingle();
      await srcVault.resolveSafe(blob.vaultRelPath).delete();
      await expectLater(
        backupService.exportEncrypted(db: srcDb, vault: srcVault, passphrase: passphrase),
        throwsA(isA<BackupException>()),
      );
      await srcDb.close();

      // 错误口令必须被拒绝
      await expectLater(
        backupService.inspectBackup(envelope: envelope, passphrase: 'WrongPassword#123'),
        throwsA(isA<BackupException>()),
      );

      // 篡改文件头（AAD 保护）必须被拒绝
      final tamperedHeader = Uint8List.fromList(envelope);
      tamperedHeader[8] ^= 0x01;
      await expectLater(
        backupService.inspectBackup(envelope: tamperedHeader, passphrase: passphrase),
        throwsA(isA<BackupException>()),
      );

      // 预览摘要
      final preview = await backupService.inspectBackup(envelope: envelope, passphrase: passphrase);
      expect(preview.dailyCount, 2);
      expect(preview.firstDay, '2026-05-12');
      expect(preview.visitCount, equals(1));
      expect(preview.vitalCount, equals(1));
      expect(preview.labReportCount, equals(1));
      expect(preview.attachmentCount, equals(1));

      // 恢复到使用全新硬件密钥的目标设备
      final dstDbFile = File(p.join(dstDir.path, 'pulselog.sqlite'));
      final newVaultKey = Uint8List.fromList(List<int>.generate(32, (i) => 200 - i));
      final dstVault = AttachmentVault(
        Directory(p.join(dstDir.path, 'vault')),
        cipher: AttachmentCipher(newVaultKey),
      );

      final key = Uint8List.fromList(List.generate(32, (i) => 100 + i));
      final previous = AppDatabase.encrypted(dstDbFile, key);
      final previousProfile = await ProfileRepository(previous).ensureDefaults();
      await previous.close();
      await expectLater(
        backupService.restoreInto(
          envelope: envelope,
          passphrase: passphrase,
          targetDbFile: dstDbFile,
          targetVault: _FailedWrite(dstDir),
          targetDbKey: key,
        ),
        throwsA(isA<FileSystemException>()),
      );
      final recovered = AppDatabase.encrypted(dstDbFile, key);
      expect(
        (await recovered.select(recovered.userProfiles).getSingle()).id,
        previousProfile.profileId,
      );
      await DailyHabitsRepository(recovered)
          .recordWater(profileId: previousProfile.profileId, amountMl: 200);
      await recovered.close();
      await backupService.restoreInto(
        envelope: envelope,
        passphrase: passphrase,
        targetDbFile: dstDbFile,
        targetVault: dstVault,
        targetDbKey: Uint8List.fromList(List.generate(32, (i) => 100 + i)),
      );

      final rollback = AppDatabase.encrypted(File('${dstDbFile.path}.previous'), key);
      try {
        expect((await rollback.select(rollback.waterLogs).getSingle()).amountMl, 200);
        expect(
          (await rollback.select(rollback.userProfiles).getSingle()).id,
          previousProfile.profileId,
        );
      } finally {
        await rollback.close();
      }
      final dstDb = AppDatabase.encrypted(
        dstDbFile,
        Uint8List.fromList(List.generate(32, (i) => 100 + i)),
      );
      try {
        expect((await dstDb.select(dstDb.mealLogs).getSingle()).timePrecision, 'date');
        expect((await dstDb.select(dstDb.waterLogs).getSingle()).amountMl, 300);
        final newDeviceId = await dstDb.getOrCreateDeviceId();
        expect(newDeviceId, isNot(equals(oldDeviceId)));
        expect(await dstDb.listPendingOutbox(), isEmpty);
        expect(await dstDb.select(dstDb.sourceSyncStates).get(), isEmpty);

        final dstVisitRepo = MedicalVisitRepository(dstDb, dstVault);
        final visits = await dstVisitRepo.watchVisits(profileId: defaults.profileId).first;
        expect(visits.length, equals(1));
        expect(visits.single.visit.hospital, equals('协和医院'));

        final atts = await dstVisitRepo.watchAttachments(visitId).first;
        expect(atts.length, equals(1));
        // 新设备用新密钥解密附件仍能还原明文
        expect(await dstVisitRepo.readAttachmentBytes(atts.single), equals(attachPlain));
      } finally {
        await dstDb.close();
      }
    } finally {
      if (await srcDir.exists()) await srcDir.delete(recursive: true);
      if (await dstDir.exists()) await dstDir.delete(recursive: true);
    }
  });
}
