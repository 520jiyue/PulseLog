import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/core/widgets/pulse_ui.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/agent_controller.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';
import 'package:pulse_log/features/agent/services/photo_recognition.dart';
import 'package:pulse_log/features/agent/ui/ai_settings_screen.dart';
import 'package:pulse_log/features/agent/ui/record_photo.dart';
import 'package:pulse_log/main.dart';

class _VisionClient extends OpenAiCompatibleClient {
  final requests = <(String, String, Uint8List?)>[];

  @override
  Future<AgentReply> send({
    required AiConfig config,
    required List<ChatTurn> history,
    required String systemPrompt,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
    String? photoBlobId,
  }) async {
    requests.add((history.last.content, imageMime, imageBytes));
    return const AgentReply(replyText: '收到图片');
  }
}

void main() {
  testWidgets('助手首条消息可直接配图，键盘、取消选图与发送不切换页面或对话', (t) async {
    t.view.physicalSize = const Size(360, 754);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = InMemoryKeyStore();
    final client = _VisionClient();
    final sources = <ImageSource>[];
    late RecordImage pic;
    late AppBootstrap boot;
    await t.runAsync(() async {
      pic = RecordImage.fromBytes(await File('assets/meal_bowl.png').readAsBytes());
      final db = AppDatabase(NativeDatabase.memory());
      final defaults = await ProfileRepository(db).ensureDefaults();
      final dir = await Directory.systemTemp.createTemp('composer_test');
      boot = AppBootstrap(
        database: db,
        vault: AttachmentVault(dir),
        keyStore: store,
        appDataDir: dir,
        profileId: defaults.profileId,
        manualSourceId: defaults.manualSourceId,
        vaultEncrypted: false,
      );
    });
    final container = ProviderContainer(
      overrides: [
        keyStoreProvider.overrideWithValue(store),
        appBootstrapProvider.overrideWith((_) async => boot),
        aiProviderClientProvider.overrideWithValue(client),
        pickRecordImageProvider.overrideWithValue((source) async {
          sources.add(source);
          return sources.length == 2 ? null : pic;
        }),
      ],
    );
    addTearDown(() async {
      await t.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await t.pump(const Duration(seconds: 1));
      await t.runAsync(() async {
        await boot.database.close().timeout(const Duration(seconds: 3));
        await boot.appDataDir.delete(recursive: true);
      });
    });
    Future<void> settle() async {
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 350));
    }

    Future<void> tap(String label) async {
      await t.tap(find.byTooltip(label));
      await settle();
    }

    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeShell()),
      ),
    );
    await settle();
    final dock = find.byType(SplitMorphBottomDock);
    final field = find.descendant(of: dock, matching: find.byType(TextField));
    final original = t.element(field);
    final location = t.getTopLeft(field).dx;
    final top = t.getTopLeft(find.text('饮水').first);
    final send = find.byTooltip('发送');
    final hint = find.text('长按发图');
    expect(find.text('配置 AI'), findsNothing);
    expect(find.byTooltip('AI 设置'), findsNothing);
    await settle();
    expect(hint, findsOneWidget);
    expect(t.getRect(hint).right, lessThan(t.getRect(send).left));
    expect(await store.read('pulselog_composer_photo_hint_v1'), '1');
    await t.pump(const Duration(seconds: 5));
    expect(hint, findsNothing);
    await tap('发送');
    expect(hint, findsOneWidget);
    expect(client.requests, isEmpty);
    await t.enterText(field, '准备提问');
    await settle();
    expect(hint, findsNothing);
    await t.enterText(field, '');
    await settle();
    expect(hint, findsNothing);
    await tap('发送');
    expect(hint, findsOneWidget);
    final item = find.byType(PopupMenuItem<ImageSource>);
    Future<void> openMenu() async {
      await t.longPress(send);
      await settle();
      expect(item, findsNWidgets(2));
      expect(hint, findsNothing);
      expect(t.getBottomRight(item.last).dy, lessThan(t.getTopRight(send).dy));
    }

    Future<void> choose(String label) async {
      await openMenu();
      await t.tap(find.descendant(of: item, matching: find.text(label)));
      await settle();
      await settle();
    }

    expect(
      find.descendant(of: dock, matching: find.byIcon(Icons.camera_alt_outlined)),
      findsNothing,
    );
    expect(
      find.descendant(of: dock, matching: find.byIcon(Icons.photo_library_outlined)),
      findsNothing,
    );
    await choose('拍照');
    await tap('更换图片');
    expect(find.byTooltip('移除图片'), findsOneWidget);
    await tap('移除图片');
    expect(find.byTooltip('移除图片'), findsNothing);
    expect(t.getTopLeft(field).dx, location);
    await choose('相册');
    expect(find.text('拍照记餐'), findsOneWidget);
    expect(sources, [ImageSource.camera, ImageSource.gallery, ImageSource.gallery]);
    const question = '图里有什么？';
    await t.enterText(field, question);
    // Each platform inset must be applied in this frame, including rapid reversals.
    for (final inset in [120.0, 260.0, 180.0, 310.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getBottomLeft(field).dy, lessThan(754 - inset));
      expect(t.element(field), same(original));
    }
    await settle();
    expect(t.getTopLeft(find.text('饮水').first), top);
    expect(t.getTopLeft(field).dx, greaterThan(location));
    expect(t.getBottomLeft(field).dy, lessThan(444));
    expect(find.text('健康管理'), findsOneWidget);
    await openMenu();
    expect(find.text('去配置'), findsNothing);
    await t.tapAt(const Offset(12, 30));
    await settle();
    await settle();
    expect(item, findsNothing);
    expect(sources, hasLength(3));
    expect(t.widget<TextField>(field).controller!.text, question);
    expect(find.byTooltip('移除图片'), findsOneWidget);
    await tap('发送');
    expect(client.requests, isEmpty);
    expect(find.byTooltip('移除图片'), findsOneWidget);
    expect(t.widget<TextField>(field).controller!.text, question);
    final setup = find.text('去配置');
    expect(setup, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(t.getBottomLeft(setup).dy, lessThan(t.getTopLeft(send).dy));
    await t.pump(const Duration(seconds: 3));
    await tap('发送');
    await t.pump(const Duration(seconds: 1));
    expect(setup, findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    await settle();
    expect(setup, findsNothing);
    expect(t.widget<TextField>(field).controller!.text, question);
    expect(find.byTooltip('移除图片'), findsOneWidget);
    await tap('发送');
    await t.tap(setup);
    await settle();
    await settle();
    expect(find.byType(AiSettingsScreen), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle();
    await settle();
    expect(setup, findsNothing);
    expect(t.widget<TextField>(field).controller!.text, question);
    expect(find.byTooltip('移除图片'), findsOneWidget);
    expect(client.requests, isEmpty);
    await t.runAsync(() async {
      await container
          .read(aiConfigStoreProvider)!
          .save(
            const AiConfig(
              apiKey: 'fixture',
              modelName: 'fixture',
              baseUrl: 'https://example.test',
            ),
          );
      container.invalidate(aiConfigFutureProvider);
      await container.read(agentControllerProvider.notifier).ensureConversation();
    });
    final id = container.read(agentControllerProvider).conversationId!;
    await settle();
    await tap('发送');
    for (var n = 0; n < 15 && find.text('收到图片', findRichText: true).evaluate().isEmpty; n++) {
      await settle();
    }
    expect(client.requests.single, (question, 'image/png', pic.bytes));
    expect(container.read(agentControllerProvider).error, isNull);
    expect(container.read(agentControllerProvider).conversationId, id);
    expect(find.byTooltip('新建对话'), findsOneWidget);
    expect(t.element(field), same(original));
    expect(t.getTopLeft(find.text('饮水').first), top);
    expect(Navigator.of(original).canPop(), isFalse);
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    await settle();
    expect(t.getTopLeft(field).dx, location);
    await openMenu();
    await t.binding.handlePopRoute();
    await settle();
    expect(client.requests, hasLength(1));
    await t.runAsync(() async {
      final rows = await container.read(agentRepositoryProvider)!.listRecentMessages(id);
      expect(rows.map((row) => row.content), ['[图片] $question', '收到图片']);
      expect(rows.first.imageBlobId, isNull);
      expect(await boot.database.select(boot.database.blobs).get(), isEmpty);
    });

    // A fresh shell reuses only the stored marker, not the previous hint timer.
    await t.pumpWidget(const SizedBox.shrink());
    await settle();
    t.view.physicalSize = const Size(320, 754);
    t.view.resetViewInsets();
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: HomeShell()),
      ),
    );
    await settle();
    await settle();
    expect(hint, findsNothing);
    await tap('发送');
    expect(hint, findsOneWidget);
    expect(t.getRect(hint).right, lessThan(t.getRect(send).left));
    expect(client.requests, hasLength(1));
  });
}
