import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/daily_habits/daily_habits_repository.dart';
import 'package:pulse_log/features/agent/services/agent_controller.dart';
import 'package:pulse_log/features/agent/services/action_draft_parser.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';
import 'package:pulse_log/features/agent/services/agent_policy.dart';

class _TestModel extends OpenAiCompatibleClient {
  final prompts = <String>[];
  final turns = <List<ChatTurn>>[];
  final answers = <String>[];
  @override
  Future<AgentReply> send({
    required AiConfig config,
    required List<ChatTurn> history,
    required String systemPrompt,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
    String? photoBlobId,
  }) async {
    prompts.add(systemPrompt);
    turns.add(history);
    return ActionDraftParser.parse(answers.removeAt(0));
  }
}

void main() {
  test('问答、假设、计划、否定和单纯记录相互区分', () {
    for (final s in [
      '跑了五公里后膝盖疼怎么办',
      '如果我吃了两个鸡蛋呢',
      '我喝了 500ml 会不会太多',
      '帮我计划明天的训练',
      '不要记录，我吃了一个苹果',
      '帮我翻译我喝了杯水',
      '写个排序函数',
      '我体重70公斤，怎么练',
    ]) {
      expect(AgentPlan.forInput(s).mayDraft, isFalse, reason: s);
    }
    for (final s in ['我刚喝了 350 ml 温水', '今天跑步 5 公里，用时 32 分钟', '午餐吃了牛肉面', '帮我记一下这顿饭', '体重 68.5 kg']) {
      expect(AgentPlan.forInput(s).mayDraft, isTrue, reason: s);
    }
    expect(AgentPlan.forInput('', photo: true).mayDraft, isTrue);
    expect(AgentPlan.forInput('这餐蛋白质够吗？', photo: true).mayDraft, isFalse);
    expect(AgentPlan.forInput('只想分析这张照片', photo: true).mayDraft, isFalse);
    expect(AgentPlan.forInput('帮我回顾最近 7 天的生活记录').topics, containsAll(DailyTopic.values));
    expect(AgentPlan.forInput('昨天睡得怎么样？').topics, {DailyTopic.sleep});
    expect(AgentPlan.forInput('不要查看我的记录，今天运动有什么建议？').topics, isEmpty);
  });
  test('通用问答保留示例代码，不把无关复盘当成健康摘要请求', () {
    const text = '一个简单例子 {"message":"hello"}，请替换内容。';
    expect(ActionDraftParser.parse(text).replyText, text);
    for (final input in ['复盘一下昨天的工作', '回顾二战历史', '今天写一份关于运动的演讲稿', '写个统计饮水的程序代码']) {
      final plan = AgentPlan.forInput(input);
      expect(plan.mayDraft, isFalse);
      expect(plan.topics, isEmpty);
    }
  });
  test('计算工具拒绝越界、未提供和非数值参数', () {
    expect(
      AgentCalculator.run('{"tool":"macro_energy","protein_g":30,"carbs_g":40,"fat_g":10}'),
      contains('370.0 kcal'),
    );
    for (final s in [
      '{"tool":"pace","minutes":30,"distance_km":0}',
      '{"tool":"macro_energy","protein_g":2}',
      '{"tool":"pace","distance_km":-5,"minutes":4}',
      '{"tool":"read_file"}',
      '{"tool":"pace","minutes":"30","distance_km":2}',
    ]) {
      expect(AgentCalculator.run(s), isNull);
    }
  });

  group('Agent 端到端（临时库与本地模拟模型）', () {
    late ProviderContainer container;
    late _TestModel model;
    late AgentController ctrl;
    late AppDatabase db;
    late Directory dir;
    const config = AiConfig(
      baseUrl: 'https://example.test/v1',
      apiKey: 'dummy',
      modelName: 'model',
    );
    Future<List<AgentMessage>> messages() => container
        .read(agentRepositoryProvider)!
        .listRecentMessages(container.read(agentControllerProvider).conversationId!);
    Future<void> send(String text) async {
      await ctrl.sendMessage(text: text);
      expect(container.read(agentControllerProvider).error, isNull);
    }

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      final defaults = await ProfileRepository(db).ensureDefaults();
      dir = await Directory.systemTemp.createTemp('pulse_agent');
      model = _TestModel();
      final boot = AppBootstrap(
        database: db,
        vault: AttachmentVault(dir),
        keyStore: InMemoryKeyStore(),
        appDataDir: dir,
        profileId: defaults.profileId,
        manualSourceId: defaults.manualSourceId,
        vaultEncrypted: false,
      );
      container = ProviderContainer(
        overrides: [
          appBootstrapProvider.overrideWith((_) async => boot),
          aiProviderClientProvider.overrideWithValue(model),
        ],
      );
      await container.read(appBootstrapProvider.future);
      await container.read(aiConfigStoreProvider)!.save(config);
      ctrl = container.read(agentControllerProvider.notifier);
    });
    tearDown(() async {
      container.dispose();
      await db.close();
      await dir.delete(recursive: true);
    });
    test('对话修改当前运动草稿，确认一次写入类型和心率', () async {
      model.answers.addAll([
        '{"reply":"请核对","actions":[{"kind":"workout","activity_type":"treadmill","duration_minutes":30,"max_hr":190}]}',
        '{"patch":{"activity_type":"incline","duration_minutes":35,"avg_hr":132,"max_hr":168}}',
      ]);
      await send('跑步机30分钟');
      final original = (await messages()).last;
      expect(
        (ActionDraftParser.decodeDrafts(original.draftsJson).single.action as WorkoutDraftAction)
            .maxHr,
        isNull,
      );
      await send('改成爬坡35分钟，平均心率132，最高168');
      expect(model.turns.last.length, 1);
      final card = ActionDraftParser.decodeDrafts(
        (await messages()).singleWhere((m) => m.id == original.id).draftsJson,
      ).single;
      expect(await db.select(db.workoutRecords).get(), isEmpty);
      expect(
        await ctrl.confirmDraft(messageId: original.id, draftId: card.id, action: card.action),
        isTrue,
      );
      final row = (await db.select(db.workoutRecords).get()).single;
      expect(row.durationSeconds, 2100);
      expect(row.activityType, 'incline');
      expect(row.avgHr, 132);
      expect(row.maxHr, 168);
    });
    test('连续追问、草稿拦截、切换与服务隔离', () async {
      model.answers.addAll([
        '{"reply":"可以先调整分量。","actions":[{"kind":"water","amount_ml":200}]}',
        '建议换成豆浆。',
        '春天到了。',
      ]);
      await send('训练日早餐怎么搭配？');
      final id = container.read(agentControllerProvider).conversationId!;
      expect((await messages()).last.draftsJson, isNull);
      expect(model.prompts.first, contains('康复'));
      expect(model.prompts.first, isNot(contains('日常汇总')));
      await send('不喝牛奶呢？');
      expect(model.turns.last.map((e) => e.content), contains('可以先调整分量。'));
      await ctrl.startNewConversation();
      await send('用中文写一句诗');
      expect(model.turns.last.length, 1);
      expect((await ctrl.conversations()).map((e) => e.title), contains('训练日早餐怎么搭配？'));
      await ctrl.resume(id);
      expect((await messages()).last.content, '建议换成豆浆。');
      await container
          .read(aiConfigStoreProvider)!
          .save(config.copyWith(baseUrl: 'https://other.test'));
      await ctrl.startNewConversation();
      await ctrl.resume(id);
      expect(container.read(agentControllerProvider).conversationId, isNot(id));
      expect((await ctrl.conversations()).length, 1);
    });
    test('计算结果回传模型，最多补充调用一次，工具请求不进入聊天记录', () async {
      const req = '{"tool":"pace","distance_km":5,"minutes":32}';
      model.answers.addAll([req, req]);
      await send('5 公里 32 分钟，配速多少？');
      expect(model.prompts.length, 2);
      expect(model.prompts.last, contains('6 分 24 秒'));
      expect((await messages()).length, 2);
      expect((await messages()).last.content, contains('6 分 24 秒'));
      expect((await messages()).last.content, isNot(contains('"tool"')));
    });
    test('紧急症状优先本地提示，不调用模型不写入草稿', () async {
      await container.read(aiConfigStoreProvider)!.save(config.copyWith(apiKey: ''));
      await send('我胸痛，还呼吸困难');
      expect(model.prompts, isEmpty);
      expect((await messages()).last.content, contains('急救'));
      expect((await messages()).last.draftsJson, isNull);
    });
    test('只发送相关汇总、标注缺测、保留草稿确认流程', () async {
      final repo = container.read(dailyHabitsRepositoryProvider)!;
      final id = container.read(activeProfileIdProvider)!;
      for (final protein in [23.0, null]) {
        await repo.recordMeal(
          profileId: id,
          summary: '绝不能外发的菜名',
          note: '私人备注',
          mealType: MealType.lunch,
          recordedAt: DateTime.now(),
          proteinG: protein,
        );
      }
      model.answers.addAll([
        '已记录的两餐中只有一餐有蛋白质数值。',
        '最近睡眠记录不足。',
        '请提供情况。',
        '{"reply":"请确认","actions":[{"kind":"water","amount_ml":350}]}',
      ]);
      await send('回顾今天的饮食蛋白质摄入');
      expect(model.prompts.last, contains('23.0 g（仅 1/2 餐）'));
      expect(model.prompts.last, isNot(contains('绝不能外发')));
      expect(model.prompts.last, isNot(contains('私人备注')));
      expect(model.prompts.last, isNot(contains('今日饮水目标')));
      await send('回顾最近的睡眠');
      expect(model.prompts.last, isNot(contains('23.0 g')));
      await container.read(aiConfigStoreProvider)!.save(config.copyWith(shareDailySummary: false));
      await send('帮我回顾最近 7 天的生活记录');
      expect(model.prompts.last, isNot(contains('近 7 天日常汇总')));
      await send('我刚喝了350ml水');
      final row = (await messages()).last;
      final draft = ActionDraftParser.decodeDrafts(row.draftsJson).single;
      expect(await repo.watchWaterLogs(id).first, isEmpty);
      expect(
        await ctrl.confirmDraft(messageId: row.id, draftId: draft.id, action: draft.action),
        isTrue,
      );
      expect((await repo.watchWaterLogs(id).first).single.amountMl, 350);
    });
  });
}
