import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/daily_habits/daily_habits_repository.dart';
import '../../features/integrations/wearable_sync_service.dart';
import '../../features/medical_records/follow_ups/follow_up_repository.dart';
import '../../features/medical_records/lab_reports/lab_report_repository.dart';
import '../../features/medical_records/medications/medication_repository.dart';
import '../../features/medical_records/visits/medical_visit_repository.dart';
import '../../features/medical_records/visits/visit_models.dart';
import '../../features/vitals/vital_models.dart';
import '../../features/vitals/vitals_repository.dart';
import '../../features/workouts_sleep/sleep_workout_repository.dart';
import '../../seed/demo_data_loader.dart';
import '../diagnostics/diagnostic_log.dart';
import '../database/app_database.dart';
import '../database/repositories/profile_repository.dart';
import '../security/app_lock_service.dart';
import '../security/data_wiper.dart';
import '../security/key_store.dart';

import 'package:drift/native.dart';

import '../vault/attachment_cipher.dart';
import '../vault/attachment_vault.dart';

/// 应用运行期核心上下文（便于测试通过 ProviderScope.overrides 整体替换）。
class AppBootstrap {
  const AppBootstrap({
    required this.database,
    required this.vault,
    required this.keyStore,
    required this.appDataDir,
    required this.profileId,
    required this.manualSourceId,
    required this.vaultEncrypted,
    this.dbFile,
  });

  final AppDatabase database;
  final AttachmentVault vault;
  final KeyStore keyStore;
  final Directory appDataDir;
  final String profileId;
  final String manualSourceId;
  final bool vaultEncrypted;
  final File? dbFile;
}

final keyStoreProvider = Provider<KeyStore>((ref) => const SecureKeyStore());

final biometricAuthProvider = Provider<BiometricAuth>((ref) => LocalBiometricAuth());

final appLockControllerProvider = Provider<AppLockController>((ref) {
  final controller = AppLockController(
    keyStore: ref.watch(keyStoreProvider),
    auth: ref.watch(biometricAuthProvider),
  );
  controller.init().catchError((Object _) {
    controller.initializationFailed();
  });
  ref.onDispose(controller.dispose);
  return controller;
});

/// 异步初始化本地数据库、加密附件保险库与默认单档案。
final appBootstrapProvider = FutureProvider<AppBootstrap>((ref) async {
  final keyStore = ref.watch(keyStoreProvider);
  final appDataDir = await getApplicationDocumentsDirectory();
  final log = DiagnosticLog.instance;
  await log.attach(appDataDir);
  log.record(Operation.archive, Outcome.start);
  try {
    await cleanRestoreStaging(appDataDir);

    final vaultKey = await getOrCreate256BitKey(keyStore, SecurityKeys.vaultKey);
    final cipher = AttachmentCipher(vaultKey);
    final vault = AttachmentVault(Directory(p.join(appDataDir.path, 'vault')), cipher: cipher);
    await vault.ensureInitialized();

    final dbFile = File(p.join(appDataDir.path, 'pulselog.sqlite'));
    final dbKey = await getOrCreate256BitKey(keyStore, SecurityKeys.dbKey);
    // Existing unencrypted test installations are copied and checked before replacement.
    if (await dbFile.exists() && await dbFile.length() >= 16) {
      final header = await dbFile.open();
      final plain = await header.read(16).whenComplete(header.close);
      if (String.fromCharCodes(plain) == 'SQLite format 3\u0000') {
        final tmp = File('${dbFile.path}.upgrading');
        if (await tmp.exists()) await tmp.delete();
        final old = AppDatabase(NativeDatabase(dbFile));
        try {
          await old.exportCipher(tmp, dbKey);
        } finally {
          await old.close();
        }
        final check = AppDatabase.encrypted(tmp, dbKey);
        try {
          final result = await check.customSelect('PRAGMA integrity_check').getSingle();
          if (result.data.values.first != 'ok') throw StateError('加密数据校验失败');
        } finally {
          await check.close();
        }
        await tmp.rename(dbFile.path);
      }
    }
    final db = AppDatabase.encrypted(dbFile, dbKey);
    ref.onDispose(db.close);

    final defaults = await ProfileRepository(db).ensureDefaults();

    log.record(Operation.archive, Outcome.ok);
    return AppBootstrap(
      database: db,
      vault: vault,
      keyStore: keyStore,
      appDataDir: appDataDir,
      profileId: defaults.profileId,
      manualSourceId: defaults.manualSourceId,
      vaultEncrypted: true,
      dbFile: dbFile,
    );
  } catch (e) {
    log.record(Operation.archive, Outcome.failed, error: e);
    rethrow;
  }
});

final visitRepositoryProvider = Provider<MedicalVisitRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return MedicalVisitRepository(boot.database, boot.vault);
});

final activeProfileIdProvider = Provider<String?>((ref) {
  return ref.watch(appBootstrapProvider).value?.profileId;
});

class VisitSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;
}

class VisitTypeFilterNotifier extends Notifier<VisitType?> {
  @override
  VisitType? build() => null;

  void setType(VisitType? value) => state = value;
}

/// 病历搜索与筛选状态。
final visitSearchQueryProvider = NotifierProvider<VisitSearchQueryNotifier, String>(
  VisitSearchQueryNotifier.new,
);

final visitTypeFilterProvider = NotifierProvider<VisitTypeFilterNotifier, VisitType?>(
  VisitTypeFilterNotifier.new,
);

/// 全量活跃病历流（供总览时间线与统计使用）。
final allVisitsStreamProvider = StreamProvider<List<VisitSummary>>((ref) {
  final repo = ref.watch(visitRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) {
    return Stream.value(const []);
  }
  return repo.watchVisits(profileId: profileId);
});

/// 带搜索与筛选条件的病历流（供病历档案页使用）。
final filteredVisitsStreamProvider = StreamProvider<List<VisitSummary>>((ref) {
  final repo = ref.watch(visitRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  final query = ref.watch(visitSearchQueryProvider);
  final visitType = ref.watch(visitTypeFilterProvider);
  if (repo == null || profileId == null) {
    return Stream.value(const []);
  }
  return repo.watchVisits(profileId: profileId, query: query, visitType: visitType);
});

/// 单条病历附件流。
final visitAttachmentsProvider = StreamProvider.family<List<VisitAttachmentItem>, String>((
  ref,
  visitId,
) {
  final repo = ref.watch(visitRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchAttachments(visitId);
});

final vitalsRepositoryProvider = Provider<VitalsRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return VitalsRepository(boot.database);
});

final labReportRepositoryProvider = Provider<LabReportRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return LabReportRepository(boot.database);
});

final manualSourceIdProvider = Provider<String?>((ref) {
  return ref.watch(appBootstrapProvider).value?.manualSourceId;
});

final vitalWindowProvider = StreamProvider.autoDispose.family<List<VitalRecord>, HabitWindow>((
  ref,
  window,
) {
  final repo = ref.watch(vitalsRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchTimeline(profileId, day: window.day, limit: window.limit);
});

final weightTrendProvider = StreamProvider.autoDispose.family<List<VitalRecord>, DateTime>((
  ref,
  day,
) {
  final repo = ref.watch(vitalsRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchWeightTrend(profileId, day);
});

final vitalDaysProvider = StreamProvider.autoDispose.family<List<VitalRecord>, int>((ref, days) {
  final repo = ref.watch(vitalsRepositoryProvider);
  final id = ref.watch(activeProfileIdProvider);
  if (repo == null || id == null) return Stream.value(const []);
  return repo.watchRecentDays(id, days: days);
});

final recentVitalsProvider = StreamProvider.autoDispose<List<VitalRecord>>((ref) {
  final repo = ref.watch(vitalsRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchRecentDays(profileId);
});

final metricVitalsProvider = StreamProvider.autoDispose<List<VitalRecord>>((ref) {
  final repo = ref.watch(vitalsRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  final metric = ref.watch(selectedMetricProvider);
  final range = ref.watch(selectedTimeRangeProvider);
  return repo.watchMetric(
    profileId,
    metric,
    range.cutoffFrom(DateTime.now())?.millisecondsSinceEpoch,
  );
});

final allVitalsStreamProvider = StreamProvider.autoDispose<List<VitalRecord>>((ref) {
  final repo = ref.watch(vitalsRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchAllVitals(profileId);
});

final allLabReportsStreamProvider = StreamProvider<List<LabReportSummary>>((ref) {
  final repo = ref.watch(labReportRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchReports(profileId);
});

final labResultsStreamProvider = StreamProvider.family<List<LabResult>, String>((ref, reportId) {
  final repo = ref.watch(labReportRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchResults(reportId);
});

class SelectedMetricNotifier extends Notifier<VitalMetricKind> {
  @override
  VitalMetricKind build() => VitalMetricKind.weight;

  void select(VitalMetricKind kind) => state = kind;
}

class SelectedTimeRangeNotifier extends Notifier<TimeRange> {
  @override
  TimeRange build() => TimeRange.d90;

  void select(TimeRange range) => state = range;
}

final selectedMetricProvider = NotifierProvider<SelectedMetricNotifier, VitalMetricKind>(
  SelectedMetricNotifier.new,
);

final selectedTimeRangeProvider = NotifierProvider<SelectedTimeRangeNotifier, TimeRange>(
  SelectedTimeRangeNotifier.new,
);

final profileRepositoryProvider = Provider<ProfileRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return ProfileRepository(boot.database);
});

final activeProfileStreamProvider = StreamProvider<UserProfile?>((ref) {
  final repo = ref.watch(profileRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(null);
  return repo.watchActiveProfile(profileId);
});

final medicationRepositoryProvider = Provider<MedicationRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return MedicationRepository(boot.database);
});

final followUpRepositoryProvider = Provider<FollowUpRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return FollowUpRepository(boot.database);
});

final sleepWorkoutRepositoryProvider = Provider<SleepWorkoutRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return SleepWorkoutRepository(boot.database);
});

