import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../agent/services/agent_controller.dart';

/// 隐藏的路由和标签页会暂停订阅，Drift 则会等待这些订阅处理结束事件。
/// 直接使查询失效，主动取消旧订阅，避免关闭数据库时相互等待。
Future<void> closeArchiveDatabase(ProviderContainer container, AppDatabase database) async {
  if (!container.read(maintenanceProvider)) throw StateError('尚未进入档案维护模式');
  container.invalidate(allVisitsStreamProvider);
  container.invalidate(filteredVisitsStreamProvider);
  container.invalidate(visitAttachmentsProvider);
  container.invalidate(allVitalsStreamProvider);
  container.invalidate(vitalWindowProvider);
  container.invalidate(weightTrendProvider);
  container.invalidate(recentVitalsProvider);
  container.invalidate(metricVitalsProvider);
  container.invalidate(allLabReportsStreamProvider);
  container.invalidate(labResultsStreamProvider);
  container.invalidate(activeProfileStreamProvider);
  container.invalidate(allMedicationsStreamProvider);
  container.invalidate(allFollowUpsStreamProvider);
  container.invalidate(sleepWeekProvider);
  container.invalidate(workoutWeekProvider);
  container.invalidate(allSleepStreamProvider);
  container.invalidate(allWorkoutsStreamProvider);
  container.invalidate(waterGoalMlStreamProvider);
  container.invalidate(waterWindowProvider);
  container.invalidate(waterDaysProvider);
  container.invalidate(vitalDaysProvider);
  container.invalidate(waterWeekProvider);
  container.invalidate(mealWindowProvider);
  container.invalidate(habitDotsProvider);
  container.invalidate(dataSourcesStreamProvider);
  container.invalidate(sourceSyncStatesStreamProvider);
  container.invalidate(agentSessionMessagesProvider);
  await database.close();
}
