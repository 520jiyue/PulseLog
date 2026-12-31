import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pulse_log/core/vault/attachment_vault.dart';

void main() {
  late Directory tempDir;
  late AttachmentVault vault;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('pulselog_vault_test_');
    vault = AttachmentVault(Directory(p.join(tempDir.path, 'vault')));
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('putBytes 按 SHA-256 去重且仅落盘一次', () async {
    final payload = Uint8List.fromList([1, 2, 3, 4, 5, 6]);
    final first = await vault.putBytes(payload, extension: '.jpg');
    final second = await vault.putBytes(payload, extension: 'JPG');

    expect(second.sha256Hex, equals(first.sha256Hex));
    expect(second.relativePath, equals(first.relativePath));
    expect(await vault.exists(first.relativePath), isTrue);
    expect(await vault.readBytes(first.relativePath), equals(payload));

    final files = await Directory(p.join(tempDir.path, 'vault'))
        .list(recursive: true)
        .where((e) => e is File)
        .toList();
    expect(files.length, equals(1));
  });

  test('putFile 与 putBytes 得到相同寻址路径', () async {
    final payload = Uint8List.fromList('hello pulselog'.codeUnits);
    final src = File(p.join(tempDir.path, 'report.pdf'));
    await src.writeAsBytes(payload);

    final fromFile = await vault.putFile(src);
    final fromBytes = await vault.putBytes(payload, extension: '.pdf');

    expect(fromFile.sha256Hex, equals(fromBytes.sha256Hex));
    expect(fromFile.relativePath, equals(fromBytes.relativePath));
  });

  test('resolveSafe 拒绝绝对路径和越界路径', () {
    expect(() => vault.resolveSafe('../escape.pdf'), throwsArgumentError);
    expect(() => vault.resolveSafe('/etc/passwd'), throwsArgumentError);
    expect(() => vault.resolveSafe('ab/../../escape.pdf'), throwsArgumentError);
  });

  test('garbageCollect 仅删除未引用文件并保留活跃引用', () async {
    final a = await vault.putBytes(Uint8List.fromList([10, 20]), extension: '.png');
    final b = await vault.putBytes(Uint8List.fromList([30, 40]), extension: '.png');

    final deleted = await vault.garbageCollect({a.relativePath});
    expect(deleted, equals(1));
    expect(await vault.exists(a.relativePath), isTrue);
    expect(await vault.exists(b.relativePath), isFalse);
  });
}
