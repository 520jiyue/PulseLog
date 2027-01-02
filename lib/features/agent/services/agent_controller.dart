import '../models/meal_time.dart';
import 'action_draft_parser.dart';

import 'dart:isolate';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/vault/attachment_vault.dart';
import '../models/agent_models.dart';
import 'agent_draft_executor.dart';
import 'agent_repository.dart';
import 'ai_config_store.dart';
import 'ai_provider_client.dart';
import 'daily_context_builder.dart';
import 'agent_policy.dart';
import 'workout_adjustment.dart';

final aiProviderClientProvider = Provider<AiProviderClient>((_) => OpenAiCompatibleClient());

final aiConfigStoreProvider = Provider<AiConfigStore?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return AiConfigStore(boot.database, boot.keyStore);
});

final aiConfigFutureProvider = FutureProvider<AiConfig>((ref) async {
  final store = ref.watch(aiConfigStoreProvider);
  if (store == null) return const AiConfig();
  return store.load();
});

final agentRepositoryProvider = Provider<AgentRepository?>((ref) {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  return AgentRepository(boot.database);
});

final agentDraftExecutorProvider = Provider<AgentDraftExecutor?>((ref) {
  final d = ref.watch(dailyHabitsRepositoryProvider);
  final s = ref.watch(sleepWorkoutRepositoryProvider);
  final v = ref.watch(vitalsRepositoryProvider);
  if (d == null || s == null || v == null) return null;
  return AgentDraftExecutor(dailyHabitsRepo: d, sleepWorkoutRepo: s, vitalsRepo: v);
});

class AgentSessionState {
  const AgentSessionState({this.conversationId, this.sending = false, this.error, this.progress});

  final String? conversationId;
  final bool sending;
  final String? error;
  final String? progress;

  AgentSessionState copyWith({
    String? conversationId,
    bool? sending,
    String? error,
    String? progress,
    bool clearError = false,
  }) => AgentSessionState(
    conversationId: conversationId ?? this.conversationId,
    sending: sending ?? this.sending,
    progress: sending == false ? null : progress ?? this.progress,
    error: clearError ? null : (error ?? this.error),
  );
}

class MessageWindow extends Notifier<int> {
  MessageWindow(String _);
  static const pageSize = 40;
  @override
  int build() => pageSize;
  void loadEarlier() => state += pageSize;
}

final messageWindowProvider = NotifierProvider.autoDispose.family<MessageWindow, int, String>(
  MessageWindow.new,
);

