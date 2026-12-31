import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as crypto;
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../vault/attachment_vault.dart';

/// 备份清单摘要信息（供恢复前预览）。
class BackupPreview {
  const BackupPreview({
    required this.formatVersion,
    required this.schemaVersion,
    required this.appVersion,
    required this.createdAtMs,
    this.dailyCount = 0,
    this.firstDay,
    this.lastDay,
    required this.visitCount,
    required this.vitalCount,
    required this.labReportCount,
    required this.attachmentCount,
    required this.missingAttachmentCount,
    required this.totalAttachmentBytes,
  });

  final int formatVersion;
  final int schemaVersion;
  final String appVersion;
  final int createdAtMs;
  final int dailyCount;
  final String? firstDay, lastDay;
  final int visitCount;
  final int vitalCount;
  final int labReportCount;
  final int attachmentCount;
  final int missingAttachmentCount;
  final int totalAttachmentBytes;

  DateTime get createdAtUtc => DateTime.fromMillisecondsSinceEpoch(createdAtMs, isUtc: true);
}

/// 备份文件头异常 / 校验失败。
class BackupException implements Exception {
  const BackupException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 加密备份包 (`.pulselog`) 引擎。
///
/// 二进制格式：
/// - Header (39 bytes, 同时作为 AES-256-GCM 的 AAD):
///   `magic("PLBK", 4B) + formatVersion(u16 BE) + kdfId(u8=1:PBKDF2-HMAC-SHA256) + iterations(u32 BE) + salt(16B) + nonce(12B)`
/// - Payload: AES-256-GCM 密文 + 16B authentication tag，明文为包含
///   `manifest.json`、`pulselog.sqlite` 与 `vault/<rel_path>`（明文，恢复时由目标设备重新加密）的 ZIP。
class BackupService {
  BackupService({
    this.kdfIterations = 120000,
    this.maxUncompressedBytes = 256 * 1024 * 1024,
    this.appVersion = '1.0.0',
  });

  static final _magic = <int>[0x50, 0x4C, 0x42, 0x4B]; // "PLBK"
  static const formatVersion = 2;
  static const _kdfPbkdf2Sha256 = 1;
  static const _saltLength = 16;
  static const _nonceLength = 12;
  static const _macLength = 16;
  static const _headerLength = 4 + 2 + 1 + 4 + _saltLength + _nonceLength; // 39
  static const _minAllowedIterations = 10000;
  static const _maxAllowedIterations = 500000;
  static const _sqliteHeader = 'SQLite format 3\u0000';

  final int kdfIterations;
  final int maxUncompressedBytes;
  final String appVersion;

