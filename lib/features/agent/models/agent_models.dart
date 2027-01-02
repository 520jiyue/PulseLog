import 'meal_time.dart';
import '../../workouts_sleep/sleep_workout_models.dart';

/// AI 服务协议类型。
enum AiProviderKind {
  openaiCompatible('openai_compatible', 'OpenAI 兼容'),
  geminiNative('gemini_native', '原生 Gemini（预留）');

  const AiProviderKind(this.code, this.label);

  final String code;
  final String label;

  static AiProviderKind fromCode(String? code) => AiProviderKind.values.firstWhere(
    (e) => e.code == code,
    orElse: () => AiProviderKind.openaiCompatible,
  );
}

/// 服务预设只提供地址，模型从当前账号获取。
class AiPreset {
  const AiPreset({required this.id, required this.label, required this.baseUrl});

  final String id;
  final String label;
  final String baseUrl;
}

const kAiPresets = <AiPreset>[
  AiPreset(
    id: 'gemini_compat',
    label: 'Gemini 兼容',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
  ),
  AiPreset(id: 'openai', label: 'OpenAI', baseUrl: 'https://api.openai.com/v1'),
  AiPreset(id: 'deepseek', label: 'DeepSeek', baseUrl: 'https://api.deepseek.com/v1'),
  AiPreset(id: 'qwen', label: '通义千问', baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1'),
  AiPreset(id: 'siliconflow', label: '硅基流动', baseUrl: 'https://api.siliconflow.cn/v1'),
  AiPreset(id: 'openrouter', label: 'OpenRouter', baseUrl: 'https://openrouter.ai/api/v1'),
  AiPreset(id: 'ollama', label: '本地 Ollama', baseUrl: 'http://10.0.2.2:11434/v1'),
];

/// 用户 BYOK AI 配置（API Key 仅存系统密钥库）。
class AiConfig {
  const AiConfig({
    this.provider = AiProviderKind.openaiCompatible,
    this.baseUrl = '',
    this.modelName = '',
    this.apiKey = '',
    this.saveMealPhotos = true,
    this.shareDailySummary = true,
  });

  final AiProviderKind provider;
  final String baseUrl;
  final String modelName;
  final String apiKey;
  final bool saveMealPhotos;
  final bool shareDailySummary;

  bool get isLocal => const {
    'localhost',
    '127.0.0.1',
    '10.0.2.2',
    '::1',
  }.contains(Uri.tryParse(baseUrl.trim())?.host.toLowerCase());

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      modelName.trim().isNotEmpty &&
      (isLocal || apiKey.trim().isNotEmpty);

  AiConfig copyWith({
    AiProviderKind? provider,
    String? baseUrl,
    String? modelName,
    String? apiKey,
    bool? saveMealPhotos,
    bool? shareDailySummary,
  }) => AiConfig(
    provider: provider ?? this.provider,
    baseUrl: baseUrl ?? this.baseUrl,
    modelName: modelName ?? this.modelName,
    apiKey: apiKey ?? this.apiKey,
    saveMealPhotos: saveMealPhotos ?? this.saveMealPhotos,
    shareDailySummary: shareDailySummary ?? this.shareDailySummary,
  );
}

/// 菜品明细估算项。
class FoodItemEstimate {
  const FoodItemEstimate({required this.name, this.portion = '', this.caloriesKcal});

  final String name;
  final String portion;
  final double? caloriesKcal;

  Map<String, Object?> toJson() => {
    'name': name,
    if (portion.isNotEmpty) 'portion': portion,
    if (caloriesKcal != null) 'calories_kcal': caloriesKcal,
  };

  static FoodItemEstimate? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    return FoodItemEstimate(
      name: name,
      portion: raw['portion']?.toString().trim() ?? '',
      caloriesKcal: _toDouble(raw['calories_kcal']),
    );
  }
}

/// AI 生成的结构化草稿动作（用户确认后才落库）。
sealed class AgentDraftAction {
  const AgentDraftAction();

  String get kind;
  Map<String, Object?> toJson();

