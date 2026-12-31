import '../models/meal_time.dart';
import 'action_draft_parser.dart';

import 'package:crypto/crypto.dart';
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
  const AgentSessionState({this.conversationId, this.sending = false, this.error});

  final String? conversationId;
  final bool sending;
  final String? error;

  AgentSessionState copyWith({
    String? conversationId,
    bool? sending,
    String? error,
    bool clearError = false,
  }) => AgentSessionState(
    conversationId: conversationId ?? this.conversationId,
    sending: sending ?? this.sending,
    error: clearError ? null : (error ?? this.error),
  );
}

final agentSessionMessagesProvider = StreamProvider.family<List<AgentMessage>, String>((
  ref,
  convId,
) {
  final repo = ref.watch(agentRepositoryProvider);
  if (repo == null) return Stream.value(const []);
  return repo.watchMessages(convId);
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

  Future<bool> _answerDate(AgentRepository repo, String id, String input, DateTime sent) async {
    if (!MealTime.isDateAnswer(input)) return false;
    final time = MealTime.parse(input, sent, requireDate: true);
    if (time == null) return false;
    final messages = await repo.listRecentMessages(id, limit: 50);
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

    final sent = DateTime.now();
    state = state.copyWith(sending: true, clearError: true);
    try {
      final config = await store.load();
      if (!ref.mounted) return;
      if (!config.isConfigured) {
        state = state.copyWith(error: '请先在 AI 设置中填写 Base URL、模型名与 API Key');
        return;
      }

      final convId = await ensureConversation(config);
      if (convId == null) return;

      if (imageBytes == null && await _answerDate(repo, convId, text, sent)) return;

      String? photoBlobId;
      // 可选：把餐食照片压缩加密存入本机 AttachmentVault（SHA-256 去重）
      if (imageBytes != null && config.saveMealPhotos) {
        photoBlobId = await _storeEncryptedPhoto(
          db: boot.database,
          vault: boot.vault,
          bytes: imageBytes,
          mime: imageMime,
        );
      }

      final displayText = text.trim().isEmpty
          ? (imageBytes != null ? '帮我分析这张餐食照片的营养成分' : '')
          : text.trim();
      if (displayText.isEmpty && imageBytes == null) {
        state = state.copyWith(sending: false);
        return;
      }

      await repo.appendMessage(
        conversationId: convId,
        role: 'user',
        content: displayText,
        imageBlobId: photoBlobId,
      );

      final historyRows = await repo.listRecentMessages(convId, limit: 12);
      final history = <ChatTurn>[];
      var budget = 8000;
      for (final row in historyRows.reversed) {
        if (row.content.length > budget && history.isNotEmpty) break;
        history.insert(0, ChatTurn(role: row.role, content: row.content));
        budget -= row.content.length;
      }
      if (!ref.mounted || ref.read(maintenanceProvider)) return;

      final habits = ref.read(dailyHabitsRepositoryProvider);
      final water = config.shareDailySummary && habits != null
          ? await habits.watchWaterLogs(boot.profileId, day: sent, days: 7).first
          : const <WaterLog>[];
      final meals = config.shareDailySummary && habits != null
          ? await habits.watchMealLogs(boot.profileId, day: sent, days: 7).first
          : const <MealLog>[];
      if (!ref.mounted || ref.read(maintenanceProvider)) return;
      final activity = ref.read(sleepWorkoutRepositoryProvider);
      final goal = config.shareDailySummary && habits != null
          ? await habits.getWaterGoalMl()
          : 2000;
      final sleep = config.shareDailySummary && activity != null
          ? await activity.watchSleep(boot.profileId).first
          : const <SleepSession>[];
      final workouts = config.shareDailySummary && activity != null
          ? await activity.watchWorkouts(boot.profileId).first
          : const <WorkoutRecord>[];
      if (!ref.mounted || ref.read(maintenanceProvider)) return;
      final systemPrompt = DailyContextBuilder.buildSystemPrompt(
        shareDailySummary: config.shareDailySummary,
        nowLocal: sent,
        waterLogs: water,
        waterGoalMl: goal,
        mealLogs: meals,
        sleepSessions: sleep,
        workouts: workouts,
      );

      final client = config.provider == AiProviderKind.geminiNative
          ? GeminiNativeAdapter()
          : ref.read(aiProviderClientProvider);

      final reply = await client.send(
        config: config,
        history: history,
        systemPrompt: systemPrompt,
        imageBytes: imageBytes,
        imageMime: imageMime,
        photoBlobId: photoBlobId,
      );

      if (!ref.mounted || ref.read(maintenanceProvider)) return;
      final when = MealTime.parse(text, sent, requireDate: imageBytes != null);
      var needsDate = false;
      final drafts = reply.drafts.map((draft) {
        final action = draft.action;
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
        content: needsDate ? '这是哪天吃的？可以回复“昨天”或“今天中午”。' : reply.replyText,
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

  Future<String> _storeEncryptedPhoto({
    required AppDatabase db,
    required AttachmentVault vault,
    required Uint8List bytes,
    required String mime,
  }) async {
    final stored = await vault.putBytes(bytes, extension: 'jpg');
    final existing = await (db.select(
      db.blobs,
    )..where((t) => t.sha256.equals(stored.sha256Hex))).getSingleOrNull();
    if (existing != null) return existing.id;

    final id = sha256.convert(bytes).toString().substring(0, 32);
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
