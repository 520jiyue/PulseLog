import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/agent_draft_executor.dart';
import 'package:pulse_log/features/agent/services/agent_repository.dart';
import 'package:pulse_log/features/agent/services/daily_context_builder.dart';
import 'package:pulse_log/features/daily_habits/daily_habits_repository.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_repository.dart';

void main() {
  test('DailyContextBuilder 硬性隔离病历/检验/用药，只输出日常摘要', () {
    final prompt = DailyContextBuilder.buildSystemPrompt(
      shareDailySummary: true,
      nowLocal: DateTime(2026, 12, 30, 12, 0),
    );
    expect(prompt, contains('今日饮水'));
    expect(prompt, contains('不含病历/检验/用药'));

    final offPrompt = DailyContextBuilder.buildSystemPrompt(
      shareDailySummary: false,
      nowLocal: DateTime(2026, 12, 30, 12, 0),
    );
    expect(offPrompt, isNot(contains('今日饮水')));
  });

  test('AgentRepository 与 AgentDraftExecutor 完成草稿确认入库与状态流转', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final defaults = await ProfileRepository(db).ensureDefaults();
    final agentRepo = AgentRepository(db);
    final dailyRepo = DailyHabitsRepository(db);
    final sleepRepo = SleepWorkoutRepository(db);
    final vitalsRepo = VitalsRepository(db);
    final executor = AgentDraftExecutor(
      dailyHabitsRepo: dailyRepo,
      sleepWorkoutRepo: sleepRepo,
      vitalsRepo: vitalsRepo,
    );

    final conv = await agentRepo.getOrCreateDefaultConversation(defaults.profileId);
    const mealAction = MealDraftAction(
      mealType: 'lunch',
      summary: '牛肉面',
      caloriesKcal: 620,
      proteinG: 26,
      carbsG: 78,
      fatG: 18,
    );
    final msgId = await agentRepo.appendMessage(
      conversationId: conv.id,
      role: 'assistant',
      content: '已估算热量',
      drafts: const [
        AgentDraftEnvelope(id: 'd1', action: mealAction),
      ],
    );

    await executor.execute(
      profileId: defaults.profileId,
      manualSourceId: defaults.manualSourceId,
      action: mealAction,
    );
    await agentRepo.updateDraft(
      messageId: msgId,
      draftId: 'd1',
      status: DraftStatus.confirmed,
    );

    final meals = await dailyRepo.watchMealLogs(defaults.profileId).first;
    expect(meals.length, 1);
    expect(meals.first.summary, '牛肉面');
    expect(meals.first.caloriesKcal, 620);

    final msgs = await agentRepo.listRecentMessages(conv.id);
    expect(msgs.first.draftsJson, contains('confirmed'));
  });
}