  static AgentDraftAction? fromJson(Map<String, dynamic> map) {
    final kind = map['kind']?.toString() ?? map['type']?.toString() ?? '';
    switch (kind) {
      case 'meal':
        final summary = map['summary']?.toString().trim() ?? '';
        if (summary.isEmpty) return null;
        final rawItems = map['items'];
        final items = <FoodItemEstimate>[];
        if (rawItems is List) {
          for (final item in rawItems) {
            final parsed = FoodItemEstimate.fromJson(item);
            if (parsed != null) items.add(parsed);
          }
        }
        return MealDraftAction(
          mealType: map['meal_type']?.toString().trim() ?? 'unknown',
          time: MealTime.decode(map['meal_time']),
          summary: summary,
          items: items,
          caloriesKcal: _toDouble(map['calories_kcal']),
          proteinG: _toDouble(map['protein_g']),
          carbsG: _toDouble(map['carbs_g']),
          fatG: _toDouble(map['fat_g']),
          note: map['note']?.toString().trim() ?? '',
          photoBlobId: map['photo_blob_id']?.toString(),
        );
      case 'water':
        final ml = _toInt(map['amount_ml']);
        if (ml == null || ml <= 0 || ml > 5000) return null;
        return WaterDraftAction(
          amountMl: ml,
          drinkType: map['drink_type']?.toString().trim() ?? 'water',
          note: map['note']?.toString().trim() ?? '',
        );
      case 'workout':
        final mins = _toInt(map['duration_minutes']);
        if (mins == null || mins <= 0 || mins > 1440) return null;
        final raw = map['activity_type']?.toString().trim() ?? '';
        final type = WorkoutActivityType.codes[raw] ?? WorkoutActivityType.detect(raw);
        final draft = WorkoutDraftAction(
          activityType: type.code,
          durationMinutes: mins,
          distanceMeters: _toDouble(map['distance_meters']),
          caloriesKcal: _toDouble(map['calories_kcal']),
          avgHr: _toDouble(map['avg_hr']),
          maxHr: _toDouble(map['max_hr']),
          note: map['note']?.toString().trim() ?? '',
        );
        return draft.error == null ? draft : null;
      case 'vital':
        final metric = map['metric_type']?.toString().trim() ?? '';
        final value = _toDouble(map['value']);
        if (value == null ||
            !value.isFinite ||
            !const {
              'weight',
              'height',
              'resting_hr',
              'spo2',
              'blood_glucose',
              'temperature',
              'body_temp',
              'blood_pressure',
            }.contains(metric)) {
          return null;
        }
        if (metric == 'blood_pressure' && _toDouble(map['secondary_value']) == null) return null;
        return VitalDraftAction(
          metricType: metric == 'body_temp' ? 'temperature' : metric,
          value: value,
          unit: map['unit']?.toString().trim() ?? '',
          secondaryValue: _toDouble(map['secondary_value']),
          note: map['note']?.toString().trim() ?? '',
        );
      default:
        return null;
    }
  }
}

class MealDraftAction extends AgentDraftAction {
  const MealDraftAction({
    this.time,
    required this.mealType,
    required this.summary,
    this.items = const [],
    this.caloriesKcal,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.note = '',
    this.photoBlobId,
  });

  final MealTime? time;
  final String mealType;
  final String summary;
  final List<FoodItemEstimate> items;
  final double? caloriesKcal;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final String note;
  final String? photoBlobId;

  @override
  String get kind => 'meal';

  MealDraftAction copyWith({
    MealTime? time,
    String? mealType,
    String? summary,
    List<FoodItemEstimate>? items,
    double? caloriesKcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
    String? note,
    String? photoBlobId,
  }) => MealDraftAction(
    time: time ?? this.time,
    mealType: mealType ?? this.mealType,
    summary: summary ?? this.summary,
    items: items ?? this.items,
    caloriesKcal: caloriesKcal ?? this.caloriesKcal,
    proteinG: proteinG ?? this.proteinG,
    carbsG: carbsG ?? this.carbsG,
    fatG: fatG ?? this.fatG,
    note: note ?? this.note,
    photoBlobId: photoBlobId ?? this.photoBlobId,
  );

  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    if (time != null) 'meal_time': time!.toJson(),
    'meal_type': mealType,
    'summary': summary,
    if (items.isNotEmpty) 'items': items.map((e) => e.toJson()).toList(),
    if (caloriesKcal != null) 'calories_kcal': caloriesKcal,
    if (proteinG != null) 'protein_g': proteinG,
    if (carbsG != null) 'carbs_g': carbsG,
    if (fatG != null) 'fat_g': fatG,
    if (note.isNotEmpty) 'note': note,
    if (photoBlobId != null) 'photo_blob_id': photoBlobId,
  };
}

