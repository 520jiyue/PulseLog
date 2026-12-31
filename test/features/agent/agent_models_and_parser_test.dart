import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/action_draft_parser.dart';
import 'package:pulse_log/features/agent/services/ai_config_store.dart';

void main() {
  test('ActionDraftParser 解析纯 JSON、Markdown 代码块与残缺回复', () {
    const rawJson = '''
{
  "reply": "看起来是一份高蛋白午餐。",
  "actions": [
    {
      "kind": "meal",
      "meal_type": "lunch",
      "summary": "鸡胸肉沙拉配糙米",
      "items": [{"name": "鸡胸肉", "portion": "150g", "calories_kcal": 240}],
      "calories_kcal": 510,
      "protein_g": 42,
      "carbs_g": 48,
      "fat_g": 12
    },
    {"kind": "water", "amount_ml": 350, "drink_type": "water"},
    {"kind": "workout", "activity_type": "running", "duration_minutes": 32, "distance_meters": 5000},
    {"kind": "vital", "metric_type": "blood_pressure", "value": 118, "secondary_value": 76, "unit": "mmHg"}
  ]
}
''';
    final reply = ActionDraftParser.parse(
      rawJson,
      modelName: 'gemini-2.5-flash',
      photoBlobId: 'blob_1',
    );
    expect(reply.replyText, '看起来是一份高蛋白午餐。');
    expect(reply.drafts.length, 4);
    final meal = reply.drafts[0].action as MealDraftAction;
    expect(meal.summary, '鸡胸肉沙拉配糙米');
    expect(meal.photoBlobId, 'blob_1');
    expect(meal.items.first.name, '鸡胸肉');
    expect((reply.drafts[1].action as WaterDraftAction).amountMl, 350);
    expect((reply.drafts[2].action as WorkoutDraftAction).durationMinutes, 32);
    expect((reply.drafts[3].action as VitalDraftAction).secondaryValue, 76);

    final fenced = ActionDraftParser.parse('好的：\n```json\n{"reply":"已识别","actions":[]}\n```');
    expect(fenced.replyText, '已识别');
    expect(fenced.drafts, isEmpty);

    final plain = ActionDraftParser.parse('今天多喝温水，早点休息。');
    expect(plain.replyText, '今天多喝温水，早点休息。');
    expect(plain.drafts, isEmpty);
  });

  test('AiConfigStore.validateBaseUrl 拒绝公网 HTTP 并放行 HTTPS 与本机地址', () {
    expect(AiConfigStore.validateBaseUrl('https://api.openai.com/v1'), isNull);
    expect(AiConfigStore.validateBaseUrl('http://10.0.2.2:11434/v1'), isNull);
    expect(AiConfigStore.validateBaseUrl('http://localhost:11434/v1'), isNull);
    expect(AiConfigStore.validateBaseUrl('http://api.example.com/v1'), isNotNull);
    expect(AiConfigStore.validateBaseUrl(''), isNotNull);
  });
}
