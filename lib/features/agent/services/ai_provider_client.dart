import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../../../core/diagnostics/diagnostic_log.dart';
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

/// 服务端声明的能力仅作筛选提示，实际可用性由聊天接口决定。
class AiModelOption {
  const AiModelOption(this.id, {this.name = '', this.imageInput = false});
  final String id;
  final String name;
  final bool imageInput;

  static List<AiModelOption> parse(Object? body) {
    final rows = body is Map ? body['data'] ?? body['models'] : body;
    if (rows is! List) throw const AiProviderException('服务未提供模型列表，可手动填写模型 ID');
    final options = <String, AiModelOption>{};
    for (final row in rows) {
      final item = row is Map ? row : {'id': row};
      final id = item['id'] ?? item['model'] ?? item['name'];
      if (id is! String ||
          id.trim().isEmpty ||
          id.length > 512 ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(id)) {
        continue;
      }
      final name = item['name'];
      final arch = item['architecture'];
      final inputs = item['input_modalities'] ?? (arch is Map ? arch['input_modalities'] : null);
      final key = id.trim();
      options[key] = AiModelOption(
        key,
        name: name is String && name.trim() != key ? name.trim() : '',
        imageInput: inputs is List && inputs.contains('image'),
      );
    }
    return options.values.toList()
      ..sort((a, b) => a.id.toLowerCase().compareTo(b.id.toLowerCase()));
  }
}

/// 可插拔 AI 协议客户端接口。
abstract interface class AiProviderClient {
  Future<List<AiModelOption>> listModels(AiConfig config);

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

  Uri _endpoint(AiConfig config, String route) {
    final error = AiConfigStore.validateBaseUrl(config.baseUrl);
    if (error != null) throw AiProviderException(error);
    final root = AiConfigStore.endpoint(config.baseUrl)
        .replaceFirst(RegExp(r'/(chat/completions|models)$'), '');
    return Uri.parse('$root/$route');
  }

  @override
  Future<List<AiModelOption>> listModels(AiConfig config) async {
    final body = await _request(config, _endpoint(config, 'models'));
    return AiModelOption.parse(body);
  }

  @override
  Future<String> testConnection(AiConfig config) async {
    final urlErr = AiConfigStore.validateBaseUrl(config.baseUrl);
    if (urlErr != null) throw AiProviderException(urlErr);
    if (config.modelName.trim().isEmpty) {
      throw const AiProviderException('请先选择对话模型');
    }

    final payload = {
      'model': config.modelName.trim(),
      'messages': [
        {'role': 'user', 'content': '请只回复：连接成功'},
      ],
      'max_tokens': 24,
      'temperature': 0,
    };

    final body = await _postJson(config, utf8.encode(jsonEncode(payload)), test: true);
    final content = _extractContent(body);
    if (content.trim().isEmpty) throw const AiProviderException('模型没有返回文字，请换用对话模型重试');
    return content;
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
      throw const AiProviderException('请先在 AI 设置中选择对话模型');
    }

    final model = config.modelName.trim();
    final payload = imageBytes != null && imageBytes.length >= 64 * 1024
        ? await _photoBytes(model, history, systemPrompt, imageBytes, imageMime)
        : _chatBytes(model, history, systemPrompt, imageBytes, imageMime);
    final body = await _postJson(config, payload);
    final content = _extractContent(body);
    return ActionDraftParser.parse(
      content,
      modelName: config.modelName.trim(),
      photoBlobId: photoBlobId,
    );
  }

  static Uint8List _chatBytes(
    String model,
    List<ChatTurn> history,
    String systemPrompt,
    Uint8List? imageBytes,
    String imageMime,
  ) {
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
            {'type': 'text', 'text': turn.content.trim().isEmpty ? '请看这张图片。' : turn.content},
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

    final payload = <String, Object?>{'model': model, 'messages': messages, 'temperature': 0.2};

    return utf8.encode(jsonEncode(payload));
  }

  // Encode only the request body in the worker. Credentials stay on the HTTP client.
  static Future<Uint8List> _photoBytes(
    String model,
    List<ChatTurn> history,
    String prompt,
    Uint8List image,
    String mime,
  ) => Isolate.run(() => _chatBytes(model, history, prompt, image, mime));

  Future<Map<String, dynamic>> _postJson(
    AiConfig config,
    List<int> payload, {
    bool test = false,
  }) async {
    final body = await _request(config, _endpoint(config, 'chat/completions'), payload, test);
    if (body is! Map<String, dynamic>) throw const AiProviderException('模型响应格式有误');
    return body;
  }

  Future<Object?> _request(
    AiConfig config,
    Uri uri, [
    List<int>? payload,
    bool test = false,
  ]) async {
    final listing = payload == null;
    final operation = listing
        ? Operation.aiModels
        : test
        ? Operation.aiTest
        : Operation.aiChat;
    final elapsed = Stopwatch()..start();
    int? status;
    Object? failure;
    var ok = false;
    final timeout = listing && requestTimeout > const Duration(seconds: 15)
        ? const Duration(seconds: 15)
        : requestTimeout;
    final client = HttpClient()..connectionTimeout = connectTimeout;

    try {
      final req = await client.openUrl(listing ? 'GET' : 'POST', uri).timeout(connectTimeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (!listing) {
        req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      }
      final key = config.apiKey.trim();
      if (key.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      }

      if (!listing) req.add(payload);
      final resp = await req.close().timeout(timeout);
      status = resp.statusCode;
      if (listing && resp.statusCode != 200) {
        throw AiProviderException(switch (resp.statusCode) {
          401 || 403 => '密钥无效或没有查看模型的权限',
          404 || 405 => '服务未提供模型列表，请检查地址或手动填写',
          429 => '请求过于频繁，请稍后刷新',
          _ => '无法获取模型列表（HTTP ${resp.statusCode}）',
        });
      }
      final bytes = await resp
          .fold<BytesBuilder>(BytesBuilder(copy: false), (buffer, chunk) {
            if (listing && buffer.length + chunk.length > 8 * 1024 * 1024) {
              throw const AiProviderException('模型列表过大，可手动填写模型 ID');
            }
            return buffer..add(chunk);
          })
          .timeout(timeout);
      final text = utf8.decode(bytes.takeBytes());
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw AiProviderException(_sanitizeError(resp.statusCode, text, key));
      }
      final body = jsonDecode(text);
      ok = true;
      return body;
    } on FormatException catch (e) {
      failure = e;
      throw AiProviderException(listing ? '无法读取列表，请检查服务地址或手动填写' : '模型响应格式有误');
    } on TimeoutException catch (e) {
      failure = e;
      throw const AiProviderException('请求超时，请检查网络或切换响应更快的模型');
    } on SocketException catch (e) {
      failure = e;
      throw const AiProviderException('无法连接到 API 地址，请检查网络与服务地址');
    } on AiProviderException {
      rethrow;
    } catch (e) {
      failure = e;
      if (listing) throw const AiProviderException('获取模型失败，请检查服务地址与网络');
      throw AiProviderException(_redactKey('请求失败：$e', config.apiKey.trim()));
    } finally {
      client.close(force: true);
      DiagnosticLog.instance.record(
        operation,
        ok ? Outcome.ok : Outcome.failed,
        error: failure,
        status: status,
        ms: elapsed.elapsedMilliseconds,
      );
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
      404 => '接口或模型不存在（HTTP 404），请检查 服务地址 与模型名',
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
  Future<List<AiModelOption>> listModels(AiConfig config) =>
      throw const AiProviderException('请切换到 Gemini 兼容服务');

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