  /// 导出加密备份包字节。
  Future<Uint8List> exportEncrypted({
    required AppDatabase db,
    required AttachmentVault vault,
    required String passphrase,
  }) async {
    _validatePassphrase(passphrase);

    final tempDir = await Directory.systemTemp.createTemp('pulselog_backup_');
    try {
      // 快照使用一次性密钥。密钥随清单仅存在于已认证的加密包中。
      final snapshotFile = File(p.join(tempDir.path, 'pulselog.sqlite'));
      final random = Random.secure();
      final snapshotKey = Uint8List.fromList(List.generate(32, (_) => random.nextInt(256)));
      await db.exportCipher(snapshotFile, snapshotKey);
      final frozen = AppDatabase.encrypted(snapshotFile, snapshotKey);
      late List<Blob> blobs;
      final counts = <String, int>{};
      String? firstDay, lastDay;
      try {
        for (final table in [
          'medical_visits',
          'vital_records',
          'lab_reports',
          'water_logs',
          'meal_logs',
          'sleep_sessions',
          'workout_records',
        ]) {
          final row = await frozen
              .customSelect('SELECT COUNT(*) AS n FROM $table WHERE deleted_at IS NULL')
              .getSingle();
          counts[table] = row.read<int>('n');
        }
        final range = await frozen.customSelect("""
          SELECT min(day) AS first_day,max(day) AS last_day FROM (
          SELECT date(recorded_at/1000+tz_offset_minutes*60,'unixepoch') AS day FROM water_logs WHERE deleted_at IS NULL
          UNION ALL SELECT date(recorded_at/1000+tz_offset_minutes*60,'unixepoch') FROM meal_logs WHERE deleted_at IS NULL
          UNION ALL SELECT date(end_at/1000+end_offset_minutes*60,'unixepoch') FROM sleep_sessions WHERE deleted_at IS NULL
          UNION ALL SELECT date(start_at/1000+tz_offset_minutes*60,'unixepoch') FROM workout_records WHERE deleted_at IS NULL)
          """).getSingle();
        firstDay = range.readNullable<String>('first_day');
        lastDay = range.readNullable<String>('last_day');
        blobs = await (frozen.select(frozen.blobs)..where((b) => b.deletedAt.isNull())).get();
        await frozen.delete(frozen.syncOutbox).go();
        await frozen.delete(frozen.sourceSyncStates).go();
      } finally {
        await frozen.close();
      }
      var size = await snapshotFile.length();
      if (size > maxUncompressedBytes) throw const BackupException('数据库超过备份体积上限');
      final dbBytes = await snapshotFile.readAsBytes();
      final dbSha = sha256.convert(dbBytes).toString();

      final archive = Archive();
      final manifestAttachments = <Map<String, Object?>>[];

      for (final blob in blobs) {
        final safeRel = _normalizeArchivePath(blob.vaultRelPath);
        if (!await vault.exists(safeRel)) {
          throw const BackupException('附件缺失，无法创建完整备份');
        }
        if ((size += blob.byteSize) > maxUncompressedBytes) {
          throw const BackupException('附件总量超过备份体积上限');
        }
        final clearBytes = await vault.readBytes(safeRel);
        final actualSha = sha256.convert(clearBytes).toString();
        if (actualSha != blob.sha256 || clearBytes.length != blob.byteSize) {
          throw const BackupException('附件与快照不一致');
        }
        manifestAttachments.add({
          'rel_path': safeRel,
          'sha256': actualSha,
          'byte_size': clearBytes.length,
        });
        archive.addFile(ArchiveFile('vault/$safeRel', clearBytes.length, clearBytes));
      }

      final manifest = <String, Object?>{
        'format_version': formatVersion,
        'schema_version': db.schemaVersion,
        'app_version': appVersion,
        'created_at': DateTime.now().toUtc().millisecondsSinceEpoch,
        'db_sha256': dbSha,
        'snapshot_key': base64Encode(snapshotKey),
        'first_day': firstDay,
        'last_day': lastDay,
        'db_byte_size': dbBytes.length,
        'counts': {
          'visits': counts['medical_visits'],
          'vitals': counts['vital_records'],
          'lab_reports': counts['lab_reports'],
          'attachments': manifestAttachments.length,
          'missing_attachments': 0,
          'daily':
              counts['water_logs']! +
              counts['meal_logs']! +
              counts['sleep_sessions']! +
              counts['workout_records']!,
        },
        'attachments': manifestAttachments,
      };

      final manifestBytes = utf8.encode(jsonEncode(manifest));
      if (size + manifestBytes.length > maxUncompressedBytes) {
        throw const BackupException('备份解压体积超过安全上限');
      }
      archive
        ..addFile(ArchiveFile('manifest.json', manifestBytes.length, manifestBytes))
        ..addFile(ArchiveFile('pulselog.sqlite', dbBytes.length, dbBytes));

      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));

      // 3. 构造认证文件头并用 AES-256-GCM 加密。
      final rng = Random.secure();
      final salt = Uint8List.fromList(List<int>.generate(_saltLength, (_) => rng.nextInt(256)));
      final nonce = Uint8List.fromList(List<int>.generate(_nonceLength, (_) => rng.nextInt(256)));
      final header = _buildHeader(
        formatVersion: formatVersion,
        kdfId: _kdfPbkdf2Sha256,
        iterations: kdfIterations,
        salt: salt,
        nonce: nonce,
      );

