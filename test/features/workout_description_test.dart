import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/agent_controller.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';
import 'package:pulse_log/features/workouts_sleep/workout_description.dart';
import 'package:pulse_log/features/workouts_sleep/workout_editor.dart';

class _TextClient extends OpenAiCompatibleClient {
  final requests = <String>[];
  @override
  Future<AgentReply> send({
    required AiConfig config,
    required List<ChatTurn> history,
    required String systemPrompt,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
    String? photoBlobId,
  }) async {
    expect(imageBytes, isNull);
    expect(photoBlobId, isNull);
    requests.add(history.single.content);
    return const AgentReply(replyText: '{"patch":{"activity_type":"back","duration_minutes":45}}');
  }
}

void main() {
  test('描述识别时长、距离、消耗和心率，组次和重量保留为文字', () {
    expect(WorkoutDescription.parse('爬坡 35 分钟，3.5 公里，平均心率 132，最高 168，消耗 240 千卡'), {
      'activity_type': 'incline',
      'duration_minutes': 35,
      'distance_meters': 3500,
      'avg_hr': 132,
      'max_hr': 168,
      'calories_kcal': 240,
    });
    expect(WorkoutDescription.parse('练背 45 分钟，划船 4 组，每组 12 次，重量 35 kg'), {
      'activity_type': 'back',
      'duration_minutes': 45,
    });
    expect(WorkoutDescription.parse('卧推 60kg 4组 10次'), {'activity_type': 'chest'});
    expect(WorkoutDescription.parse('跑了 3000 米，半小时')['distance_meters'], 3000);
    expect(WorkoutDescription.parse('快走半小时')['duration_minutes'], 30);
    expect(WorkoutDescription.parse('骑行一个半小时')['duration_minutes'], 90);
    expect(WorkoutDescription.parse('徒步1小时15分钟')['duration_minutes'], 75);
    expect(WorkoutDescription.parse('今天休息'), isEmpty);
  });

  testWidgets('运动只接受文字，实时填入只走本机，手动修改优先，AI 仅收到描述', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final client = _TextClient();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          aiProviderClientProvider.overrideWithValue(client),
          aiConfigFutureProvider.overrideWith(
            (_) async => const AiConfig(
              baseUrl: 'https://example.test/v1',
              modelName: 'demo',
              apiKey: 'test',
            ),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(onPressed: () => showWorkoutEditor(ctx), child: const Text('打开')),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('打开'));
    await t.pumpAndSettle();
    expect(find.text('拍照识别'), findsNothing);
    expect(find.text('相册'), findsNothing);
    expect(find.text('选择运动项目'), findsOneWidget);
    final description = find.byKey(const ValueKey('workout-description'));
    await t.enterText(description, '爬坡 35 分钟，3 公里，平均心率 132');
    await t.pumpAndSettle();
    for (final value in ['爬坡', '35', '3', '132']) {
      expect(find.text(value), findsOneWidget);
    }
    await t.enterText(find.widgetWithText(TextField, '时长（分钟）*'), '50');
    const second = '练背45分钟，四组引体向上';
    await t.enterText(description, second);
    await t.pumpAndSettle();
    expect(find.text('背部训练'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.text('132'), findsNothing);
    expect(client.requests, isEmpty);
    await t.tap(find.text('AI 填入'));
    await t.pumpAndSettle();
    expect(client.requests, [second]);
    expect(find.text('50'), findsOneWidget);
    expect(find.text(second), findsOneWidget);
    expect(find.text('保存运动'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
