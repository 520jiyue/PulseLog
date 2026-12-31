import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/features/agent/services/agent_controller.dart';
import 'package:pulse_log/features/settings_backup/archive_maintenance.dart';

void main() {
  test('档案恢复和清空前，暂停的页面订阅不能阻塞数据库关闭', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final defaults = await ProfileRepository(db).ensureDefaults();
    final dir = await Directory.systemTemp.createTemp('pulselog_maintenance_');
    final boot = AppBootstrap(
      database: db,
      profileId: defaults.profileId,
      manualSourceId: defaults.manualSourceId,
      appDataDir: dir,
      vault: AttachmentVault(dir),
      keyStore: InMemoryKeyStore(),
      vaultEncrypted: false,
    );
    final container = ProviderContainer(
      overrides: [appBootstrapProvider.overrideWith((_) async => boot)],
    );
    addTearDown(() async {
      container.dispose();
      await dir.delete(recursive: true);
    });
    await container.read(appBootstrapProvider.future);
    final messages = agentSessionMessagesProvider('test');
    final water = waterWindowProvider((day: DateTime(2026, 12, 29), limit: null));
    final subs = [
      container.listen(waterGoalMlStreamProvider, (_, _) {}),
      container.listen(messages, (_, _) {}),
      container.listen(water, (_, _) {}),
      container.listen(allSleepStreamProvider, (_, _) {}),
    ];
    await container.read(waterGoalMlStreamProvider.future);
    await container.read(messages.future);
    await container.read(water.future);
    await container.read(allSleepStreamProvider.future);
    for (final sub in subs) {
      sub.pause();
    }
    container.read(maintenanceProvider.notifier).setBusy(true);
    await closeArchiveDatabase(container, db).timeout(const Duration(seconds: 3));
  });
}
