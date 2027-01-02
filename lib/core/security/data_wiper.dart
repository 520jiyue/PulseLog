import 'dart:io';

import 'package:path/path.dart' as p;

import '../diagnostics/diagnostic_log.dart';
import 'key_store.dart';

/// 恢复异常退出后，仅清理应用专属目录下的暂存文件夹，跳过链接。
Future<void> cleanRestoreStaging(Directory root) async {
  if (!await root.exists()) return;
  await for (final entry in root.list(followLinks: false)) {
    if (entry is Directory &&
        RegExp(r'^pulselog_restore_[a-zA-Z0-9]+$').hasMatch(p.basename(entry.path))) {
      await entry.delete(recursive: true);
    }
  }
}

/// 彻底清除本机健康数据（数据库文件、附件保险库与安全密钥）。
Future<void> wipeAllLocalData({
  required Directory appDataDir,
  required KeyStore keyStore,
  List<String> dbBaseNames = const ['pulselog'],
}) async {
  await cleanRestoreStaging(appDataDir);
  await DiagnosticLog.instance.clear(detach: true);
  // 1. 删除附件保险库。
  final vaultDir = Directory('${appDataDir.path}${Platform.pathSeparator}vault');
  if (await vaultDir.exists()) {
    await vaultDir.delete(recursive: true);
  }

  // 2. 删除 SQLite 主文件及 WAL/SHM/Journal 附属文件。
  for (final base in dbBaseNames) {
    for (final suffix in [
      for (final db in ['.sqlite', '.sqlite.previous', '.sqlite.upgrading'])
        for (final ext in ['', '-wal', '-shm', '-journal']) '$db$ext',
    ]) {
      final f = File('${appDataDir.path}${Platform.pathSeparator}$base$suffix');
      if (await f.exists()) {
        await f.delete();
      }
    }
  }

  // 3. 删除密钥库中的全部密钥与锁配置。
  await keyStore.deleteAll();
}
