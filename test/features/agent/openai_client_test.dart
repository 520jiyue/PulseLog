import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';

void main() {
  test('OpenAiCompatibleClient 发送多模态 Base64 请求并脱敏错误', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));

    String? capturedAuth;
    Map<String, dynamic>? capturedBody;

    server.listen((req) async {
      capturedAuth = req.headers.value(HttpHeaders.authorizationHeader);
      final raw = await utf8.decoder.bind(req).join();
      capturedBody = jsonDecode(raw) as Map<String, dynamic>;

      if (capturedAuth == 'Bearer bad-key') {
        req.response.statusCode = 401;
        req.response.write(jsonEncode({'error': {'message': 'bad-key invalid'}}));
        await req.response.close();
        return;
      }

      req.response.headers.contentType = ContentType.json;
      req.response.write(
        jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({
                  'reply': '这是约 480 kcal 的便当。',
                  'actions': [
                    {
                      'kind': 'meal',
                      'meal_type': 'lunch',
                      'summary': '牛肉饭便当',
                      'calories_kcal': 480,
                    },
                  ],
                }),
              },
            },
          ],
        }),
      );
      await req.response.close();
    });

    final client = OpenAiCompatibleClient();
    final baseUrl = 'http://127.0.0.1:${server.port}/v1';

    final okReply = await client.send(
      config: AiConfig(
        baseUrl: baseUrl,
        modelName: 'test-vision',
        apiKey: 'secret-token-xyz',
      ),
      history: const [ChatTurn(role: 'user', content: '分析营养')],
      systemPrompt: 'sys',
      imageBytes: Uint8List.fromList([1, 2, 3, 4]),
    );

    expect(capturedAuth, 'Bearer secret-token-xyz');
    final msgs = capturedBody!['messages'] as List;
    final userContent = (msgs.last as Map)['content'] as List;
    expect(userContent.length, 2);
    expect((userContent[1] as Map)['type'], 'image_url');
    expect(okReply.drafts.length, 1);
    expect((okReply.drafts.first.action as MealDraftAction).caloriesKcal, 480);

    // 验证 401 错误不会泄露 API Key
    expect(
      () => client.testConnection(
        AiConfig(
          baseUrl: baseUrl,
          modelName: 'test-vision',
          apiKey: 'bad-key',
        ),
      ),
      throwsA(
        isA<AiProviderException>().having(
          (e) => e.message,
          'redacted message',
          allOf(contains('401'), isNot(contains('bad-key'))),
        ),
      ),
    );
  });
}