      final key = await _deriveKey(passphrase, salt, kdfIterations);
      final aes = crypto.AesGcm.with256bits();
      final box = await aes.encrypt(zipBytes, secretKey: key, nonce: nonce, aad: header);

      final out = BytesBuilder(copy: false)
        ..add(header)
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      return out.toBytes();
    } finally {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    }
  }

  /// 仅解密并校验备份包清单，供恢复前预览（不修改任何本机文件）。
  Future<BackupPreview> inspectBackup({
    required Uint8List envelope,
    required String passphrase,
  }) async {
    final extracted = await _decryptAndExtractValidated(envelope, passphrase);
    return extracted.preview;
  }

  /// 完整恢复备份：
  /// 1. 解密校验全部 SHA-256 与 SQLite `PRAGMA integrity_check` 到临时目录；
  /// 2. 替换目标数据库文件并由 [targetVault] 用当前设备密钥重新加密全部附件；
  /// 3. 调用 `resetLocalSyncIdentityAfterRestore()` 清空旧同步队列与游标并重建 `device_id`；
  /// 4. 切换前失败保留原库，切换时保留经校验的加密副本。
  Future<BackupPreview> restoreInto({
    required Uint8List envelope,
    required String passphrase,
    required File targetDbFile,
    required AttachmentVault targetVault,
    required Uint8List targetDbKey,
  }) async {
    final extracted = await _decryptAndExtractValidated(envelope, passphrase);
    if (extracted.preview.missingAttachmentCount > 0) throw const BackupException('备份缺少附件，已停止恢复');
    await targetDbFile.parent.create(recursive: true);
    final tempDir = await targetDbFile.parent.createTemp('pulselog_restore_');
    final staged = File(p.join(tempDir.path, 'checked.sqlite'));
    final replacement = File(p.join(tempDir.path, 'replacement.sqlite'));
    try {
      await staged.writeAsBytes(extracted.dbBytes, flush: true);
      final checkDb = extracted.snapshotKey == null
          ? AppDatabase(NativeDatabase(staged))
          : AppDatabase.encrypted(staged, extracted.snapshotKey!);
      try {
        if ((await checkDb.customSelect('PRAGMA integrity_check').getSingle()).data.values.first !=
                'ok' ||
            (await checkDb.customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
          throw const BackupException('备份数据库校验失败');
        }
        await checkDb.resetLocalSyncIdentityAfterRestore();
        final blobs = await (checkDb.select(
          checkDb.blobs,
        )..where((b) => b.deletedAt.isNull())).get();
        // Content addressed files are immutable. Prepare them before the only commit point.
        for (final b in blobs) {
          final bytes = extracted.attachments[b.vaultRelPath];
          if (bytes == null || sha256.convert(bytes).toString() != b.sha256) {
            throw const BackupException('附件与数据库引用不一致');
          }
          final stored = await targetVault.putBytes(bytes, extension: p.extension(b.vaultRelPath));
          if (stored.relativePath != b.vaultRelPath ||
              sha256.convert(await targetVault.readBytes(stored.relativePath)).toString() !=
                  b.sha256) {
            throw const BackupException('目标附件校验失败');
          }
        }
        await checkDb.exportCipher(replacement, targetDbKey);
      } finally {
        await checkDb.close();
      }
      final candidate = AppDatabase.encrypted(replacement, targetDbKey);
      try {
        if ((await candidate.customSelect('PRAGMA integrity_check').getSingle())
                .data
                .values
                .first !=
            'ok') {
          throw const BackupException('目标档案无法打开');
        }
      } finally {
        await candidate.close();
      }
      for (final suffix in ['-wal', '-shm', '-journal']) {
        if (await File('${targetDbFile.path}$suffix').exists()) {
          throw const BackupException('数据库仍在使用，请稍后重试');
        }
      }
      if (await targetDbFile.exists()) {
        // 旧档案使用本机密钥。仅保留最近一次恢复前的副本，附件按内容寻址。
        final previous = await targetDbFile.copy(p.join(tempDir.path, 'previous.sqlite'));
        final verify = AppDatabase.encrypted(previous, targetDbKey);
        try {
          final result = await verify.customSelect('PRAGMA integrity_check').getSingle();
          if (result.data.values.first != 'ok') throw const BackupException('原档案副本校验失败');
        } finally {
          await verify.close();
        }
        await previous.rename('${targetDbFile.path}.previous');
      }
      await replacement.rename(targetDbFile.path);
      return extracted.preview;
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } on FileSystemException {
        /* The committed database remains valid. */
      }
    }
  }

  Future<_ValidatedBackup> _decryptAndExtractValidated(
    Uint8List envelope,
    String passphrase,
  ) async {
    if (envelope.length < _headerLength + _macLength) {
      throw const BackupException('备份文件已损坏或长度不足');
    }
    for (var i = 0; i < _magic.length; i++) {
      if (envelope[i] != _magic[i]) {
        throw const BackupException('不是有效的 PulseLog 加密备份文件');
      }
    }

    final header = envelope.sublist(0, _headerLength);
    final bd = ByteData.sublistView(header);
    final version = bd.getUint16(4);
    if (version != 1 && version != formatVersion) {
      throw BackupException('不支持的备份格式版本：$version');
    }
    final kdfId = bd.getUint8(6);
    if (kdfId != _kdfPbkdf2Sha256) {
      throw BackupException('不支持的密钥派生算法：$kdfId');
    }
    final iterations = bd.getUint32(7);
    if (iterations < _minAllowedIterations || iterations > _maxAllowedIterations) {
      throw BackupException('备份密钥派生参数超出安全范围：$iterations');
    }
    final salt = header.sublist(11, 11 + _saltLength);
    final nonce = header.sublist(11 + _saltLength, _headerLength);

    final cipherEnd = envelope.length - _macLength;
    final cipherText = envelope.sublist(_headerLength, cipherEnd);
    final mac = crypto.Mac(envelope.sublist(cipherEnd));

    final key = await _deriveKey(passphrase, salt, iterations);
    final aes = crypto.AesGcm.with256bits();
    final List<int> zipPlain;
    try {
      zipPlain = await aes.decrypt(
        crypto.SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: key,
        aad: header,
      );
    } on crypto.SecretBoxAuthenticationError {
      throw const BackupException('口令错误或备份文件已被篡改');
    }

    final archive = ZipDecoder().decodeBytes(zipPlain, verify: true);
    var totalSize = 0;
    final fileMap = <String, Uint8List>{};

    for (final file in archive.files) {
      if (!file.isFile) continue;
      final safeName = _normalizeArchivePath(file.name);
      if (file.size > maxUncompressedBytes - totalSize || fileMap.containsKey(safeName)) {
        throw const BackupException('备份超过安全上限或包含重复文件');
      }
      final bytes = file.content;
      totalSize += bytes.length;
      if (totalSize > maxUncompressedBytes) {
        throw const BackupException('备份解压体积超过安全上限');
      }
      fileMap[safeName] = bytes;
    }

    final manifestRaw = fileMap['manifest.json'];
    final dbBytes = fileMap['pulselog.sqlite'];
    if (manifestRaw == null || dbBytes == null) {
      throw const BackupException('备份缺少必要的 manifest.json 或数据库快照');
    }

    final manifest = jsonDecode(utf8.decode(manifestRaw)) as Map<String, dynamic>;
    final encoded = manifest['snapshot_key'] as String?;
    final snapshotKey = encoded == null ? null : base64Decode(encoded);
    if ((manifest['schema_version'] as int? ?? 0) > 4) {
      throw const BackupException('备份版本较新，请升级后再恢复');
    }
    if (snapshotKey == null &&
        (dbBytes.length < 16 || String.fromCharCodes(dbBytes.take(16)) != _sqliteHeader)) {
      throw const BackupException('数据库文件格式不匹配');
    }
    if (snapshotKey != null && snapshotKey.length != 32) throw const BackupException('快照密钥无效');
    final expectedDbSha = manifest['db_sha256'] as String?;
    final actualDbSha = sha256.convert(dbBytes).toString();
    if (expectedDbSha != actualDbSha) {
      throw const BackupException('数据库快照摘要校验不匹配');
    }

    final attachments = <String, Uint8List>{};
    var totalAttachBytes = 0;
    final manifestAtts = (manifest['attachments'] as List?) ?? const [];
    for (final entry in manifestAtts) {
      final m = entry as Map<String, dynamic>;
      final relPath = _normalizeArchivePath(m['rel_path'] as String);
      final expectedSha = m['sha256'] as String;
      final expectedSize = m['byte_size'] as int;
      final data = fileMap['vault/$relPath'];
      if (data == null) {
        throw BackupException('备份缺少附件文件：$relPath');
      }
      if (data.length != expectedSize || sha256.convert(data).toString() != expectedSha) {
        throw BackupException('附件摘要校验失败：$relPath');
      }
      attachments[relPath] = data;
      totalAttachBytes += data.length;
    }

    final counts = (manifest['counts'] as Map<String, dynamic>?) ?? const {};
    final preview = BackupPreview(
      formatVersion: (manifest['format_version'] as int?) ?? version,
      schemaVersion: (manifest['schema_version'] as int?) ?? 0,
      appVersion: (manifest['app_version'] as String?) ?? 'unknown',
      createdAtMs: (manifest['created_at'] as int?) ?? 0,
      dailyCount: counts['daily'] as int? ?? 0,
      firstDay: manifest['first_day'] as String?,
      lastDay: manifest['last_day'] as String?,
      visitCount: (counts['visits'] as int?) ?? 0,
      vitalCount: (counts['vitals'] as int?) ?? 0,
      labReportCount: (counts['lab_reports'] as int?) ?? 0,
      attachmentCount: attachments.length,
      missingAttachmentCount: (counts['missing_attachments'] as int?) ?? 0,
      totalAttachmentBytes: totalAttachBytes,
    );

    return _ValidatedBackup(
      preview: preview,
      snapshotKey: snapshotKey,
      dbBytes: dbBytes,
      attachments: attachments,
    );
  }

  Uint8List _buildHeader({
    required int formatVersion,
    required int kdfId,
    required int iterations,
    required Uint8List salt,
    required Uint8List nonce,
  }) {
    final bytes = Uint8List(_headerLength);
    final bd = ByteData.sublistView(bytes);
    for (var i = 0; i < _magic.length; i++) {
      bytes[i] = _magic[i];
    }
    bd.setUint16(4, formatVersion);
    bd.setUint8(6, kdfId);
    bd.setUint32(7, iterations);
    bytes.setRange(11, 11 + _saltLength, salt);
    bytes.setRange(11 + _saltLength, _headerLength, nonce);
    return bytes;
  }

  Future<crypto.SecretKey> _deriveKey(String passphrase, Uint8List salt, int iterations) {
    final pbkdf2 = crypto.Pbkdf2(
      macAlgorithm: crypto.Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    return pbkdf2.deriveKeyFromPassword(password: passphrase, nonce: salt);
  }

  void _validatePassphrase(String passphrase) {
    if (passphrase.trim().length < 8) {
      throw const BackupException('备份口令长度至少需要 8 位字符');
    }
  }

  String _normalizeArchivePath(String raw) {
    final unified = raw.replaceAll('\\', '/');
    if (unified.isEmpty || unified.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(unified)) {
      throw BackupException('检测到不安全的归档路径：$raw');
    }
    final normalized = p.posix.normalize(unified);
    if (normalized == '.' || normalized == '..' || normalized.startsWith('../')) {
      throw BackupException('检测到越界归档路径：$raw');
    }
    return normalized;
  }
}

class _ValidatedBackup {
  const _ValidatedBackup({
    required this.preview,
    this.snapshotKey,
    required this.dbBytes,
    required this.attachments,
  });

  final BackupPreview preview;
  final Uint8List? snapshotKey;
  final Uint8List dbBytes;
  final Map<String, Uint8List> attachments;
}
