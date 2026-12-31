import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../wearable_connector.dart';
import '../../workouts_sleep/sleep_metrics.dart';
import 'xiaomi_auth_client.dart';
import 'xiaomi_crypto.dart';
import 'xiaomi_session_store.dart';

/// 小米运动健康（国行 `hlth.io.mi.com`）纯 Dart 直连同步器。
/// 实现既有 [WearableConnector] 接口，直连小米云端并自动通过 `passToken` 续期，
/// 仅从云端读取数据，不操作手环 NFC 卡片。
class XiaomiMiFitnessConnector implements WearableConnector {
  XiaomiMiFitnessConnector({
    required this.sessionStore,
    XiaomiAuthClient? authClient,
    this.host = 'https://hlth.io.mi.com',
    this.timeout = const Duration(seconds: 25),
  }) : _authClient = authClient ?? XiaomiAuthClient();

  static const String kProviderKey = 'xiaomi_mi_fitness';
  static const String kDisplayName = '小米运动健康（直连）';

  final XiaomiSessionStore sessionStore;
  final XiaomiAuthClient _authClient;
  final String host;
  final Duration timeout;

  @override
  String get providerKey => kProviderKey;

  @override
  String get displayName => kDisplayName;

  @override
  ConnectorKind get kind => ConnectorKind.platformApi;

  @override
  Future<bool> isAvailable() async {
    final s = await sessionStore.load();
    return s != null && s.isValid;
  }

  @override
  Future<bool> requestAuthorization() => isAvailable();