final agentSessionMessagesProvider = StreamProvider.autoDispose.family<List<AgentMessage>, String>((
  ref,
  convId,
) {
  final repo = ref.watch(agentRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  // One extra row tells the UI whether earlier messages exist without COUNT(*).
  final limit = ref.watch(messageWindowProvider(convId));
  return repo.watchMessages(convId, limit: limit + 1);
});

class AgentController extends Notifier<AgentSessionState> {
  @override
  AgentSessionState build() => const AgentSessionState();

  Future<String?> ensureConversation([AiConfig? config]) async {
    final cfg = config ?? await ref.read(aiConfigStoreProvider)?.load();
    if (cfg == null || !ref.mounted) return null;
    final service = AiConfigStore.binding(cfg.provider, cfg.baseUrl);
    if (state.conversationId?.startsWith('$service:') == true) return state.conversationId;
    final repo = ref.read(agentRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return null;
    final conv = await repo.getOrCreateDefaultConversation(profileId, service: service);
    if (!ref.mounted) return null;
    state = state.copyWith(conversationId: conv.id);
    return conv.id;
  }

  Future<void> startNewConversation() async {
    if (state.sending) return;
    final repo = ref.read(agentRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return;
    final cfg = await ref.read(aiConfigStoreProvider)?.load();
    if (cfg == null || !ref.mounted) return;
    final conv = await repo.createConversation(
      profileId,
      service: AiConfigStore.binding(cfg.provider, cfg.baseUrl),
    );
    if (!ref.mounted) return;
    state = AgentSessionState(conversationId: conv.id);
  }

  Future<List<AgentConversation>> conversations() async {
    final cfg = await ref.read(aiConfigStoreProvider)?.load();
    if (cfg == null || !ref.mounted) return [];
    final repo = ref.read(agentRepositoryProvider);
    final profile = ref.read(activeProfileIdProvider);
    if (repo == null || profile == null) return [];
    return repo.conversations(profile, AiConfigStore.binding(cfg.provider, cfg.baseUrl));
  }

  Future<void> resume(String id) async {
    final cfg = await ref.read(aiConfigStoreProvider)?.load();
    if (cfg == null || !ref.mounted || state.sending) return;
    final repo = ref.read(agentRepositoryProvider);
    final profile = ref.read(activeProfileIdProvider);
    if (repo == null || profile == null) return;
    final ok = await repo.resume(id, profile, AiConfigStore.binding(cfg.provider, cfg.baseUrl));
    if (ok && ref.mounted && !state.sending) state = AgentSessionState(conversationId: id);
  }

  Future<bool> _answerDate(AgentRepository repo, String id, String input, DateTime sent) async {
    if (!MealTime.isDateAnswer(input)) return false;
    final time = MealTime.parse(input, sent, requireDate: true);
    if (time == null) return false;
    final messages = await repo.listRecentMessages(id, limit: 50);
    // A short date may answer an unrelated follow-up later in the chat.
    // Only complete a meal when the last assistant turn actually asked for it.
    final latest = messages.lastOrNull;
    if (latest == null ||
        latest.role != 'assistant' ||
        !ActionDraftParser.decodeDrafts(latest.draftsJson).any(
          (d) =>
              d.status == DraftStatus.pending &&
              d.action is MealDraftAction &&
              (d.action as MealDraftAction).time == null,
        )) {
      return false;
    }
    final waiting = <(String, AgentDraftEnvelope)>[];
    for (final m in messages) {
      for (final draft in ActionDraftParser.decodeDrafts(m.draftsJson)) {
        if (draft.status == DraftStatus.pending &&
            draft.action is MealDraftAction &&
            (draft.action as MealDraftAction).time == null) {
          waiting.add((m.id, draft));
        }
      }
    }
    if (waiting.isEmpty) return false;
    await repo.appendMessage(conversationId: id, role: 'user', content: input);
    if (waiting.length > 1) {
      await repo.appendMessage(
        conversationId: id,
        role: 'assistant',
        content: '有多张待补日期的餐食照片，请在对应草稿上点“编辑”选择日期。',
      );
      return true;
    }
    final (messageId, draft) = waiting.single;
    final meal = draft.action as MealDraftAction;
    final ok = await repo.updateDraft(
      messageId: messageId,
      draftId: draft.id,
      status: DraftStatus.pending,
      updatedAction: meal.copyWith(time: time, mealType: _mealType(input)),
    );
    if (ok) {
      await repo.appendMessage(
        conversationId: id,
        role: 'assistant',
        content: '已补充用餐日期：${time.label}，请确认上方的饮食草稿。',
      );
    }
    return true;
  }

  String _mealType(String text) {
    if (RegExp('早餐|早饭|早上|今早|昨早').hasMatch(text)) return 'breakfast';
    if (RegExp('午餐|午饭|中午').hasMatch(text)) return 'lunch';
    if (RegExp('晚餐|晚饭|晚上|昨晚|今晚').hasMatch(text)) return 'dinner';
    if (RegExp('加餐|夜宵|下午茶').hasMatch(text)) return 'snack';
    return 'unknown';
  }

  static const _adjusted = '已更新上方运动草稿，确认后才会保存。';

  Future<bool> _adjustWorkout(AgentRepository repo, String id, AiConfig config, String text) async {
    if (!RegExp('改成|改为|改到|改一下|更正|调整为|改下|改回|写错|加上平均心率|加上最高心率').hasMatch(text) ||
        RegExp('计划|方案|饮食|喝水|早餐|午餐|晚餐|翻译|代码|文案|食谱|目标|假如|不要|不用|别改').hasMatch(text)) {
      return false;
    }
    final history = await repo.listRecentMessages(id, limit: 24);
    final last = history.lastOrNull;
    if (last == null || last.role != 'assistant' || !ref.mounted) return false;
    final source = last.content == _adjusted
        ? history.reversed.where((m) => m.role == 'assistant' && m.draftsJson != null).firstOrNull
        : last;
    if (source == null) return false;
    final cards = ActionDraftParser.decodeDrafts(source.draftsJson);
    if (cards.length != 1 || cards.single.action is! WorkoutDraftAction) return false;
    final card = cards.single;
    var feedback = '请到「生活 → 运动」点开需要修改的手动记录，选择「编辑 · AI 调整」。';
    if (card.status == DraftStatus.pending) {
      final patch = await WorkoutAdjustment.propose(
        client: ref.read(aiProviderClientProvider),
        config: config,
        current: card.action as WorkoutDraftAction,
        instruction: text,
      );
      if (!ref.mounted || ref.read(maintenanceProvider)) return true;
      final ok = await repo.updateDraft(
        messageId: source.id,
        draftId: card.id,
        status: DraftStatus.pending,
        updatedAction: patch,
      );
      if (ok) feedback = _adjusted;
    }
    await repo.appendMessage(conversationId: id, role: 'user', content: text);
    await repo.appendMessage(conversationId: id, role: 'assistant', content: feedback);
    return true;
  }

  Future<void> sendMessage({
    required String text,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
  }) async {
    if (state.sending || ref.read(maintenanceProvider)) return;
    final boot = ref.read(appBootstrapProvider).value;
    final repo = ref.read(agentRepositoryProvider);
    final store = ref.read(aiConfigStoreProvider);
    if (boot == null || repo == null || store == null) return;

    final plan = AgentPlan.forInput(text, photo: imageBytes != null);
    final sent = DateTime.now();
    state = state.copyWith(sending: true, clearError: true, progress: '正在思考');
    try {
      final config = await store.load();
      if (!ref.mounted) return;
      if (!config.isConfigured && !plan.emergency) {
        state = state.copyWith(error: '请先在 AI 助手设置中选择服务商并配置模型');
        return;
      }

      final convId = await ensureConversation(config);
      if (convId == null) return;

      if (plan.emergency) {
        await repo.appendMessage(conversationId: convId, role: 'user', content: text.trim());
        await repo.appendMessage(
          conversationId: convId,
          role: 'assistant',
          content: AgentPlan.emergencyReply,
        );
        return;
      }
      if (imageBytes == null && await _answerDate(repo, convId, text, sent)) return;
      if (imageBytes == null && await _adjustWorkout(repo, convId, config, text)) return;

      final displayText = imageBytes == null ? text.trim() : '[图片] ${text.trim()}'.trimRight();
      if (displayText.isEmpty && imageBytes == null) {
        state = state.copyWith(sending: false);
        return;
      }

      final userId = await repo.appendMessage(
        conversationId: convId,
        role: 'user',
        content: displayText,
      );

      final historyRows = await repo.listRecentMessages(convId, limit: 24);
      final history = <ChatTurn>[];
      var budget = 14000;
      for (final row in historyRows.reversed) {
        if (row.role != 'user' && row.role != 'assistant') continue;
        if (history.isNotEmpty &&
            row.role == 'user' &&
            history.first.role == 'user' &&
            row.content == history.first.content) {
          continue;
        }
        var content = row.id == userId && imageBytes != null && text.trim().isNotEmpty
            ? text.trim()
            : row.content;
        if (row.role == 'assistant') {
          final cards = ActionDraftParser.decodeDrafts(row.draftsJson);
          if (cards.isNotEmpty) {
            content +=
                '\n[本地草稿状态：${cards.map((d) => "${d.action.kind}=${d.status.code}").join(", ")}]';
          }
        }
        if (content.length > budget && history.isNotEmpty) break;
        history.insert(0, ChatTurn(role: row.role, content: content));
        budget -= content.length;
      }
      if (!ref.mounted || ref.read(maintenanceProvider)) return;

      final topics = config.shareDailySummary ? plan.topics : const <DailyTopic>{};
      if (topics.isNotEmpty) state = state.copyWith(progress: '正在整理近 7 天记录');
      final habits = ref.read(dailyHabitsRepositoryProvider);
      final activity = ref.read(sleepWorkoutRepositoryProvider);
      final (water, meals, goal, sleep, workouts) = await (
        topics.contains(DailyTopic.water) && habits != null
            ? habits.watchWaterLogs(boot.profileId, day: sent, days: 7).first
            : Future.value(const <WaterLog>[]),
        topics.contains(DailyTopic.meals) && habits != null
            ? habits.watchMealLogs(boot.profileId, day: sent, days: 7).first
            : Future.value(const <MealLog>[]),
        topics.contains(DailyTopic.water) && habits != null
            ? habits.getWaterGoalMl()
            : Future.value(2000),
        topics.contains(DailyTopic.sleep) && activity != null
            ? activity.watchSleep(boot.profileId, weekEnd: sent).first
            : Future.value(const <SleepSession>[]),
        topics.contains(DailyTopic.workouts) && activity != null
            ? activity.watchWorkouts(boot.profileId, weekEnd: sent).first
            : Future.value(const <WorkoutRecord>[]),
      ).wait;
      if (!ref.mounted || ref.read(maintenanceProvider)) return;
      final tools =
          !plan.mayDraft &&
          imageBytes == null &&
          RegExp(
            '配速|公里|千米|速度|跑步|热量|营养素|蛋白|脂肪|碳水|卡路里|pace|km|calorie|macro',
            caseSensitive: false,
          ).hasMatch(text);
      final systemPrompt = DailyContextBuilder.buildSystemPrompt(
        plan: plan,
        enableTools: tools,
        shareDailySummary: config.shareDailySummary,
        nowLocal: sent,
        waterLogs: water,
        waterGoalMl: goal,
        mealLogs: meals,
        sleepSessions: sleep,
        workouts: workouts,
      );
      state = state.copyWith(
        progress: imageBytes != null
            ? '正在看照片'
            : topics.isNotEmpty
            ? '正在分析记录'
            : '正在思考',
      );

      final client = config.provider == AiProviderKind.geminiNative
          ? GeminiNativeAdapter()
          : ref.read(aiProviderClientProvider);

      var reply = await client.send(
        config: config,
        history: history,
        systemPrompt: imageBytes == null
            ? systemPrompt
            : '$systemPrompt\n本轮附有图片。优先回答用户的问题。只发图片时，如果是餐食，估算营养并生成饮食草稿；其他图片简述内容并询问用户想了解什么，不创建记录。',
        imageBytes: imageBytes,
        imageMime: imageMime,
      );

      if (!ref.mounted || ref.read(maintenanceProvider)) return;
      if (tools) {
        final result = AgentCalculator.run(reply.replyText);
        if (result != null) {
          state = state.copyWith(progress: '正在核对计算结果');
          // One extra turn at most. Do not expose credentials, storage or a
          // general interpreter to the model. Only the terminal answer is saved.
          try {
            final finalReply = await client.send(
              config: config,
              history: history,
              systemPrompt:
                  '${systemPrompt.replaceFirst(AgentPlan.tools, "")}'
                  '\n本地计算结果（须核对输入是否与提问一致）：$result。直接用自然语言回答原问题，不再调用工具。',
            );
            reply = AgentReply(
              replyText: AgentCalculator.isRequest(finalReply.replyText)
                  ? result
                  : finalReply.replyText,
              modelName: reply.modelName,
            );
          } on AiProviderException {
            reply = AgentReply(replyText: result, modelName: reply.modelName);
          }
          if (!ref.mounted || ref.read(maintenanceProvider)) return;
        }
      }
      if (tools && AgentCalculator.isRequest(reply.replyText)) {
        reply = AgentReply(replyText: '这次没能完成计算，请核对数值和单位后重试。', modelName: reply.modelName);
      }
      // 仅为饮食草稿保留照片，普通看图问答不写入附件库。
      final actions = !plan.mayDraft
          ? const <AgentDraftEnvelope>[]
          : imageBytes != null && text.trim().isEmpty
          ? reply.drafts.where((draft) => draft.action is MealDraftAction)
          : reply.drafts;
      String? photoBlobId;
      if (imageBytes != null &&
          config.saveMealPhotos &&
          actions.any((draft) => draft.action is MealDraftAction)) {
        photoBlobId = await storeEncryptedMealPhoto(
          db: boot.database,
          vault: boot.vault,
          bytes: imageBytes,
          mime: imageMime,
        );
        if (!ref.mounted || ref.read(maintenanceProvider)) return;
        await repo.attachMealPhoto(userId, photoBlobId);
      }
      final when = MealTime.parse(text, sent, requireDate: imageBytes != null);
      var needsDate = false;
      final drafts = actions.map((draft) {
        final action = draft.action;
        if (action is WorkoutDraftAction) {
          double? measured(double? value) =>
              value != null && WorkoutAdjustment.mentionsReading(text, value) ? value : null;
          return draft.copyWith(
            action: WorkoutDraftAction(
              activityType: action.activityType,
              durationMinutes: action.durationMinutes,
              distanceMeters: action.distanceMeters,
              caloriesKcal: action.caloriesKcal,
              avgHr: measured(action.avgHr),
              maxHr: measured(action.maxHr),
              note: action.note,
            ),
          );
        }
        if (action is! MealDraftAction) return draft;
        final time = when ?? (imageBytes == null ? MealTime.fromLocal(sent, 'exact') : null);
        if (time == null) needsDate = true;
        // Only attach the locally saved image. Model output cannot select a local file or date.
        return draft.copyWith(
          action: MealDraftAction(
            mealType: _mealType(text),
            time: time,
            summary: action.summary,
            items: action.items,
            caloriesKcal: action.caloriesKcal,
            proteinG: action.proteinG,
            carbsG: action.carbsG,
            fatG: action.fatG,
            note: action.note,
            photoBlobId: photoBlobId,
          ),
        );
      }).toList();
      await repo.appendMessage(
        conversationId: convId,
        role: 'assistant',
        content: needsDate
            ? '这是哪天吃的？可以回复“昨天”或“今天中午”。'
            : !plan.mayDraft && reply.drafts.isNotEmpty && reply.replyText.contains('草稿')
            ? '这次只做咨询，没有记录。请补充你想了解的具体问题。'
            : reply.replyText,
        drafts: drafts,
        modelName: reply.modelName,
      );
    } catch (e) {
      if (ref.mounted) {
        state = state.copyWith(error: e is AiProviderException ? e.toString() : '发送失败，请重试');
      }
    } finally {
      if (ref.mounted) state = state.copyWith(sending: false);
    }
  }

  Future<bool> confirmDraft({
    required String messageId,
    required String draftId,
    required AgentDraftAction action,
  }) async {
    final executor = ref.read(agentDraftExecutorProvider);
    final repo = ref.read(agentRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    final manualSourceId = ref.read(manualSourceIdProvider);
    if (executor == null || repo == null || profileId == null || manualSourceId == null) {
      return false;
    }

    if (action is MealDraftAction && action.time == null) return false;
    if (ref.read(maintenanceProvider)) return false;
    return repo.updateDraft(
      messageId: messageId,
      draftId: draftId,
      status: DraftStatus.confirmed,
      updatedAction: action,
      writeRecord: () =>
          executor.execute(profileId: profileId, manualSourceId: manualSourceId, action: action),
    );
  }

  Future<void> discardDraft({required String messageId, required String draftId}) async {
    final repo = ref.read(agentRepositoryProvider);
    if (repo == null) return;
    await repo.updateDraft(messageId: messageId, draftId: draftId, status: DraftStatus.discarded);
  }

  // Keep the database, ref and UI out of the worker's closure.
  static Future<VaultFile> _writePhoto(AttachmentVault vault, Uint8List bytes, String ext) {
    if (bytes.length < 64 * 1024) return vault.putBytes(bytes, extension: ext);
    return Isolate.run(() => vault.putBytes(bytes, extension: ext));
  }

  static Future<String> storeEncryptedMealPhoto({
    required AppDatabase db,
    required AttachmentVault vault,
    required Uint8List bytes,
    required String mime,
  }) async {
    final stored = await _writePhoto(
      vault,
      bytes,
      mime == 'image/png'
          ? 'png'
          : mime == 'image/webp'
          ? 'webp'
          : 'jpg',
    );
    final existing = await (db.select(
      db.blobs,
    )..where((t) => t.sha256.equals(stored.sha256Hex))).getSingleOrNull();
    if (existing != null) return existing.id;

    final id = stored.sha256Hex.substring(0, 32);
    final now = db.nowMs();
    final deviceId = await db.getOrCreateDeviceId();
    await db
        .into(db.blobs)
        .insert(
          BlobsCompanion.insert(
            id: id,
            sha256: stored.sha256Hex,
            vaultRelPath: stored.relativePath,
            byteSize: stored.byteSize,
            createdAt: now,
            updatedAt: now,
            deviceId: deviceId,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    final row = await (db.select(
      db.blobs,
    )..where((t) => t.sha256.equals(stored.sha256Hex))).getSingle();
    return row.id;
  }
}

final agentControllerProvider = NotifierProvider<AgentController, AgentSessionState>(
  AgentController.new,
);
