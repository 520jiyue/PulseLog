import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/ai_provider_client.dart';

void main() {
  test('模型发现使用服务前缀、GET 和当前密钥，完整聊天地址也可用', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final calls = <(String, String, String?, String)>[];
    server.listen((r) async {
      calls.add((
        r.method,
        r.uri.toString(),
        r.headers.value('authorization'),
        await utf8.decoder.bind(r).join(),
      ));
      r.response.write(
        jsonEncode({
          'data': [
            {'id': 'z'},
            {
              'id': 'a',
              'architecture': {
                'input_modalities': ['text', 'image'],
              },
            },
            {'id': 'z'},
            {'id': ''},
            null,
          ],
        }),
      );
      await r.response.close();
    });
    final client = OpenAiCompatibleClient();
    final url = 'http://127.0.0.1:${server.port}/api/v1';
    final rows = await client.listModels(
      AiConfig(baseUrl: '$url/chat/completions/', apiKey: 'my-test-token'),
    );
    expect(rows.map((r) => r.id), ['a', 'z']);
    expect(rows.first.imageInput, isTrue);
    await client.listModels(AiConfig(baseUrl: '$url/'));
    expect(calls, [
      ('GET', '/api/v1/models', 'Bearer my-test-token', ''),
      ('GET', '/api/v1/models', null, ''),
    ]);
    expect(
      AiModelOption.parse({
        'models': [
          {'name': 'alpha:8b'},
        ],
      }).single.id,
      'alpha:8b',
    );
  });

  test('错误不回显密钥，拒绝跨地址重定向和明文公网地址', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var count = 0;
    server.listen((r) async {
      count++;
      if (count == 1) {
        r.response.statusCode = 302;
        r.response.headers.set('location', '/unexpected');
      } else {
        r.response.statusCode = 401;
      }
      r.response.write('test-secret');
      await r.response.close();
    });
    final client = OpenAiCompatibleClient();
    for (final url in [
      'http://127.0.0.1:${server.port}/v1',
      'http://127.0.0.1:${server.port}/v1',
      'http://example.com',
    ]) {
      await expectLater(
        client.listModels(AiConfig(baseUrl: url, apiKey: 'test-secret')),
        throwsA(
          isA<AiProviderException>().having((e) => e.message, '脱敏', isNot(contains('test-secret'))),
        ),
      );
    }
    expect(count, 2);
    expect(
      const AiConfig(baseUrl: 'https://localhost.example.com', modelName: 'm').isConfigured,
      isFalse,
    );
  });
}
