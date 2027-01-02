import 'dart:convert';

import '../../workouts_sleep/sleep_workout_models.dart';
import '../models/agent_models.dart';
import 'ai_provider_client.dart';

/// Only the correction text goes to the model, never a record ID or a health archive.
abstract final class WorkoutAdjustment {
  static Future<WorkoutDraftAction> propose({
    required AiProviderClient client,
    required AiConfig config,
    required WorkoutDraftAction current,
    required String instruction,
  }) async {
    final patch = await extract(client: client, config: config, instruction: instruction);
    return _merge(current, patch);
  }

  static Future<Map<String, Object>> extract({
    required AiProviderClient client,
    required AiConfig config,
    required String instruction,
  }) async {
    if (!config.isConfigured) throw const AiProviderException('请先配置 AI 助手，也可直接填写下方数据');
    if (config.provider == AiProviderKind.geminiNative) throw const AiProviderException('请使用兼容接口');
    final reply = await client.send(
      config: config,
      history: [ChatTurn(role: 'user', content: instruction)],
      systemPrompt:
          '''从本次单项运动描述或修正指令中提取明确指定的项目和数据。组数、次数、负重和坡度不要当作时长、距离、热量或心率。仅输出 JSON，例如 {"patch":{"activity_type":"incline","duration_minutes":35,"avg_hr":132}}。
可用字段 activity_type、duration_minutes（整数分钟）、distance_meters（米）、calories_kcal、avg_hr（平均心率）、max_hr（最高心率）。
类型代码：${WorkoutActivityType.prompt}。
省略所有未要求修改的字段。只允许绝对值，不能推测消耗、心率或缺失字段，不能删除、修改时间或其他记录。指令不明确时返回 {"patch":{}}。''',
    );
    return _parse(instruction, reply.replyText);
  }

  static WorkoutDraftAction apply(WorkoutDraftAction current, String instruction, String raw) =>
      _merge(current, _parse(instruction, raw));

  static Map<String, Object> _parse(String instruction, String raw) {
    const invalid = AiProviderException('没识别到明确的修改，请写出项目和新数值');
    final body = raw
        .trim()
        .replaceFirst(RegExp(r'^\x60{3}(?:json)?\s*'), '')
        .replaceFirst(RegExp(r'\s*\x60{3}$'), '');
    final Object? data;
    try {
      data = jsonDecode(body);
    } on FormatException {
      throw invalid;
    }
    if (data is! Map || data['patch'] is! Map) throw invalid;
    final patch = data['patch'] as Map;
    const allowed = {
      'activity_type',
      'duration_minutes',
      'distance_meters',
      'calories_kcal',
      'avg_hr',
      'max_hr',
    };
    if (patch.isEmpty || patch.keys.any((k) => !allowed.contains(k))) throw invalid;
    if (patch.containsKey('activity_type') &&
        !WorkoutActivityType.codes.containsKey(patch['activity_type'])) {
      throw invalid;
    }
    for (final key in patch.keys.where((k) => k != 'activity_type')) {
      final v = patch[key];
      if (v is! num || !v.isFinite || v < 0 || (key == 'duration_minutes' && v != v.round())) {
        throw invalid;
      }
      if ((key == 'avg_hr' || key == 'max_hr') && !mentionsReading(instruction, v.toDouble())) {
        throw invalid;
      }
    }
    return Map<String, Object>.from(patch);
  }

  static WorkoutDraftAction _merge(WorkoutDraftAction current, Map<String, Object> patch) {
    final parsed = AgentDraftAction.fromJson({...current.toJson(), ...patch});
    if (parsed is! WorkoutDraftAction || parsed.error != null) {
      throw const AiProviderException('请核对时长、距离、热量和心率，最高心率应不低于平均心率');
    }
    return parsed;
  }

  static bool mentionsReading(String input, double value) =>
      RegExp(r'心率|心跳|bpm|heart rate', caseSensitive: false).hasMatch(input) &&
      RegExp(r'\d+(?:\.\d+)?').allMatches(input).any((m) => double.tryParse(m[0]!) == value);
}