  @override
  Future<SyncBatch> fetchSince({String? cursor, DateTime? startTime, DateTime? endTime}) async {
    var session = await sessionStore.load();
    if (session == null || !session.isValid) {
      throw const XiaomiAuthException('尚未登录小米运动健康账号');
    }

    // 断网后按 14 天追赶，每批成功后保存最后一个完整时间段的结束位置。
    final requestedEnd = (endTime ?? DateTime.now()).toUtc();
    final requestedStart = (startTime ?? requestedEnd.subtract(const Duration(days: 14))).toUtc();
    final saved = int.tryParse(cursor ?? '');
    final prior = saved == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(saved * 1000, isUtc: true);
    final start = prior != null && prior.isBefore(requestedStart) ? prior : requestedStart;
    final bound = start.add(const Duration(days: 14));
    final end = bound.isBefore(requestedEnd) ? bound : requestedEnd;
    final startSec = start.millisecondsSinceEpoch ~/ 1000;
    final endSec = end.millisecondsSinceEpoch ~/ 1000;

    final vitals = <VitalDraft>[];
    final sleepList = <SleepDraft>[];
    final workouts = <WorkoutDraft>[];

    Future<Map<String, dynamic>> callWithRefresh(
      String subpath,
      Map<String, Object?> dataPayload,
    ) async {
      try {
        return await _signedGet(session!, '/app/v1/$subpath', {'data': jsonEncode(dataPayload)});
      } on XiaomiAuthException {
        if (!session!.canRefresh) rethrow;
        session = await _authClient.exchangePassToken(
          passToken: session!.passToken,
          cUserId: session!.cUserId,
          userId: session!.userId,
          deviceId: session!.deviceId,
        );
        await sessionStore.save(session!);
        return _signedGet(session!, '/app/v1/$subpath', {'data': jsonEncode(dataPayload)});
      }
    }

    Future<List<Map<String, dynamic>>> callPaged(
      String subpath,
      Map<String, Object?> basePayload,
      String listField,
    ) async {
      final all = <Map<String, dynamic>>[];
      String? nextKey;
      final seen = <String>{};
      while (true) {
        final payload = <String, Object?>{...basePayload, 'next_key': nextKey};
        final res = await callWithRefresh(subpath, payload);
        all.addAll(checkedRows(res, listField));
        final result = res['result'];

        final rawNext = result is Map ? result['next_key']?.toString() : null;
        final hasMore = result is Map && (result['has_more'] == true || result['has_more'] == 1);
        if (!hasMore) break;
        if (rawNext == null || rawNext.isEmpty || !seen.add(rawNext) || seen.length >= 200) {
          throw StateError('小米分页未完成，请稍后重试');
        }
        nextKey = rawNext;
      }
      return all;
    }

    // 1. 睡眠分期
    final sleepRows = await callPaged('data/get_fitness_data_by_time', {
      'key': 'sleep',
      'start_time': startSec,
      'end_time': endSec,
      'reverse': true,
    }, 'data_list');
    sleepList.addAll(
      parseSleepResponse({
        'result': {'data_list': sleepRows},
      }),
    );

    // 2. 心率（静息心率和每日最低采样值分别记录）
    final hrRows = await callPaged('data/get_fitness_data_by_time', {
      'key': 'heart_rate',
      'start_time': startSec,
      'end_time': endSec,
      'reverse': true,
    }, 'data_list');
    vitals.addAll(
      parseHeartRateResponse({
        'result': {'data_list': hrRows},
      }),
    );

    // 3. 血氧 SpO2
    final spo2Rows = await callPaged('data/get_fitness_data_by_time', {
      'key': 'spo2',
      'start_time': startSec,
      'end_time': endSec,
      'reverse': true,
    }, 'data_list');
    vitals.addAll(
      parseSpo2Response({
        'result': {'data_list': spo2Rows},
      }),
    );

    // 4. 体重
    final weightRows = await callPaged('data/get_fitness_data_by_time', {
      'key': 'weight',
      'start_time': startSec,
      'end_time': endSec,
      'reverse': true,
    }, 'data_list');
    vitals.addAll(
      parseWeightResponse({
        'result': {'data_list': weightRows},
      }),
    );

    // 5. 运动记录
    final sportRows = await callPaged('data/get_sport_records_by_time', {
      'start_time': startSec,
      'end_time': endSec,
      'reverse': true,
      'limit': 50,
    }, 'sport_records');
    workouts.addAll(
      parseSportRecordsResponse({
        'result': {'sport_records': sportRows},
      }),
    );

    final stats = sleepList.map((s) => SleepMetrics.decode(s.stagesJson)).toList();
    return SyncBatch(
      coverage: {
        'sleep': sleepRows.length,
        'sleepParsed': sleepList.length,
        'stages': sleepList.where((s) => s.deepMinutes + s.lightMinutes + s.remMinutes > 0).length,
        'nightHr': stats.where((m) => m.containsKey('avg_hr')).length,
        'nightOxygen': stats.where((m) => m.containsKey('avg_spo2')).length,
        'heart': hrRows.length,
        'oxygen': spo2Rows.length,
        'weight': weightRows.length,
        'sport': sportRows.length,
        'sportParsed': workouts.length,
        for (final metric in ['daily_min_hr', 'resting_hr', 'spo2', 'weight'])
          'parsed_$metric': vitals.where((v) => v.metricType == metric).length,
      },
      vitals: vitals,
      sleepSessions: sleepList,
      workouts: workouts,
      nextCursor: endSec.toString(),
      hasMore: end.isBefore(requestedEnd),
    );
  }

