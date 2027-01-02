import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/core/vault/attachment_cipher.dart';
import 'package:pulse_log/features/agent/services/agent_repository.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/models/meal_time.dart';
import 'package:pulse_log/features/agent/services/agent_controller.dart';
import 'package:pulse_log/features/agent/services/action_draft_parser.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';
import 'package:pulse_log/features/agent/services/daily_context_builder.dart';

class _PhotoClient extends OpenAiCompatibleClient {
  int calls = 0;
  @override
  Future<AgentReply> send({
    required AiConfig config,
    required List<ChatTurn> history,
    required String systemPrompt,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
    String? photoBlobId,
  }) async {
    calls++;
    expect(imageBytes, isNotNull);
    expect(systemPrompt, isNot(contains('今日饮水')));
    return ActionDraftParser.parse(
      '{"reply":"牛肉面","actions":[{"kind":"meal","summary":"牛肉面","calories_kcal":480}]}',
    );
  }
}

void main() {
  test('长对话分批加载、会话隔离并保持同一毫秒内的消息顺序', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final defaults = await ProfileRepository(db).ensureDefaults();
    final repo = AgentRepository(db);
    final a = await repo.createConversation(defaults.profileId);
    final b = await repo.createConversation(defaults.profileId);
    await db.batch((batch) {
      batch.insertAll(db.agentMessages, [
        for (var i = 0; i < 83; i++)
          AgentMessagesCompanion.insert(
            id: 'row$i',
            conversationId: a.id,
            role: 'user',
            content: '$i',
            createdAt: 1,
          ),
      ]);
    });
    await repo.appendMessage(conversationId: b.id, role: 'user', content: '另一个会话');
    final c = ProviderContainer(overrides: [agentRepositoryProvider.overrideWithValue(repo)]);
    addTearDown(() async {
      c.dispose();
      await db.close();
    });
    final feed = agentSessionMessagesProvider(a.id);
    final sub = c.listen(feed, (_, _) {});
    final first = await c.read(feed.future);
    // Extra row is a sentinel for the history button.
    expect(first.length, MessageWindow.pageSize + 1);
    expect(first.first.content, '42');
    expect(first.last.content, '82');
    c.read(messageWindowProvider(a.id).notifier).loadEarlier();
    expect((await c.read(feed.future)).first.content, '2');
    c.read(messageWindowProvider(a.id).notifier).loadEarlier();
    final all = await c.read(feed.future);
    expect(all.map((m) => m.content), [for (var i = 0; i < 83; i++) '$i']);
    expect(c.read(messageWindowProvider(b.id)), MessageWindow.pageSize);
    sub.close();
    await c.pump();
    // Reopening the same conversation must start with a fresh window.
    expect(c.read(messageWindowProvider(a.id)), MessageWindow.pageSize);
  });

  test('两个本地模型服务验证密钥、实际历史消息及摘要开关', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final defaults = await ProfileRepository(db).ensureDefaults();
    final dir = await Directory.systemTemp.createTemp('model_test_');
    final boot = AppBootstrap(
      database: db,
      vault: AttachmentVault(dir),
      keyStore: InMemoryKeyStore(),
      appDataDir: dir,
      profileId: defaults.profileId,
      manualSourceId: defaults.manualSourceId,
      vaultEncrypted: false,
    );
    final c = ProviderContainer(overrides: [appBootstrapProvider.overrideWith((_) async => boot)]);
    final requests = <(String?, String)>[];
    Future<HttpServer> local() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final body = await utf8.decoder.bind(req).join();
        requests.add((req.headers.value('authorization'), body));
        req.response.write(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode({'reply': 'ok', 'actions': []}),
                },
              },
            ],
          }),
        );
        await req.response.close();
      });
      return server;
    }

    final a = await local(), b = await local();
    addTearDown(() async {
      await a.close(force: true);
      await b.close(force: true);
      c.dispose();
      await db.close();
      await dir.delete(recursive: true);
    });
    await c.read(appBootstrapProvider.future);
    final ctrl = c.read(agentControllerProvider.notifier);
    final store = c.read(aiConfigStoreProvider)!;
    await store.save(
      AiConfig(baseUrl: 'http://127.0.0.1:${a.port}', apiKey: 'keyA', modelName: 'model'),
    );
    await ctrl.sendMessage(text: 'A的历史，回顾我的饮水记录');
    expect(c.read(agentControllerProvider).error, isNull);
    await store.save(
      AiConfig(
        baseUrl: 'http://127.0.0.1:${b.port}',
        apiKey: 'keyB',
        modelName: 'model',
        shareDailySummary: false,
      ),
    );
    await ctrl.sendMessage(text: 'B的输入');
    expect(c.read(agentControllerProvider).error, isNull);
    expect(requests.length, 2);
    expect(requests.first.$1, 'Bearer keyA');
    expect(requests.first.$2, contains('今日饮水'));
    expect(requests.last.$1, 'Bearer keyB');
    expect(requests.last.$2, contains('B的输入'));
    expect(requests.last.$2, isNot(contains('A的历史')));
    expect(requests.last.$2, isNot(contains('今日饮水')));
    final bytes = Uint8List(96 * 1024)..[100] = 173;
    await ctrl.sendMessage(text: '图片里有什么？', imageBytes: bytes, imageMime: 'image/png');
    expect(c.read(agentControllerProvider).error, isNull);
    final data = jsonDecode(requests.last.$2);
    final parts = data['messages'].last['content'];
    expect(parts.first['text'], '图片里有什么？');
    expect(parts.last['image_url']['url'], 'data:image/png;base64,${base64Encode(bytes)}');
    expect(requests.last.$1, 'Bearer keyB');
    // ignore: avoid_print
    print('mock-request bytes=${requests.map((r) => utf8.encode(r.$2).length).join(",")}');
  });

  test('明确时间、日期、预填、午夜与序列化', () {
    final sent = DateTime(2026, 1, 1, 0, 1);
    MealTime parse(String text) => MealTime.parse(text, sent)!;
    expect(parse('昨天吃的').precision, 'date');
    expect(parse('昨天吃的').local.year, 2025);
    expect(parse('昨天中午').local.hour, 12);
    expect(parse('昨天中午十二点半').local.minute, 30);
    expect(parse('昨晚七点半').local.hour, 19);
    expect(parse('今天00:00').precision, 'exact');
    expect(parse('今天00:00').label, contains('00:00'));
    expect(MealTime.decode(parse('昨天').toJson())!.label, parse('昨天').label);
    expect(MealTime.parse('', sent, requireDate: true), isNull);
    expect(MealTime.isDateAnswer('昨天中午'), isTrue);
    expect(MealTime.isDateAnswer('昨天喝了200毫升水'), isFalse);
  });
  test('只发图，补日期，手动调整，重复确认只入账一次', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final defaults = await ProfileRepository(db).ensureDefaults();
    final dir = await Directory.systemTemp.createTemp('meal_test');
    final client = _PhotoClient();
    final vault = AttachmentVault(dir, cipher: AttachmentCipher(Uint8List(32)));
    final boot = AppBootstrap(
      database: db,
      vault: vault,
      keyStore: InMemoryKeyStore(),
      appDataDir: dir,
      profileId: defaults.profileId,
      manualSourceId: defaults.manualSourceId,
      vaultEncrypted: true,
    );
    final c = ProviderContainer(
      overrides: [
        appBootstrapProvider.overrideWith((_) async => boot),
        aiProviderClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(() async {
      c.dispose();
      await db.close();
      await dir.delete(recursive: true);
    });
    await c.read(appBootstrapProvider.future);
    await c
        .read(aiConfigStoreProvider)!
        .save(
          const AiConfig(
            baseUrl: 'https://example.test',
            apiKey: 'dummy',
            modelName: 'fixture',
            shareDailySummary: false,
            saveMealPhotos: false,
          ),
        );
    final ctrl = c.read(agentControllerProvider.notifier);
    await ctrl.sendMessage(text: '', imageBytes: Uint8List(4));
    expect(c.read(agentControllerProvider).error, isNull);
    final repo = c.read(agentRepositoryProvider)!;
    final id = c.read(agentControllerProvider).conversationId!;
    final photo = (await repo.listRecentMessages(id)).last;
    expect(photo.content, contains('哪天'));
    expect(await db.select(db.mealLogs).get(), isEmpty);
    expect(await db.select(db.blobs).get(), isEmpty);
    await ctrl.sendMessage(text: '昨天中午');
    expect(client.calls, 1);
    final message = (await repo.listRecentMessages(id)).singleWhere((r) => r.id == photo.id);
    final draft = ActionDraftParser.decodeDrafts(message.draftsJson).single;
    final meal = draft.action as MealDraftAction;
    expect(meal.time!.local.hour, 12);
    expect(meal.caloriesKcal, 480);
    final time = MealTime.parse('昨天中午十二点半', DateTime.now())!;
    await expectLater(
      repo.updateDraft(
        messageId: message.id,
        draftId: draft.id,
        status: DraftStatus.confirmed,
        writeRecord: () async {
          await c
              .read(dailyHabitsRepositoryProvider)!
              .recordWater(profileId: defaults.profileId, amountMl: 100);
          throw StateError('模拟写入失败');
        },
      ),
      throwsStateError,
    );
    expect(await db.select(db.waterLogs).get(), isEmpty);
    Future<bool> confirm() => ctrl.confirmDraft(
      messageId: message.id,
      draftId: draft.id,
      action: meal.copyWith(time: time),
    );
    expect((await Future.wait([confirm(), confirm()])).where((ok) => ok).length, 1);
    final row = await db.select(db.mealLogs).getSingle();
    expect(row.recordedAt, time.utcMs);
    final prompt = DailyContextBuilder.buildSystemPrompt(
      shareDailySummary: true,
      nowLocal: DateTime.now(),
      mealLogs: [row],
    );
    expect(prompt, contains('480 kcal'));

    final store = c.read(aiConfigStoreProvider)!;
    await store.save((await store.load()).copyWith(saveMealPhotos: true));
    final source = Uint8List(96 * 1024)..[200] = 17;
    await ctrl.sendMessage(text: '', imageBytes: source);
    expect(c.read(agentControllerProvider).error, isNull);
    final rows = await repo.listRecentMessages(id);
    final user = rows.lastWhere((row) => row.role == 'user');
    expect(user.content, '[图片]');
    final blob = await db.select(db.blobs).getSingle();
    expect(user.imageBlobId, blob.id);
    expect(await vault.readBytes(blob.vaultRelPath), source);
    final action = ActionDraftParser.decodeDrafts(rows.last.draftsJson).single.action;
    expect((action as MealDraftAction).photoBlobId, blob.id);
    expect(rows.last.content, contains('哪天'));
  });
}
