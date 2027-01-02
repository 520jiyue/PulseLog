import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../models/agent_models.dart';

/// 容错解析大模型返回的结构化 JSON 回复与动作草稿列表。
abstract final class ActionDraftParser {
  static const _uuid = Uuid();

  static AgentReply parse(
    String rawText, {
    String? modelName,
    String? photoBlobId,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return AgentReply(replyText: '模型返回了空内容，请重试。', modelName: modelName);
    }

    final jsonText = _extractJsonObject(trimmed);
    if (jsonText != null) {
      try {
        final decoded = jsonDecode(jsonText);
        if (decoded is Map) {
          final map = decoded.map((k, v) => MapEntry(k.toString(), v));
          // A code sample or JSON translation inside a normal answer
          // must not replace the surrounding explanation.
          if (!map.containsKey('actions') && !map.containsKey('reply')) {
            return AgentReply(replyText: trimmed, modelName: modelName);
          }
          final reply = map['reply']?.toString().trim() ??
              map['message']?.toString().trim() ??
              '';
          final drafts = <AgentDraftEnvelope>[];
          final rawActions = map['actions'];
          if (rawActions is List) {
            for (final item in rawActions) {
              if (item is! Map) continue;
              final action = AgentDraftAction.fromJson(
                item.map((k, v) => MapEntry(k.toString(), v)),
              );
              if (action == null) continue;
              final enriched = (action is MealDraftAction &&
                      action.photoBlobId == null &&
                      photoBlobId != null)
                  ? action.copyWith(photoBlobId: photoBlobId)
                  : action;
              drafts.add(AgentDraftEnvelope(id: _uuid.v4(), action: enriched));
            }
          }
          return AgentReply(
            replyText: reply.isEmpty
                ? (drafts.isNotEmpty ? '已帮你整理好草稿，请确认后记录：' : trimmed)
                : reply,
            drafts: drafts,
            modelName: modelName,
          );
        }
      } catch (_) {
        // 解析失败时安全降级为纯文本回复
      }
    }

    return AgentReply(replyText: trimmed, modelName: modelName);
  }

  static String? _extractJsonObject(String text) {
    // 1. 直接就是 JSON 对象
    if (text.startsWith('{') && text.endsWith('}')) return text;

    // 2. Markdown ```json ... ``` 代码块
    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)\s*```', caseSensitive: false)
        .firstMatch(text);
    if (fence != null) {
      final inner = fence.group(1)?.trim();
      if (inner != null && inner.startsWith('{') && inner.endsWith('}')) {
        return inner;
      }
    }

    // 3. 截出首个 { 到最后一个 }
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start >= 0 && end > start) {
      return text.substring(start, end + 1);
    }
    return null;
  }

  static String encodeDrafts(List<AgentDraftEnvelope> drafts) =>
      jsonEncode(drafts.map((e) => e.toJson()).toList());

  static List<AgentDraftEnvelope> decodeDrafts(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! List) return const [];
      final out = <AgentDraftEnvelope>[];
      for (final item in decoded) {
        final parsed = AgentDraftEnvelope.fromJson(item);
        if (parsed != null) out.add(parsed);
      }
      return out;
    } catch (_) {
      return const [];
    }
  }
}