  Future<Map<String, dynamic>> _signedGet(
    XiaomiSession session,
    String wirePath,
    Map<String, String> params,
  ) async {
    final nonce = XiaomiCrypto.genNonce();
    final signed = XiaomiCrypto.signEncryptedParams(
      method: 'GET',
      path: wirePath,
      params: params,
      nonce: nonce,
      ssecurity: session.ssecurity,
    );

    final uri = Uri.parse('$host$wirePath').replace(queryParameters: signed);
    if (!XiaomiAuthClient.allowsSessionUri(uri)) {
      throw const XiaomiAuthException('小米健康服务地址异常，已停止请求');
    }
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.followRedirects = false;
      req.headers.set(
        HttpHeaders.cookieHeader,
        'cUserId=${session.cUserId}; serviceToken=${session.serviceToken}; locale=zh_cn',
      );
      final resp = await req.close().timeout(timeout);
      if (resp.isRedirect) {
        throw const XiaomiAuthException('小米健康接口发生重定向，已停止请求');
      }
      final raw = await resp.transform(utf8.decoder).join().timeout(timeout);

      if (resp.statusCode == 401 || resp.statusCode == 403) {
        throw XiaomiAuthException('小米健康授权已失效（HTTP ${resp.statusCode}）');
      }
      if (resp.statusCode >= 400) {
        throw HttpException('小米健康接口错误 HTTP ${resp.statusCode}');
      }

      Map<String, dynamic> decoded;
      try {
        final plain = XiaomiCrypto.decryptResponseBody(
          bodyB64: raw,
          nonce: nonce,
          ssecurity: session.ssecurity,
        );
        decoded = jsonDecode(plain) as Map<String, dynamic>;
      } catch (_) {
        decoded = jsonDecode(raw) as Map<String, dynamic>;
      }

      final code = decoded['code'];
      if (code == 2 ||
          (code is num &&
              code != 0 &&
              (decoded['message']?.toString().toLowerCase().contains('auth') ?? false))) {
        throw XiaomiAuthException('小米健康登录态已失效（code=$code）');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  /// 解析小米云端 `sleep` 响应（兼容 `value` JSON 字符串或直接 Map）。
  static String? _recordId(Map<String, dynamic> row, String type) {
    final id = row['record_id']?.toString().trim();
    return id == null || id.isEmpty || id == '0' ? null : 'mi_${type}_record_$id';
  }

  static List<SleepDraft> parseSleepResponse(Map<String, dynamic> resp) {
    final list = _extractDataList(resp, 'data_list');
    final out = <SleepDraft>[];

    for (final row in list) {
      final tsSec = (row['time'] as num?)?.toInt() ?? 0;
      final zoneOffsetSec = (row['zone_offset'] as num?)?.toInt();
      final tzMin = zoneOffsetSec != null
          ? zoneOffsetSec ~/ 60
          : DateTime.now().timeZoneOffset.inMinutes;
      final val = _decodeValueMap(row['value']);
      if (val == null) continue;

      final bedtimeSec = (val['bedtime'] as num?)?.toInt() ?? tsSec;
      final wakeSec =
          (val['wake_up_time'] as num?)?.toInt() ??
          (bedtimeSec + ((val['duration'] as num?)?.toInt() ?? 0) * 60);
      if (wakeSec <= bedtimeSec) continue;

      int deep =
          (val['deep_duration'] as num?)?.toInt() ??
          (val['sleep_deep_duration'] as num?)?.toInt() ??
          0;
      int light =
          (val['light_duration'] as num?)?.toInt() ??
          (val['sleep_light_duration'] as num?)?.toInt() ??
          0;
      int rem =
          (val['rem_duration'] as num?)?.toInt() ??
          (val['sleep_rem_duration'] as num?)?.toInt() ??
          0;
      int awake =
          (val['awake_duration'] as num?)?.toInt() ??
          (val['sleep_awake_duration'] as num?)?.toInt() ??
          0;

      // 兼容 items 数组（state: 2=深睡, 3=浅睡, 4=REM, 5=清醒）
      if (deep + light + rem == 0 && val['items'] is List) {
        for (final it in val['items'] as List) {
          if (it is! Map) continue;
          final state = (it['state'] as num?)?.toInt();
          final s = (it['start_time'] as num?)?.toInt() ?? 0;
          final e = (it['end_time'] as num?)?.toInt() ?? 0;
          final mins = ((e - s) ~/ 60).clamp(0, 1440);
          if (state == 2) deep += mins;
          if (state == 3) light += mins;
          if (state == 4) rem += mins;
          if (state == 5) awake += mins;
        }
      }

      final totalMin = (wakeSec - bedtimeSec) ~/ 60;
      final isNap = totalMin < 180 || val['is_nap'] == true;
      final score = (val['sleep_score'] as num?)?.toDouble();

      out.add(
        SleepDraft(
          startAt: DateTime.fromMillisecondsSinceEpoch(bedtimeSec * 1000, isUtc: true),
          endAt: DateTime.fromMillisecondsSinceEpoch(wakeSec * 1000, isUtc: true),
          startTzOffsetMinutes: tzMin,
          endTzOffsetMinutes: tzMin,
          isNap: isNap,
          deepMinutes: deep,
          lightMinutes: light,
          remMinutes: rem,
          awakeMinutes: awake,
          sleepScore: score,
          stagesJson: SleepMetrics.encode(val),
          externalId: _recordId(row, 'sleep') ?? 'mi_sleep_${bedtimeSec}_$wakeSec',
        ),
      );
    }
    return out;
  }

  /// 解析小米云端 `heart_rate` 响应：
  /// - 显式含 `rhr` 字段的条目直接作为静息心率保留；
  /// - 纯连续心率采样（`bpm` / `heart_rate`）按本地日取最低值，避免污染静息心率曲线。
  static List<VitalDraft> parseHeartRateResponse(Map<String, dynamic> resp) {
    final list = _extractDataList(resp, 'data_list');
    final explicitRhr = <VitalDraft>[];
    final restingDays = <String>{};
    final lowestByDay = <String, VitalDraft>{};

    for (final row in list) {
      final tsSec = (row['time'] as num?)?.toInt();
      final val = _decodeValueMap(row['value']);
      if (tsSec == null || val == null) continue;
      final tzMin = ((row['zone_offset'] as num?)?.toInt()) != null
          ? ((row['zone_offset'] as num).toInt() ~/ 60)
          : DateTime.now().timeZoneOffset.inMinutes;
      final recordedAt = DateTime.fromMillisecondsSinceEpoch(tsSec * 1000, isUtc: true);

      final rhr = (val['rhr'] as num?)?.toDouble();
      if (rhr != null && rhr >= 30 && rhr <= 230) {
        final date = recordedAt.add(Duration(minutes: tzMin));
        restingDays.add(date.toIso8601String().substring(0, 10));
        explicitRhr.add(
          VitalDraft(
            metricType: 'resting_hr',
            value: rhr,
            unit: 'bpm',
            recordedAt: recordedAt,
            tzOffsetMinutes: tzMin,
            externalId: 'mi_rhr_$tsSec',
          ),
        );
        continue;
      }

      final bpm = (val['bpm'] as num?)?.toDouble() ?? (val['heart_rate'] as num?)?.toDouble();
      if (bpm == null || bpm < 30 || bpm > 230) continue;

      final localDay = recordedAt.add(Duration(minutes: tzMin));
      final dayKey =
          '${localDay.year}-${localDay.month.toString().padLeft(2, '0')}-${localDay.day.toString().padLeft(2, '0')}';
      final prev = lowestByDay[dayKey];
      if (prev == null || bpm < prev.value) {
        lowestByDay[dayKey] = VitalDraft(
          metricType: 'daily_min_hr',
          value: bpm,
          unit: 'bpm',
          recordedAt: recordedAt,
          tzOffsetMinutes: tzMin,
          externalId: 'mi_hr_day_$dayKey',
        );
      }
    }

    lowestByDay.removeWhere((day, _) => restingDays.contains(day));
    return [...explicitRhr, ...lowestByDay.values];
  }

  /// 解析小米云端 `spo2` 响应。
  static List<VitalDraft> parseSpo2Response(Map<String, dynamic> resp) {
    final list = _extractDataList(resp, 'data_list');
    final out = <VitalDraft>[];
    for (final row in list) {
      final tsSec = (row['time'] as num?)?.toInt();
      final val = _decodeValueMap(row['value']);
      if (tsSec == null || val == null) continue;
      final spo2 = (val['spo2'] as num?)?.toDouble();
      if (spo2 == null || spo2 < 50 || spo2 > 100) continue;
      final tzMin = ((row['zone_offset'] as num?)?.toInt()) != null
          ? ((row['zone_offset'] as num).toInt() ~/ 60)
          : DateTime.now().timeZoneOffset.inMinutes;
      out.add(
        VitalDraft(
          metricType: 'spo2',
          value: spo2,
          unit: '%',
          recordedAt: DateTime.fromMillisecondsSinceEpoch(tsSec * 1000, isUtc: true),
          tzOffsetMinutes: tzMin,
          externalId: 'mi_spo2_$tsSec',
        ),
      );
    }
    return out;
  }

  /// 解析小米云端 `weight` 响应。
  static List<VitalDraft> parseWeightResponse(Map<String, dynamic> resp) {
    final list = _extractDataList(resp, 'data_list');
    final out = <VitalDraft>[];
    for (final row in list) {
      final tsSec = (row['time'] as num?)?.toInt();
      final val = _decodeValueMap(row['value']);
      if (tsSec == null || val == null) continue;
      final w = (val['weight'] as num?)?.toDouble();
      if (w == null || w < 10 || w > 300) continue;
      final tzMin = ((row['zone_offset'] as num?)?.toInt()) != null
          ? ((row['zone_offset'] as num).toInt() ~/ 60)
          : DateTime.now().timeZoneOffset.inMinutes;
      out.add(
        VitalDraft(
          metricType: 'weight',
          value: w,
          unit: 'kg',
          recordedAt: DateTime.fromMillisecondsSinceEpoch(tsSec * 1000, isUtc: true),
          tzOffsetMinutes: tzMin,
          externalId: 'mi_weight_$tsSec',
        ),
      );
    }
    return out;
  }

  /// 解析小米云端 `sport_records` 响应。
  static List<WorkoutDraft> parseSportRecordsResponse(Map<String, dynamic> resp) {
    final list = _extractDataList(resp, 'sport_records');
    final out = <WorkoutDraft>[];
    for (final row in list) {
      final tsSec = (row['time'] as num?)?.toInt();
      final val = _decodeValueMap(row['value']);
      if (tsSec == null || val == null) continue;
      final startSec = (val['start_time'] as num?)?.toInt() ?? tsSec;
      final durationSec =
          (val['duration'] as num?)?.toInt() ??
          (((val['end_time'] as num?)?.toInt() ?? startSec) - startSec);
      if (durationSec <= 0) continue;

      final key = row['key']?.toString().toLowerCase() ?? '';
      final activity = _mapSportType(key);
      final tzMin = ((row['zone_offset'] as num?)?.toInt()) != null
          ? ((row['zone_offset'] as num).toInt() ~/ 60)
          : DateTime.now().timeZoneOffset.inMinutes;

      out.add(
        WorkoutDraft(
          activityType: activity,
          startAt: DateTime.fromMillisecondsSinceEpoch(startSec * 1000, isUtc: true),
          tzOffsetMinutes: tzMin,
          durationSeconds: durationSec,
          distanceMeters: (val['distance'] as num?)?.toDouble(),
          caloriesKcal: (val['calories'] as num?)?.toDouble(),
          avgHr: (val['avg_hrm'] as num?)?.toDouble() ?? (val['avg_hr'] as num?)?.toDouble(),
          maxHr: (val['max_hrm'] as num?)?.toDouble() ?? (val['max_hr'] as num?)?.toDouble(),
          externalId: _recordId(row, 'sport') ?? 'mi_sport_${key}_$startSec',
        ),
      );
    }
    return out;
  }

  /// 服务返回业务错误或缺少列表时保留旧游标，不能当作空数据同步成功。
  static List<Map<String, dynamic>> checkedRows(Map<String, dynamic> response, String field) {
    final code = response['code'];
    final result = response['result'];
    if (code != null && code != 0 && code != '0') throw StateError('小米暂时无法提供数据，请稍后重试');
    if (result is! Map || result[field] is! List) throw StateError('小米数据格式有变化，本次同步未完成');
    final rows = _extractDataList(response, field);
    if (rows.length != (result[field] as List).length) throw StateError('小米返回了无法读取的记录，本次同步未完成');
    return rows;
  }

  static List<Map<String, dynamic>> _extractDataList(Map<String, dynamic> resp, String field) {
    final result = resp['result'];
    if (result is Map && result[field] is List) {
      return (result[field] as List)
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    }
    return const [];
  }

  static Map<String, dynamic>? _decodeValueMap(Object? raw) {
    if (raw is Map) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final d = jsonDecode(raw);
        if (d is Map) {
          return d.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {}
    }
    return null;
  }

  static String _mapSportType(String key) {
    if (key.contains('run')) return 'running';
    if (key.contains('cycl') || key.contains('bike') || key.contains('ride')) {
      return 'cycling';
    }
    if (key.contains('swim')) return 'swimming';
    if (key.contains('walk') || key.contains('hike')) return 'walking';
    if (key.contains('strength') || key.contains('weight') || key.contains('free_training')) {
      return 'strength';
    }
    return 'other';
  }
}
