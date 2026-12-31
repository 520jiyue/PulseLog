import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/agent_models.dart';
import 'action_draft_parser.dart';
import 'ai_config_store.dart';

/// 脱敏异常（绝不包含 API Key）。
class AiProviderException implements Exception {
  const AiProviderException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 可插拔 AI 协议客户端接口。
abstract interface class AiProviderClient {
  Future<String> testConnection(AiConfig config);

  Future<AgentReply> send({
    required AiConfig config,
    required List<ChatTurn> history,
    required String systemPrompt,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
    String? photoBlobId,
  });
}

/// OpenAI 兼容协议直连客户端（基于 dart:io HttpClient，零额外依赖）。
class OpenAiCompatibleClient implements AiProviderClient {
  OpenAiCompatibleClient({
    this.connectTimeout = const Duration(seconds: 15),
    this.requestTimeout = const Duration(seconds: 45),
  });

  final Duration connectTimeout;
  final Duration requestTimeout;

  Uri _chatCompletionsUri(String baseUrl) {
    final clean = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.endsWith('/chat/completions')) {
      return Uri.parse(clean);
    }
    return Uri.parse('$clean/chat/completions');
  }

  @override
  Future<String> testConnection(AiConfig config) async {
    final urlErr = AiConfigStore.validateBaseUrl(config.baseUrl);
    if (urlErr != null) throw AiProviderException(urlErr);
    if (config.modelName.trim().isEmpty) {
      throw const AiProviderException('请先填写模型名称');
    }

    final payload = {
      'model': config.modelName.trim(),
      'messages': [
        {'role': 'user', 'content': '请只回复：连接成功'},
      ],
      'max_tokens': 24,
      'temperature': 0,
    };

    final body = await _postJson(config, payload);
    final content = _extractContent(body);
    return content.isEmpty ? '连接成功' : content;
  }

  @override
  Future<AgentReply> send({
    required AiConfig config,
    required List<ChatTurn> history,
    required String systemPrompt,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
    String? photoBlobId,
  }) async {
    final urlErr = AiConfigStore.validateBaseUrl(config.baseUrl);
    if (urlErr != null) throw AiProviderException(urlErr);
    if (config.modelName.trim().isEmpty) {
      throw const AiProviderException('请先在 AI 设置中填写模型名称');
    }

    final messages = <Map<String, Object?>>[
      {'role': 'system', 'content': systemPrompt},
    ];

    for (var i = 0; i < history.length; i++) {
      final turn = history[i];
      final isLastUser = i == history.length - 1 && turn.role == 'user' && imageBytes != null;
      if (isLastUser) {
        final b64 = base64Encode(imageBytes);
        messages.add({
          'role': 'user',
          'content': [
            {
              'type': 'text',
              'text': turn.content.trim().isEmpty
                  ? '请分析这张餐食照片的菜品、热量与营养素，并生成可确认的饮食草稿。'
                  : turn.content,
            },
            {
              'type': 'image_url',
              'image_url': {'url': 'data:$imageMime;base64,$b64'},
            },
          ],
        });
      } else {
        messages.add({'role': turn.role, 'content': turn.content});
      }
    }

    final payload = <String, Object?>{
      'model': config.modelName.trim(),
      'messages': messages,
      'temperature': 0.2,
    };

    final body = await _postJson(config, payload);
    final content = _extractContent(body);
    return ActionDraftParser.parse(
      content,
      modelName: config.modelName.trim(),
      photoBlobId: photoBlobId,
    );
  }

  Future<Map<String, dynamic>> _postJson(AiConfig config, Map<String, Object?> payload) async {
    final uri = _chatCompletionsUri(config.baseUrl);
    final client = HttpClient()..connectionTimeout = connectTimeout;

    try {
      final req = await client.postUrl(uri).timeout(connectTimeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      final key = config.apiKey.trim();
      if (key.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      }

      req.add(utf8.encode(jsonEncode(payload)));
      final resp = await req.close().timeout(requestTimeout);
      final text = await resp.transform(utf8.decoder).join().timeout(requestTimeout);

      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final safeMsg = _sanitizeError(resp.statusCode, text, key);
        throw AiProviderException(safeMsg);
      }

      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        throw const AiProviderException('模型响应不是合法的 JSON 对象');
      }
      return decoded;
    } on TimeoutException {
      throw const AiProviderException('请求超时，请检查网络或切换响应更快的模型');
    } on SocketException {
      throw const AiProviderException('无法连接到 API 地址，请检查网络与 Base URL');
    } on AiProviderException {
      rethrow;
    } catch (e) {
      throw AiProviderException(_redactKey('请求失败：$e', config.apiKey.trim()));
    } finally {
      client.close(force: true);
    }
  }

  String _extractContent(Map<String, dynamic> body) {
    final choices = body['choices'];
    if (choices is List && choices.isNotEmpty) {
      final first = choices.first;
      if (first is Map) {
        final msg = first['message'];
        if (msg is Map) {
          final content = msg['content'];
          if (content is String) return content;
          if (content is List) {
            return content
                .whereType<Map<dynamic, dynamic>>()
                .map((e) => e['text']?.toString() ?? '')
                .join('\n')
                .trim();
          }
        }
      }
    }
    return '';
  }

  String _sanitizeError(int statusCode, String rawBody, String key) {
    String detail = '';
    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is Map && decoded['error'] is Map) {
        detail = (decoded['error'] as Map)['message']?.toString() ?? '';
      } else if (decoded is Map && decoded['message'] != null) {
        detail = decoded['message'].toString();
      }
    } catch (_) {
      detail = rawBody.length > 160 ? rawBody.substring(0, 160) : rawBody;
    }
    final cleanDetail = _redactKey(detail.trim(), key);
    return switch (statusCode) {
      401 || 403 => 'API Key 无效或无权访问（HTTP $statusCode）',
      404 => '接口或模型不存在（HTTP 404），请检查 Base URL 与模型名',
      429 => '触发接口频率限制或额度不足（HTTP 429）',
      _ => cleanDetail.isEmpty ? '服务返回错误（HTTP $statusCode）' : '服务错误（HTTP $statusCode）：$cleanDetail',
    };
  }

  String _redactKey(String text, String key) {
    if (key.isEmpty) return text;
    return text.replaceAll(key, '[REDACTED]');
  }
}

/// 预留：原生 Gemini REST 适配器骨架（当前建议先使用 Gemini OpenAI 兼容端点）。
class GeminiNativeAdapter implements AiProviderClient {
  @override
  Future<String> testConnection(AiConfig config) =>
      throw const AiProviderException('原生 Gemini 协议暂为预留，请先切换为「OpenAI 兼容」并选择 Gemini 预设');

  @override
  Future<AgentReply> send({
    required AiConfig config,
    required List<ChatTurn> history,
    required String systemPrompt,
    Uint8List? imageBytes,
    String imageMime = 'image/jpeg',
    String? photoBlobId,
  }) => throw const AiProviderException('原生 Gemini 协议暂为预留，请先切换为「OpenAI 兼容」并选择 Gemini 预设');
}
