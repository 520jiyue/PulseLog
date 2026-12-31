import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_auth_client.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_crypto.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_mi_fitness_connector.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_session_store.dart';

void main() {
  test('小米会话只发往允许的 HTTPS 服务，拒绝跨域、明文及带用户信息的地址', () {
    for (final address in ['https://account.xiaomi.com/pass', 'https://hlth.io.mi.com/']) {
      expect(XiaomiAuthClient.allowsSessionUri(Uri.parse(address)), isTrue);
    }
    for (final address in [
      'http://account.xiaomi.com/',
      'https://mi.com.example.org/',
      'https://notxiaomi.com/',
      'https://someone@account.xiaomi.com/',
      'https://account.xiaomi.com:444/',
      '//account.xiaomi.com/',
    ]) {
      expect(XiaomiAuthClient.allowsSessionUri(Uri.parse(address)), isFalse);
    }
  });

  group('XiaomiCrypto & Rc4Drop1024', () {
    test('Rc4Drop1024 加解密可逆且 drop=1024 与 drop=0 输出不同', () {
      final key = Uint8List.fromList(utf8.encode('pulselog-test-key-32bytes-seed!!'));
      final plain = Uint8List.fromList(utf8.encode('{"code":0,"result":"ok"}'));

      final enc = Rc4Drop1024(key).crypt(plain);
      final dec = Rc4Drop1024(key).crypt(enc);
      expect(utf8.decode(dec), '{"code":0,"result":"ok"}');

      final encNoDrop = Rc4Drop1024(key, drop: 0).crypt(plain);
      expect(enc, isNot(equals(encNoDrop)));
    });

    test('signEncryptedParams 生成 rc4_hash__ / signature 且保留 _nonce', () {
      final ssecurity = base64Encode(List<int>.generate(16, (i) => i + 1));
      final nonce = base64Encode(List<int>.generate(12, (i) => 20 - i));

      final signed = XiaomiCrypto.signEncryptedParams(
        method: 'GET',
        path: '/app/v1/data/get_fitness_data_by_time',
        params: {'data': '{"key":"sleep"}'},
        nonce: nonce,
        ssecurity: ssecurity,
      );

      expect(signed['_nonce'], nonce);
      expect(signed['signature'], isNotEmpty);
      expect(signed['rc4_hash__'], isNotEmpty);
      expect(signed['data'], isNot('{"key":"sleep"}'));

      // 响应体解密往返验证
      final skey = base64Decode(XiaomiCrypto.deriveSessionKey(ssecurity, nonce));
      const payload = '{"code":0,"result":{"data_list":[]}}';
      final bodyB64 = base64Encode(
        Rc4Drop1024(skey).crypt(Uint8List.fromList(utf8.encode(payload))),
      );
      final plain = XiaomiCrypto.decryptResponseBody(
        bodyB64: bodyB64,
        nonce: nonce,
        ssecurity: ssecurity,
      );
      expect(plain, payload);
    });
  });

  group('XiaomiSessionStore', () {
    test('仅持久化会话凭证且不含密码字段', () async {
      final ks = InMemoryKeyStore();
      final store = XiaomiSessionStore(ks);

      expect(await store.load(), isNull);

      final session = XiaomiSession(
        ssecurity: 'sec123',
        serviceToken: 'tok456',
        cUserId: 'cuid789',
        userId: '10086',
        deviceId: 'ABCDEFGH12345678',
        passToken: 'pt_abc',
        sessionAtMs: 1700000000000,
      );
      await store.save(session);
      await store.setLastAutoSyncMs(1700000012345);

      final loaded = await store.load();
      expect(loaded, isNotNull);
      expect(loaded!.isValid, isTrue);
      expect(loaded.canRefresh, isTrue);
      expect(loaded.userId, '10086');
      expect(await store.getLastAutoSyncMs(), 1700000012345);

      final rawJson = await ks.read('pulselog_xiaomi_mi_fitness_session_v1');
      expect(rawJson, isNotNull);
      expect(rawJson!.toLowerCase(), isNot(contains('password')));

      await store.clear();
      expect(await store.load(), isNull);
      expect(await store.getLastAutoSyncMs(), 0);
    });
  });

  group('XiaomiMiFitnessConnector parsers', () {
    test('parseSleepResponse 支持直出分期与 items 状态码并识别小睡', () {
      final mainBed = DateTime.utc(2026, 12, 29, 15, 0).millisecondsSinceEpoch ~/ 1000;
      final mainWake = mainBed + 7 * 3600 + 30 * 60;
      final napBed = DateTime.utc(2026, 12, 30, 5, 0).millisecondsSinceEpoch ~/ 1000;
      final napWake = napBed + 40 * 60;

      final resp = {
        'result': {
          'data_list': [
            {
              'time': mainBed,
              'zone_offset': 28800,
              'value': jsonEncode({
                'bedtime': mainBed,
                'wake_up_time': mainWake,
                'items': [
                  {'state': 2, 'start_time': mainBed, 'end_time': mainBed + 90 * 60},
                  {'state': 3, 'start_time': mainBed + 90 * 60, 'end_time': mainBed + 360 * 60},
                  {'state': 4, 'start_time': mainBed + 360 * 60, 'end_time': mainBed + 430 * 60},
                  {'state': 5, 'start_time': mainBed + 430 * 60, 'end_time': mainWake},
                ],
                'sleep_score': 86,
              }),
            },
            {
              'time': napBed,
              'zone_offset': 28800,
              'value': {
                'bedtime': napBed,
                'wake_up_time': napWake,
                'deep_duration': 10,
                'light_duration': 30,
              },
            },
          ],
        },
      };

      final parsed = XiaomiMiFitnessConnector.parseSleepResponse(resp);
      expect(parsed.length, 2);

      expect(parsed[0].isNap, isFalse);
      expect(parsed[0].deepMinutes, 90);
      expect(parsed[0].lightMinutes, 270);
      expect(parsed[0].remMinutes, 70);
      expect(parsed[0].awakeMinutes, 20);
      expect(parsed[0].sleepScore, 86);
      expect(parsed[0].startTzOffsetMinutes, 480);
      expect(parsed[0].externalId, 'mi_sleep_${mainBed}_$mainWake');

      expect(parsed[1].isNap, isTrue);
      expect(parsed[1].deepMinutes, 10);
      expect(parsed[1].lightMinutes, 30);
    });

    test('parseHeartRateResponse 按日聚合最低心率并优先使用显式 rhr', () {
      final t1 = DateTime.utc(2026, 12, 30, 1, 0).millisecondsSinceEpoch ~/ 1000;
      final t2 = DateTime.utc(2026, 12, 30, 3, 0).millisecondsSinceEpoch ~/ 1000;
      final resp = {
        'result': {
          'data_list': [
            {'time': t1, 'zone_offset': 28800, 'value': '{"bpm": 72}'},
            {'time': t2, 'zone_offset': 28800, 'value': '{"bpm": 54}'},
          ],
        },
      };
      final hr = XiaomiMiFitnessConnector.parseHeartRateResponse(resp);
      expect(hr.length, 1);
      expect(hr.first.value, 54);
      expect(hr.first.externalId, 'mi_hr_day_2026-12-30');

      final explicitResp = {
        'result': {
          'data_list': [
            {'time': t1, 'zone_offset': 28800, 'value': '{"rhr": 57}'},
            {'time': t2, 'zone_offset': 28800, 'value': '{"bpm": 98}'},
            {'time': t2 + 86400, 'zone_offset': 28800, 'value': '{"bpm": 62}'},
          ],
        },
      };
      final rhr = XiaomiMiFitnessConnector.parseHeartRateResponse(explicitResp);
      expect(rhr.length, 2);
      expect(rhr.last.metricType, 'daily_min_hr');
      expect(rhr.last.value, 62);
      expect(rhr.first.value, 57);
      expect(rhr.first.externalId, 'mi_rhr_$t1');
    });

    test('parseSpo2 / parseWeight / parseSportRecords 解析准确且 ID 稳定', () {
      final t0 = DateTime.utc(2026, 12, 30, 2, 0).millisecondsSinceEpoch ~/ 1000;

      final spo2 = XiaomiMiFitnessConnector.parseSpo2Response({
        'result': {
          'data_list': [
            {'time': t0, 'zone_offset': 28800, 'value': '{"spo2": 98}'},
          ],
        },
      });
      expect(spo2.single.metricType, 'spo2');
      expect(spo2.single.value, 98);
      expect(spo2.single.externalId, 'mi_spo2_$t0');

      final weight = XiaomiMiFitnessConnector.parseWeightResponse({
        'result': {
          'data_list': [
            {'time': t0, 'zone_offset': 28800, 'value': '{"weight": 68.2}'},
          ],
        },
      });
      expect(weight.single.metricType, 'weight');
      expect(weight.single.value, 68.2);
      expect(weight.single.externalId, 'mi_weight_$t0');

      final sports = XiaomiMiFitnessConnector.parseSportRecordsResponse({
        'result': {
          'sport_records': [
            {
              'key': 'outdoor_running',
              'time': t0,
              'zone_offset': 28800,
              'value': jsonEncode({
                'start_time': t0,
                'duration': 1800,
                'distance': 5120,
                'calories': 345,
                'avg_hrm': 152,
                'max_hrm': 176,
              }),
            },
          ],
        },
      });
      expect(sports.single.activityType, 'running');
      expect(sports.single.durationSeconds, 1800);
      expect(sports.single.distanceMeters, 5120);
      expect(sports.single.caloriesKcal, 345);
      expect(sports.single.avgHr, 152);
      expect(sports.single.maxHr, 176);
      expect(sports.single.externalId, 'mi_sport_outdoor_running_$t0');
    });
  });
}
