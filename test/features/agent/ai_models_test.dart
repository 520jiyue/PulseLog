import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/theme/app_theme.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/agent_controller.dart';
import 'package:pulse_log/features/agent/services/ai_config_store.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';
import 'package:pulse_log/features/agent/ui/ai_settings_screen.dart';

class _Store implements AiConfigStore {
  AiConfig saved = const AiConfig();
  @override
  Future<AiConfig> load() async => saved;
  @override
  Future<void> save(AiConfig c) async {
    saved = c;
  }

  @override
  Future<void> savePrivacy(AiConfig c) async {
    saved = saved.copyWith(
      saveMealPhotos: c.saveMealPhotos,
      shareDailySummary: c.shareDailySummary,
    );
  }

  @override
  Future<void> clearApiKey() async {
    saved = saved.copyWith(apiKey: '');
  }
}

class _Client extends OpenAiCompatibleClient {
  int queries = 0;
  bool offline = false;
  @override
  Future<List<AiModelOption>> listModels(AiConfig config) async {
    queries++;
    if (offline) throw const AiProviderException('列表不可用');
    return const [
      AiModelOption('text-a'),
      AiModelOption('vision-b', name: '看图模型', imageInput: true),
    ];
  }

  @override
  Future<String> testConnection(AiConfig config) async => 'ok';
}

void main() {
  Future<void> open(WidgetTester t, _Store store, _Client client, {bool compact = false}) async {
    await t.binding.setSurfaceSize(compact ? const Size(320, 640) : const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          aiConfigStoreProvider.overrideWithValue(store),
          aiProviderClientProvider.overrideWithValue(client),
        ],
        child: MaterialApp(
          theme: AppTheme.build(compact ? Brightness.dark : Brightness.light),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(compact ? 1.3 : 1)),
            child: child!,
          ),
          home: const AiSettingsScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String title) async {
    final target = find.text(title).last;
    await t.ensureVisible(target);
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('选择服务，获取和筛选，测试不会提前保存，切换服务清除旧密钥', (t) async {
    final store = _Store();
    final client = _Client();
    await open(t, store, client);
    await tap(t, '选择服务商');
    await tap(t, 'DeepSeek');
    final field = find.byKey(const ValueKey('ai-key'));
    await t.enterText(field, 'test-key');
    await t.pumpAndSettle();
    expect(client.queries, 0);
    await tap(t, '选择模型');
    expect(client.queries, 1);
    await tap(t, '可识图');
    expect(find.text('text-a'), findsNothing);
    await t.enterText(find.byType(TextField).last, 'VISION');
    await t.pumpAndSettle();
    await tap(t, '看图模型');
    await tap(t, '测试连接');
    expect(find.text('文字连接成功'), findsOneWidget);
    expect(store.saved.baseUrl, isEmpty);
    await tap(t, '保存配置');
    expect(store.saved.modelName, 'vision-b');
    expect(store.saved.apiKey, 'test-key');
    await tap(t, 'DeepSeek');
    await tap(t, 'OpenAI');
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.text('vision-b'), findsNothing);
    await tap(t, '共享近 7 天摘要');
    expect(store.saved.shareDailySummary, isFalse);
    expect(store.saved.apiKey, 'test-key');
    expect(store.saved.modelName, 'vision-b');
  });

  testWidgets('暗色窄屏大字，列表失败后可重试或手填，本机无需密钥', (t) async {
    final store = _Store()..saved = const AiConfig(baseUrl: 'http://127.0.0.1:11434/v1');
    final client = _Client()..offline = true;
    await open(t, store, client, compact: true);
    await tap(t, '选择模型');
    expect(find.text('列表不可用'), findsOneWidget);
    await tap(t, '重新获取');
    expect(client.queries, 2);
    await tap(t, '手动填写');
    await t.enterText(find.byType(TextFormField), 'local-model:8b');
    await t.pumpAndSettle();
    await tap(t, '使用此模型');
    await tap(t, '保存配置');
    expect(store.saved.modelName, 'local-model:8b');
    expect(t.takeException(), isNull);
  });
}