final demoDataLoaderProvider = Provider<DemoDataLoader?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return DemoDataLoader(boot.database, boot.vault);
});

final allMedicationsStreamProvider = StreamProvider<List<Medication>>((ref) {
  final repo = ref.watch(medicationRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchAll(profileId);
});

final allFollowUpsStreamProvider = StreamProvider<List<FollowUp>>((ref) {
  final repo = ref.watch(followUpRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchAll(profileId);
});

final sleepWeekProvider = StreamProvider.autoDispose.family<List<SleepSession>, DateTime>((
  ref,
  end,
) {
  final repo = ref.watch(sleepWorkoutRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchSleep(profileId, weekEnd: end);
});

final workoutWeekProvider = StreamProvider.autoDispose.family<List<WorkoutRecord>, DateTime>((
  ref,
  end,
) {
  final repo = ref.watch(sleepWorkoutRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchWorkouts(profileId, weekEnd: end);
});

final allSleepStreamProvider = StreamProvider<List<SleepSession>>((ref) {
  final repo = ref.watch(sleepWorkoutRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchSleep(profileId);
});

final allWorkoutsStreamProvider = StreamProvider<List<WorkoutRecord>>((ref) {
  final repo = ref.watch(sleepWorkoutRepositoryProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (repo == null || profileId == null) return Stream.value(const []);
  return repo.watchWorkouts(profileId);
});

final dailyHabitsRepositoryProvider = Provider<DailyHabitsRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return DailyHabitsRepository(boot.database);
});

final waterGoalMlStreamProvider = StreamProvider<int>((ref) {
  final repo = ref.watch(dailyHabitsRepositoryProvider);
  if (repo == null) {
    return Stream.value(DailyHabitsRepository.defaultWaterGoalMl);
  }
  return repo.watchWaterGoalMl();
});

typedef HabitWindow = ({DateTime? day, int? limit});
final waterWindowProvider = StreamProvider.autoDispose.family<List<WaterLog>, HabitWindow>((
  ref,
  window,
) {
  final repo = ref.watch(dailyHabitsRepositoryProvider);
  final profile = ref.watch(activeProfileIdProvider);
  if (repo == null || profile == null) return Stream.value(const []);
  return repo.watchWaterLogs(profile, day: window.day, limit: window.limit);
});
final waterDaysProvider = StreamProvider.autoDispose.family<List<WaterLog>, int>((ref, days) {
  final repo = ref.watch(dailyHabitsRepositoryProvider);
  final id = ref.watch(activeProfileIdProvider);
  if (repo == null || id == null) return Stream.value(const []);
  return repo.watchRecentWaterDays(id, days: days);
});
final waterWeekProvider = StreamProvider.autoDispose.family<List<WaterLog>, DateTime>((ref, end) {
  final repo = ref.watch(dailyHabitsRepositoryProvider);
  final id = ref.watch(activeProfileIdProvider);
  if (repo == null || id == null) return Stream.value(const []);
  return repo.watchWaterLogs(id, day: end, days: 7);
});
final mealWindowProvider = StreamProvider.autoDispose.family<List<MealLog>, HabitWindow>((
  ref,
  window,
) {
  final repo = ref.watch(dailyHabitsRepositoryProvider);
  final profile = ref.watch(activeProfileIdProvider);
  if (repo == null || profile == null) return Stream.value(const []);
  return repo.watchMealLogs(profile, day: window.day, limit: window.limit);
});
final habitDotsProvider = StreamProvider.autoDispose<List<({DateTime day, bool water})>>((ref) {
  final repo = ref.watch(dailyHabitsRepositoryProvider);
  final profile = ref.watch(activeProfileIdProvider);
  if (repo == null || profile == null) return Stream.value(const []);
  return repo.watchActivityDays(profile);
});

final wearableSyncServiceProvider = Provider<WearableSyncService?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return WearableSyncService(boot.database);
});

final dataSourcesStreamProvider = StreamProvider<List<DataSource>>((ref) {
  final svc = ref.watch(wearableSyncServiceProvider);
  final profileId = ref.watch(activeProfileIdProvider);
  if (svc == null || profileId == null) return Stream.value(const []);
  return svc.watchDataSources(profileId);
});

final sourceSyncStatesStreamProvider = StreamProvider<List<SourceSyncState>>((ref) {
  final svc = ref.watch(wearableSyncServiceProvider);
  if (svc == null) return Stream.value(const []);
  return svc.watchSyncStates();
});

class Maintenance extends Notifier<bool> {
  @override
  bool build() => false;
  void setBusy(bool value) => state = value;
}

final maintenanceProvider = NotifierProvider<Maintenance, bool>(Maintenance.new);
