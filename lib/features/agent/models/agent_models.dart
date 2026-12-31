import 'meal_time.dart';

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

/// 常用 OpenAI 兼容端点预设（方便用户一键填入 Base URL 与视觉模型名）。
class AiPreset {
  const AiPreset({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.modelName,
    required this.hint,
  });

  final String id;
  final String label;
  final String baseUrl;
  final String modelName;
  final String hint;
}

const kAiPresets = <AiPreset>[
  AiPreset(
    id: 'gemini_compat',
    label: 'Gemini 兼容',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    modelName: 'gemini-2.5-flash',
    hint: '多模态识图快且准确',
  ),
  AiPreset(
    id: 'openai',
    label: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    modelName: 'gpt-4o-mini',
    hint: '官方 gpt-4o / gpt-4o-mini',
  ),
  AiPreset(
    id: 'deepseek',
    label: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    modelName: 'deepseek-chat',
    hint: '文字记账与复盘快且便宜（官方暂不支持拍照识图）',
  ),
  AiPreset(
    id: 'qwen',
    label: '通义千问',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    modelName: 'qwen-vl-plus',
    hint: '国内直连友好，支持餐食识图',
  ),
  AiPreset(
    id: 'siliconflow',
    label: '硅基流动',
    baseUrl: 'https://api.siliconflow.cn/v1',
    modelName: 'Qwen/Qwen2.5-VL-72B-Instruct',
    hint: '开源视觉模型高性价比',
  ),
  AiPreset(
    id: 'openrouter',
    label: 'OpenRouter',
    baseUrl: 'https://openrouter.ai/api/v1',
    modelName: 'google/gemini-2.5-flash',
    hint: '统一路由多家模型',
  ),
  AiPreset(
    id: 'ollama',
    label: '本地 Ollama',
    baseUrl: 'http://10.0.2.2:11434/v1',
    modelName: 'llava',
    hint: '模拟器访问宿主机本地模型',
  ),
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

  bool get isConfigured {
    if (baseUrl.trim().isEmpty || modelName.trim().isEmpty) return false;
    final lower = baseUrl.toLowerCase();
    final isLocal =
        lower.contains('://localhost') ||
        lower.contains('://127.0.0.1') ||
        lower.contains('://10.0.2.2');
    if (isLocal) return true;
    return apiKey.trim().isNotEmpty;
  }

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
        return WorkoutDraftAction(
          activityType: map['activity_type']?.toString().trim() ?? 'running',
          durationMinutes: mins,
          distanceMeters: _toDouble(map['distance_meters']),
          caloriesKcal: _toDouble(map['calories_kcal']),
          note: map['note']?.toString().trim() ?? '',
        );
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
    this.distanceMeters,
    this.caloriesKcal,
    this.note = '',
  });

  final String activityType;
  final int durationMinutes;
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
