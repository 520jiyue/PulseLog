import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';

void main() {
  test('SQLCipher 明文升级、轮换密钥、重开与错误密钥拒绝', () async {
    final dir = await Directory.systemTemp.createTemp('cipher_test');
    addTearDown(() => dir.delete(recursive: true));
    final one = File('${dir.path}/one.db'), two = File('${dir.path}/two.db');
    final k1 = Uint8List.fromList(List.generate(32, (i) => i)),
        k2 = Uint8List.fromList(k1.reversed.toList());
    final src = AppDatabase(NativeDatabase.memory());
    final user = await ProfileRepository(src).ensureDefaults();
    await src.exportCipher(one, k1);
    await src.close();
    expect(String.fromCharCodes((await one.readAsBytes()).take(15)), isNot('SQLite format 3'));
    final db = AppDatabase.encrypted(one, k1);
    await db.exportCipher(two, k2);
    await db.close();
    final bad = AppDatabase.encrypted(two, k1);
    await expectLater(bad.select(bad.userProfiles).get(), throwsA(anything));
    try {
      await bad.close();
    } catch (_) {}
    final dst = AppDatabase.encrypted(two, k2);
    expect((await dst.select(dst.userProfiles).getSingle()).id, user.profileId);
    await dst.close();
  });
}