class WaterDraftAction extends AgentDraftAction {
  const WaterDraftAction({required this.amountMl, this.drinkType = 'water', this.note = ''});

  final int amountMl;
  final String drinkType;
  final String note;

  @override
  String get kind => 'water';

  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    'amount_ml': amountMl,
    'drink_type': drinkType,
    if (note.isNotEmpty) 'note': note,
  };
}

class WorkoutDraftAction extends AgentDraftAction {
  const WorkoutDraftAction({
    required this.activityType,
    required this.durationMinutes,
    this.avgHr,
    this.maxHr,
    this.distanceMeters,
    this.caloriesKcal,
    this.note = '',
  });

  final String activityType;
  final int durationMinutes;
  final double? avgHr, maxHr;
  String? get error {
    if (durationMinutes < 1 || durationMinutes > 1440) return '时长请填写 1 到 1440 分钟';
    if ([distanceMeters, caloriesKcal].whereType<double>().any((v) => !v.isFinite || v < 0)) {
      return '距离和消耗不能为负数';
    }
    if ([avgHr, maxHr].whereType<double>().any((v) => !v.isFinite || v <= 0 || v > 300)) {
      return '请检查心率数值和单位';
    }
    if (avgHr != null && maxHr != null && avgHr! > maxHr!) return '最高心率不能低于平均心率';
    return null;
  }

  final double? distanceMeters;
  final double? caloriesKcal;
  final String note;

  @override
  String get kind => 'workout';

  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    'activity_type': activityType,
    'duration_minutes': durationMinutes,
    if (avgHr != null) 'avg_hr': avgHr,
    if (maxHr != null) 'max_hr': maxHr,
    if (distanceMeters != null) 'distance_meters': distanceMeters,
    if (caloriesKcal != null) 'calories_kcal': caloriesKcal,
    if (note.isNotEmpty) 'note': note,
  };
}

class VitalDraftAction extends AgentDraftAction {
  const VitalDraftAction({
    required this.metricType,
    required this.value,
    required this.unit,
    this.secondaryValue,
    this.note = '',
  });

  final String metricType;
  final double value;
  final String unit;
  final double? secondaryValue;
  final String note;

  @override
  String get kind => 'vital';

  @override
  Map<String, Object?> toJson() => {
    'kind': kind,
    'metric_type': metricType,
    'value': value,
    'unit': unit,
    if (secondaryValue != null) 'secondary_value': secondaryValue,
    if (note.isNotEmpty) 'note': note,
  };
}

enum DraftStatus {
  pending('pending'),
  confirmed('confirmed'),
  discarded('discarded');

  const DraftStatus(this.code);
  final String code;

  static DraftStatus fromCode(String? code) =>
      DraftStatus.values.firstWhere((e) => e.code == code, orElse: () => DraftStatus.pending);
}

class AgentDraftEnvelope {
  const AgentDraftEnvelope({
    required this.id,
    required this.action,
    this.status = DraftStatus.pending,
  });

  final String id;
  final AgentDraftAction action;
  final DraftStatus status;

  AgentDraftEnvelope copyWith({AgentDraftAction? action, DraftStatus? status}) =>
      AgentDraftEnvelope(id: id, action: action ?? this.action, status: status ?? this.status);

  Map<String, Object?> toJson() => {'id': id, 'status': status.code, 'action': action.toJson()};

  static AgentDraftEnvelope? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    final actionRaw = raw['action'];
    if (id.isEmpty || actionRaw is! Map) return null;
    final action = AgentDraftAction.fromJson(actionRaw.map((k, v) => MapEntry(k.toString(), v)));
    if (action == null) return null;
    return AgentDraftEnvelope(
      id: id,
      action: action,
      status: DraftStatus.fromCode(raw['status']?.toString()),
    );
  }
}

class ChatTurn {
  const ChatTurn({required this.role, required this.content});

  final String role;
  final String content;
}

class AgentReply {
  const AgentReply({required this.replyText, this.drafts = const [], this.modelName});

  final String replyText;
  final List<AgentDraftEnvelope> drafts;
  final String? modelName;
}

double? _toDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

int? _toInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v.trim()) ?? double.tryParse(v.trim())?.round();
  return null;
}
