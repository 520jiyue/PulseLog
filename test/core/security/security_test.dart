import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pulse_log/core/security/app_lock_service.dart';
import 'package:pulse_log/core/security/data_wiper.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/security/safe_logger.dart';
import 'package:pulse_log/core/vault/attachment_cipher.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';

class _FakeBiometricAuth implements BiometricAuth {
  bool supported = true;
  bool shouldPass = true;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> authenticate({required String reason}) async => shouldPass;
}

void main() {
  test('AttachmentCipher 加解密往返一致，且拒绝篡改与错误密钥', () async {
    final store = InMemoryKeyStore();
    final keyA = await getOrCreate256BitKey(store, 'k1');
    final keyB = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));

    final cipherA = AttachmentCipher(keyA);
    final cipherB = AttachmentCipher(keyB);
    final plain = Uint8List.fromList('血常规检验报告 2026'.codeUnits);

    final encrypted = await cipherA.encrypt(plain);
    expect(encrypted, isNot(equals(plain)));
    expect(await cipherA.decrypt(encrypted), equals(plain));

    // 错误密钥拒绝解密
    expect(() => cipherB.decrypt(encrypted), throwsA(anything));

    // 篡改密文触发 MAC 校验失败
    final tampered = Uint8List.fromList(encrypted);
    tampered[tampered.length - 1] ^= 0xFF;
    expect(() => cipherA.decrypt(tampered), throwsA(anything));
  });

  test('加密 AttachmentVault 落盘为密文且仍按明文 SHA-256 去重', () async {
    final dir = await Directory.systemTemp.createTemp('pulselog_enc_vault_');
    try {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i * 3 + 7));
      final vault = AttachmentVault(
        Directory(p.join(dir.path, 'vault')),
        cipher: AttachmentCipher(key),
      );

      final plain = Uint8List.fromList('敏感病历原文内容'.codeUnits);
      final first = await vault.putBytes(plain, extension: '.txt');
      final second = await vault.putBytes(plain, extension: '.txt');

      expect(first.encrypted, isTrue);
      expect(second.relativePath, equals(first.relativePath));

      // 磁盘上的原始字节不是明文
      final rawOnDisk = await vault.resolveSafe(first.relativePath).readAsBytes();
      expect(rawOnDisk, isNot(equals(plain)));

      // readBytes 返回准确明文
      expect(await vault.readBytes(first.relativePath), equals(plain));
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('AppLockController 管理启用、后台超时锁定与解锁', () async {
    final store = InMemoryKeyStore();
    final auth = _FakeBiometricAuth();
    var now = DateTime(2026, 12, 29, 10, 0, 0);

    final controller = AppLockController(
      keyStore: store,
      auth: auth,
      lockGracePeriod: const Duration(seconds: 15),
      clock: () => now,
    );
    await controller.init();
    expect(controller.enabled, isFalse);
    expect(controller.locked, isFalse);

    // 验证失败不能开启
    auth.shouldPass = false;
    expect(await controller.setEnabled(true), isFalse);
    expect(controller.enabled, isFalse);

    // 验证通过后开启
    auth.shouldPass = true;
    expect(await controller.setEnabled(true), isTrue);
    expect(controller.enabled, isTrue);

    // 短于宽限期切回不锁定
    controller.onAppBackgrounded();
    now = now.add(const Duration(seconds: 5));
    controller.onAppResumed();
    expect(controller.locked, isFalse);

    // 超过宽限期切回自动锁定
    controller.onAppBackgrounded();
    now = now.add(const Duration(seconds: 20));
    controller.onAppResumed();
    expect(controller.locked, isTrue);

    // 验证通过后解锁
    expect(await controller.unlock(), isTrue);
    expect(controller.locked, isFalse);
  });

  test('SafeLogger.redact 脱敏手机号、身份证、十六进制密钥与敏感键值', () {
    final raw =
        'phone=13812345678 id=11010119900101123X digest=0123456789abcdef0123456789abcdef token=abc123 diagnosis=急性咽炎';
    final safe = SafeLogger.redact(raw);
    expect(safe, isNot(contains('13812345678')));
    expect(safe, isNot(contains('11010119900101123X')));
    expect(safe, isNot(contains('0123456789abcdef0123456789abcdef')));
    expect(safe, isNot(contains('abc123')));
    expect(safe, isNot(contains('急性咽炎')));
    expect(safe, contains('[REDACTED_PHONE]'));
    expect(safe, contains('[REDACTED_ID]'));
    expect(safe, contains('[REDACTED_HEX]'));
    expect(safe, contains('token=[REDACTED]'));
    expect(safe, contains('diagnosis=[REDACTED]'));
  });

  test('wipeAllLocalData 彻底删除数据库附属文件、保险库与密钥', () async {
    final dir = await Directory.systemTemp.createTemp('pulselog_wipe_');
    try {
      final vaultDir = Directory(p.join(dir.path, 'vault'));
      await vaultDir.create(recursive: true);
      await File(p.join(vaultDir.path, 'secret.bin')).writeAsBytes([1, 2, 3]);
      await File(p.join(dir.path, 'pulselog.sqlite')).writeAsBytes([4, 5, 6]);
      await File(p.join(dir.path, 'pulselog.sqlite-wal')).writeAsBytes([7, 8]);

      final store = InMemoryKeyStore();
      await store.write(SecurityKeys.vaultKey, 'dummy');
      await store.write(SecurityKeys.dbKey, 'dummy');

      final staging = await dir.createTemp('pulselog_restore_');
      final previous = await File(p.join(dir.path, 'pulselog.sqlite.previous')).create();
      await wipeAllLocalData(appDataDir: dir, keyStore: store);

      expect(await staging.exists(), isFalse);
      expect(await previous.exists(), isFalse);
      expect(await vaultDir.exists(), isFalse);
      expect(await File(p.join(dir.path, 'pulselog.sqlite')).exists(), isFalse);
      expect(await File(p.join(dir.path, 'pulselog.sqlite-wal')).exists(), isFalse);
      expect(store.length, equals(0));
    } finally {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  });
}
