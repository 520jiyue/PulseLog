import 'dart:convert';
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
import 'package:pulse_log/core/theme/app_theme.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/agent_controller.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';
import 'package:pulse_log/features/agent/services/photo_recognition.dart';
import 'package:pulse_log/features/agent/ui/record_photo.dart';
import 'package:pulse_log/features/daily_habits/daily_screen.dart';

const _cfg = AiConfig(
  baseUrl: 'https://example.test/v1',
  modelName: 'vision',
  apiKey: 'test-key',
  saveMealPhotos: false,
);
const _food =
    '{"kind":"meal","summary":"牛肉面一碗","calories_kcal":520,"carbs_g":67,"protein_g":24,"fat_g":16}';
const _nonMeal = '{"kind":"workout"}';
final _photo = RecordImage.fromBytes(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  ),
);

class _Vision extends OpenAiCompatibleClient {
  int calls = 0;
  ImageSource? source;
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
    expect(history, hasLength(1));
    expect(history.single.role, 'user');
    expect(imageBytes, _photo.bytes);
    expect(imageMime, 'image/png');
    expect(photoBlobId, isNull);
    return AgentReply(replyText: _food);
  }
}

Future<void> _tap(WidgetTester t, String label) async {
  final item = find.text(label).last;
  await t.ensureVisible(item);
  await t.tap(item);
  await t.pumpAndSettle();
}

void main() {
  test('拒绝跨类型、无关响应和损坏格式，保留营养零值', () {
    for (final raw in [_nonMeal, '{}', '没有识别到', '{"actions":[]}', '{"kind":"meal","summary":""}']) {
      expect(() => PhotoRecognition.parse(raw), throwsA(isA<AiProviderException>()));
    }
    final m = PhotoRecognition.parse(
      '{"kind":"meal","summary":"米饭","calories_kcal":-1,"protein_g":"NaN","fat_g":0}',
    );
    expect(m.calories, isNull);
    expect(m.protein, isNull);
    expect(m.fat, 0);
    expect(() => RecordImage.fromBytes(Uint8List(10)), throwsA(isA<AiProviderException>()));
  });

  testWidgets('拍照记餐回填后允许修改、手动保存一次，关闭照片留存不落库', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    late AppBootstrap boot;
    final client = _Vision();
    await t.runAsync(() async {
      final db = AppDatabase(NativeDatabase.memory());
      final defaults = await ProfileRepository(db).ensureDefaults();
      final dir = await Directory.systemTemp.createTemp('pulse-photo-');
      boot = AppBootstrap(
        database: db,
        vault: AttachmentVault(dir),
        keyStore: InMemoryKeyStore(),
        appDataDir: dir,
        profileId: defaults.profileId,
        manualSourceId: defaults.manualSourceId,
        vaultEncrypted: false,
      );
    });
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          appBootstrapProvider.overrideWith((_) async => boot),
          aiConfigFutureProvider.overrideWith((_) async => _cfg),
          aiProviderClientProvider.overrideWithValue(client),
          pickRecordImageProvider.overrideWithValue((source) async {
            client.source = source;
            return _photo;
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.build(Brightness.light),
          home: const DailyScreen(initialTab: 1),
        ),
      ),
    );
    await t.pumpAndSettle();
    await _tap(t, '记一餐');
    await _tap(t, '拍照识别');
    expect(client.source, ImageSource.camera);
    expect(client.calls, 0);
    await _tap(t, '开始识别');
    await _tap(t, '填入表单');
    expect(find.text('牛肉面一碗'), findsOneWidget);
    expect(find.text('520'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, '热量 (kcal，选填)'), '490');
    final db = boot.database;
    await t.runAsync(() async {
      expect(await db.select(db.mealLogs).get(), isEmpty);
    });
    await _tap(t, '保存饮食');
    await t.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final meal = (await db.select(db.mealLogs).get()).single;
      expect(meal.caloriesKcal, 490);
      expect(meal.proteinG, 24);
      expect(meal.photoBlobId, isNull);
      expect(await db.select(db.blobs).get(), isEmpty);
    });
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(() async {
      await db.close().timeout(const Duration(seconds: 3));
      await boot.appDataDir.delete(recursive: true);
    });
  });
}
