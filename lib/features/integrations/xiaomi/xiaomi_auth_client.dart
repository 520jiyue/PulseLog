import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'xiaomi_crypto.dart';
import 'xiaomi_session_store.dart';

class XiaomiAuthException implements Exception {
  const XiaomiAuthException(
    this.message, {
    this.code,
    this.captchaUrl,
    this.notificationUrl,
    this.deviceId,
    this.sessionCookies,
  });

  final String message;
  final int? code;
  final String? captchaUrl;
  final String? notificationUrl;
  final String? deviceId;
  final Map<String, String>? sessionCookies;

  bool get needsCaptcha => captchaUrl != null && captchaUrl!.isNotEmpty;
  bool get needs2fa => notificationUrl != null && notificationUrl!.isNotEmpty;

  @override
  String toString() => message;
}

class Xiaomi2faChallenge {
  const Xiaomi2faChallenge({
    required this.context,
    required this.flag,
    required this.method,
    required this.hint,
    required this.cookies,
    required this.deviceId,
    required this.userId,
  });

  final String context;
  final int flag; // 4 = SMS, 8 = Email
  final String method; // Phone / Email
  final String hint;
  final Map<String, String> cookies;
  final String deviceId;
  final String userId;
}

/// 小米账号通行证直连认证客户端（`sid=miothealth`，密码仅在当次请求使用，绝不落盘）。
class XiaomiAuthClient {
  XiaomiAuthClient({this.timeout = const Duration(seconds: 25)});

  /// 登录回调和重定向可能由网络响应指定，每次附带会话前都检查目标。
  static bool allowsSessionUri(Uri uri) {
    if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.port != 443) return false;
    return const ['xiaomi.com', 'mi.com'].any(
      (domain) => uri.host == domain || uri.host.endsWith('.$domain'),
    );
  }

  static const String _accountHost = 'https://account.xiaomi.com';
  static const String _sidHealth = 'miothealth';
  static const String _sdkVersion = 'accountsdk-18.8.15';
  static const String _agent =
      'XiaomiHealthApi-ABCDE APP/com.xiaomi.mihome APPV/10.5.201';
  static const String _appUaTemplate =
      'MiHome/11.3.203 (com.xiaomi.mihome; build:11.3.203; Android 9) '
      'APP/com.xiaomi.mihome APPV/11.3.203 DeviceId/{dev} UserId/{uid} '
      'Platform/Android Region/CN L/zh_CN';

  final Duration timeout;

  /// 使用长期 `passToken` 免密静默续期换取新的 `serviceToken` 与 `ssecurity`。
  Future<XiaomiSession> exchangePassToken({
    required String passToken,
    required String cUserId,
    required String userId,
    String? deviceId,
  }) async {
    final dev = deviceId ?? XiaomiSessionStore.genDeviceId();
    final cookies = <String, String>{
      'sdkVersion': _sdkVersion,
      'deviceId': dev,
      'passToken': passToken,
      'cUserId': cUserId,
      if (userId.isNotEmpty) 'userId': userId,
    };

    final uri = Uri.parse('$_accountHost/pass/serviceLogin').replace(
      queryParameters: {'sid': _sidHealth, '_json': 'true'},
    );
    final res = await _request('GET', uri, cookies: cookies);
    final j = _parsePassportJson(res.body);
    final loc = j['location']?.toString() ?? '';
    if (j['code'] != 0 || loc.isEmpty) {
      throw XiaomiAuthException(
        '小米登录态已过期，请重新授权（code=${j['code']} ${j['desc'] ?? ''}）',
        code: (j['code'] as num?)?.toInt(),
      );
    }

    final stsRes = await _request(
      'GET',
      Uri.parse(loc),
      cookies: cookies,
      followRedirects: false,
    );
    final serviceToken = stsRes.cookies['serviceToken'] ?? '';
    if (serviceToken.isEmpty) {
      throw const XiaomiAuthException('STS 回调未返回 serviceToken');
    }

    return XiaomiSession(
      ssecurity: j['ssecurity']?.toString() ?? '',
      serviceToken: serviceToken,
      cUserId: j['cUserId']?.toString() ?? cUserId,
      userId: j['userId']?.toString() ?? userId,
      deviceId: dev,
      passToken: j['passToken']?.toString() ?? passToken,
      sessionAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 账号密码首次登录（仅当次请求传密码 MD5 大写；可能触发验证码或 2FA）。
  Future<XiaomiSession> loginWithPassword({
    required String username,
    required String password,
    String? deviceId,
    String? captchaCode,
    String? captchaIck,
  }) async {
    final dev = deviceId ?? XiaomiSessionStore.genDeviceId();
    final cookies = <String, String>{
      'sdkVersion': _sdkVersion,
      'deviceId': dev,
      'userId': username.trim(),
      if (captchaIck != null && captchaIck.isNotEmpty) 'ick': captchaIck,
    };

    // 1. 取 _sign / qs / callback
    final step1Uri = Uri.parse('$_accountHost/pass/serviceLogin').replace(
      queryParameters: {'sid': _sidHealth, '_json': 'true'},
    );
    final r1 = await _request('GET', step1Uri, cookies: cookies);
    cookies.addAll(r1.cookies);
    final j1 = _parsePassportJson(r1.body);
    final sign = j1['_sign']?.toString() ?? '';
    if (sign.isEmpty) {
      throw XiaomiAuthException('获取登录签名失败（HTTP ${r1.statusCode}）');
    }

    // 2. 提交密码 MD5 大写
    final fields = <String, String>{
      'user': username.trim(),
      'hash': XiaomiCrypto.md5Upper(password),
      'sid': _sidHealth,
      '_json': 'true',
      '_sign': sign,
      'qs': j1['qs']?.toString() ?? '?sid=$_sidHealth&_json=true',
      'callback': j1['callback']?.toString() ?? '',
      'locale': 'zh_CN',
      if (captchaCode != null && captchaCode.trim().isNotEmpty)
        'captCode': captchaCode.trim(),
    };
    final step2Uri = Uri.parse('$_accountHost/pass/serviceLoginAuth2').replace(
      queryParameters: fields,
    );
    final r2 = await _request(
      'POST',
      step2Uri,
      cookies: cookies,
      followRedirects: false,
    );
    cookies.addAll(r2.cookies);
    final j2 = _parsePassportJson(r2.body);

    final captchaUrl = j2['captchaUrl']?.toString() ?? '';
    if (captchaUrl.isNotEmpty) {
      final full = captchaUrl.startsWith('http')
          ? captchaUrl
          : '$_accountHost$captchaUrl';
      throw XiaomiAuthException(
        '小米风控要求图形验证码，可切换下方「粘贴 passToken」更稳定',
        code: (j2['code'] as num?)?.toInt(),
        captchaUrl: full,
      );
    }

    final sec = j2['ssecurity']?.toString() ?? '';
    if (sec.length <= 4) {
      final notifyUrl = j2['notificationUrl']?.toString() ?? '';
      if (notifyUrl.isNotEmpty) {
        final full = notifyUrl.startsWith('http')
            ? notifyUrl
            : '$_accountHost$notifyUrl';
        throw XiaomiAuthException(
          '需要二次验证（短信/邮箱验证码）',
          notificationUrl: full,
          deviceId: dev,
          sessionCookies: Map<String, String>.from(cookies),
        );
      }
      throw XiaomiAuthException(
        j2['desc']?.toString() ?? '登录失败（code=${j2['code']}）',
        code: (j2['code'] as num?)?.toInt(),
      );
    }

    final loc = j2['location']?.toString() ?? '';
    String serviceToken = '';
    if (loc.isNotEmpty) {
      final r3 = await _request(
        'GET',
        Uri.parse(loc),
        cookies: cookies,
        followRedirects: true,
      );
      serviceToken = r3.cookies['serviceToken'] ?? cookies['serviceToken'] ?? '';
    }
    if (serviceToken.isEmpty) {
      throw const XiaomiAuthException('STS 回调未返回 serviceToken');
    }

    return XiaomiSession(
      ssecurity: sec,
      serviceToken: serviceToken,
      cUserId: j2['cUserId']?.toString() ?? cookies['cUserId'] ?? '',
      userId: j2['userId']?.toString() ?? cookies['userId'] ?? username.trim(),
      deviceId: dev,
      passToken: j2['passToken']?.toString() ?? cookies['passToken'] ?? '',
      sessionAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// 触发小米账号二次验证（自动判断短信 flag=4 / 邮箱 flag=8）。
  Future<Xiaomi2faChallenge> start2fa(
    String notificationUrl, {
    String? deviceId,
    Map<String, String>? initialCookies,
  }) async {
    final dev = deviceId ?? XiaomiSessionStore.genDeviceId();
    final hashedDev = XiaomiCrypto.md5Upper(dev);
    final uri = Uri.parse(notificationUrl);
    final ctx = uri.queryParameters['context'] ?? '';
    final sid = uri.queryParameters['sid'] ?? _sidHealth;
    final uid = uri.queryParameters['userId'] ?? '';
    final ua = _appUaTemplate
        .replaceAll('{dev}', hashedDev)
        .replaceAll('{uid}', uid);
    final cookies = <String, String>{
      ...?initialCookies,
      'deviceId': hashedDev,
      'sdkVersion': _sdkVersion,
      if (uid.isNotEmpty) 'userId': uid,
    };

    const idReferer = 'https://account.xiaomi.com/';

    final r0 = await _request(
      'GET',
      uri,
      cookies: cookies,
      userAgent: ua,
      referer: idReferer,
    );
    cookies.addAll(r0.cookies);

    final listUri = Uri.parse('$_accountHost/identity/list').replace(
      queryParameters: {
        'sid': sid,
        'supportedMask': '0',
        '_locale': 'zh_CN',
        'context': ctx,
      },
    );
    final r1 = await _request(
      'GET',
      listUri,
      cookies: cookies,
      userAgent: ua,
      referer: idReferer,
    );
    cookies.addAll(r1.cookies);
    final j1 = _parsePassportJson(r1.body);
    final flag = (j1['flag'] as num?)?.toInt() ?? 4;
    final method = flag == 8 ? 'Email' : 'Phone';

    final triggerUri =
        Uri.parse('$_accountHost/identity/auth/verify$method').replace(
      queryParameters: {'_flag': '$flag', '_json': 'true'},
    );
    final r2 = await _request(
      'GET',
      triggerUri,
      cookies: cookies,
      userAgent: ua,
      referer: idReferer,
    );
    cookies.addAll(r2.cookies);

    if (method == 'Phone') {
      final sendUri = Uri.parse('$_accountHost/identity/auth/sendPhoneTicket');
      await _requestWithRetry(
        'POST',
        sendUri,
        cookies: cookies,
        userAgent: ua,
        referer: idReferer,
        formBody: {'retry': '0', 'icode': '', '_json': 'true'},
      );
    }

    String hint = '';
    for (final k in ['mask', 'notification', 'email', 'phone', 'address']) {
      final v = j1[k]?.toString() ?? '';
      if (v.isNotEmpty) {
        hint = v;
        break;
      }
    }

    return Xiaomi2faChallenge(
      context: ctx,
      flag: flag,
      method: method,
      hint: hint,
      cookies: cookies,
      deviceId: dev,
      userId: uid,
    );
  }

  /// 重新发送二次验证短信/邮件验证码。
  Future<void> resend2faCode(Xiaomi2faChallenge challenge) async {
    final ua = _appUaTemplate
        .replaceAll('{dev}', XiaomiCrypto.md5Upper(challenge.deviceId))
        .replaceAll('{uid}', challenge.userId);
    const idReferer = 'https://account.xiaomi.com/';
    if (challenge.method == 'Phone') {
      final sendUri = Uri.parse('$_accountHost/identity/auth/sendPhoneTicket');
      await _requestWithRetry(
        'POST',
        sendUri,
        cookies: challenge.cookies,
        userAgent: ua,
        referer: idReferer,
        formBody: {'retry': '1', 'icode': '', '_json': 'true'},
      );
    } else {
      final triggerUri =
          Uri.parse('$_accountHost/identity/auth/verifyEmail').replace(
        queryParameters: {'_flag': '${challenge.flag}', '_json': 'true'},
      );
      await _request(
        'GET',
        triggerUri,
        cookies: challenge.cookies,
        userAgent: ua,
        referer: idReferer,
      );
    }
  }

  /// 提交二次验证码并完成小米健康 `serviceToken` 换取。
  Future<XiaomiSession> finish2fa({
    required Xiaomi2faChallenge challenge,
    required String code,
  }) async {
    final cookies = Map<String, String>.from(challenge.cookies);
    final ua = _appUaTemplate
        .replaceAll('{dev}', XiaomiCrypto.md5Upper(challenge.deviceId))
        .replaceAll('{uid}', challenge.userId);

    final submitUri =
        Uri.parse('$_accountHost/identity/auth/verify${challenge.method}')
            .replace(
      queryParameters: {
        '_dc': '${DateTime.now().millisecondsSinceEpoch}',
        '_flag': '${challenge.flag}',
        '_json': 'true',
        'sid': _sidHealth,
        'context': challenge.context,
      },
    );
    final r1 = await _request(
      'POST',
      submitUri,
      cookies: cookies,
      userAgent: ua,
      referer: 'https://account.xiaomi.com/',
      formBody: {
        '_flag': '${challenge.flag}',
        'ticket': code.trim(),
        'trust': 'false',
        '_json': 'true',
      },
    );
    cookies.addAll(r1.cookies);
    final j1 = _parsePassportJson(r1.body);
    final loc1 = j1['location']?.toString() ?? '';
    if (loc1.isEmpty) {
      throw XiaomiAuthException(
        j1['desc']?.toString() ?? '验证码校验未通过（code=${j1['code']}）',
        code: (j1['code'] as num?)?.toInt(),
      );
    }

    final fullLoc = loc1.startsWith('http') ? loc1 : '$_accountHost$loc1';
    final rLoc = await _request(
      'GET',
      Uri.parse(fullLoc),
      cookies: cookies,
      userAgent: ua,
      referer: 'https://account.xiaomi.com/',
      followRedirects: true,
    );
    cookies.addAll(rLoc.cookies);
    if (challenge.userId.isNotEmpty) {
      cookies['userId'] = challenge.userId;
    }

    // 尝试从 rLoc 响应体直接提取（部分通道回调本身已返回 ssecurity / location）
    final jLoc = _parsePassportJson(rLoc.body);
    final reloginUri = Uri.parse('$_accountHost/pass/serviceLogin').replace(
      queryParameters: {'sid': _sidHealth, '_json': 'true'},
    );

    // 依次尝试：1) 使用 rLoc 建立的会话重做 serviceLogin；2) 还原原始 deviceId 再试；3) 使用 App UA 再试
    Map<String, dynamic> j3 = jLoc;
    var r3Cookies = <String, String>{};
    if ((j3['ssecurity']?.toString() ?? '').length <= 4 ||
        (j3['location']?.toString() ?? '').isEmpty) {
      final attemptCookies = Map<String, String>.from(cookies);
      final r3a = await _request('GET', reloginUri, cookies: attemptCookies);
      r3Cookies = r3a.cookies;
      j3 = _parsePassportJson(r3a.body);

      if (j3['code'] != 0 || (j3['ssecurity']?.toString() ?? '').isEmpty) {
        final rawDevCookies = Map<String, String>.from(cookies)
          ..['deviceId'] = challenge.deviceId;
        final r3b = await _request(
          'GET',
          reloginUri,
          cookies: rawDevCookies,
          userAgent: ua,
        );
        final j3b = _parsePassportJson(r3b.body);
        if (j3b['code'] == 0 && (j3b['ssecurity']?.toString() ?? '').isNotEmpty) {
          cookies.addAll(rawDevCookies);
          r3Cookies = r3b.cookies;
          j3 = j3b;
        } else if (j3b['code'] != null) {
          j3 = j3b;
        }
      }
    }
    cookies.addAll(r3Cookies);

    final sec = j3['ssecurity']?.toString() ?? '';
    final stsLoc = j3['location']?.toString() ?? '';
    if (j3['code'] != 0 || sec.isEmpty || stsLoc.isEmpty) {
      final hasPt = (cookies['passToken'] ?? '').isNotEmpty;
      final desc = j3['desc']?.toString() ?? '';
      throw XiaomiAuthException(
        '二次验证后换票未完成（code=${j3['code']} $desc, pt=$hasPt, loc=${rLoc.statusCode}）',
        code: (j3['code'] as num?)?.toInt(),
      );
    }

    final r4 = await _request(
      'GET',
      Uri.parse(stsLoc),
      cookies: cookies,
      followRedirects: false,
    );
    final serviceToken =
        r4.cookies['serviceToken'] ?? cookies['serviceToken'] ?? '';
    if (serviceToken.isEmpty) {
      throw const XiaomiAuthException('二次验证后未拿到 serviceToken');
    }

    return XiaomiSession(
      ssecurity: sec,
      serviceToken: serviceToken,
      cUserId: j3['cUserId']?.toString() ?? cookies['cUserId'] ?? '',
      userId: j3['userId']?.toString() ?? challenge.userId,
      deviceId: challenge.deviceId,
      passToken: j3['passToken']?.toString() ?? cookies['passToken'] ?? '',
      sessionAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> _parsePassportJson(String raw) {
    final idx = raw.indexOf('{');
    if (idx < 0) return const {};
    try {
      final decoded = jsonDecode(raw.substring(idx));
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return const {};
  }

  Future<_SimpleResponse> _requestWithRetry(
    String method,
    Uri uri, {
    required Map<String, String> cookies,
    String userAgent = _agent,
    String? referer,
    Map<String, String>? formBody,
    bool followRedirects = true,
  }) async {
    try {
      return await _request(
        method,
        uri,
        cookies: cookies,
        userAgent: userAgent,
        referer: referer,
        formBody: formBody,
        followRedirects: followRedirects,
      );
    } on HttpException {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      return _request(
        method,
        uri,
        cookies: cookies,
        userAgent: userAgent,
        referer: referer,
        formBody: formBody,
        followRedirects: followRedirects,
      );
    }
  }

  Future<_SimpleResponse> _request(
    String method,
    Uri uri, {
    required Map<String, String> cookies,
    String userAgent = _agent,
    String? referer,
    Map<String, String>? formBody,
    bool followRedirects = true,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..idleTimeout = const Duration(seconds: 5);
    final collectedCookies = <String, String>{};
    try {
      Uri current = uri;
      for (var hop = 0; hop < 6; hop++) {
        if (!allowsSessionUri(current)) {
          throw const XiaomiAuthException('登录服务地址异常，已停止请求');
        }
        final isPost = method == 'POST' && hop == 0;
        final req = isPost
            ? await client.postUrl(current).timeout(timeout)
            : await client.getUrl(current).timeout(timeout);
        req.followRedirects = false;
        req.persistentConnection = false;
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
        req.headers.set(HttpHeaders.connectionHeader, 'close');
        req.headers.set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
        if (referer != null && referer.isNotEmpty) {
          req.headers.set(HttpHeaders.refererHeader, referer);
        }
        final allCookies = {...cookies, ...collectedCookies};
        if (allCookies.isNotEmpty) {
          req.headers.set(
            HttpHeaders.cookieHeader,
            allCookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
          );
        }
        if (isPost) {
          final encoded = (formBody ?? const <String, String>{})
              .entries
              .map(
                (e) =>
                    '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
              )
              .join('&');
          final bodyBytes = utf8.encode(encoded);
          req.headers.set(
            HttpHeaders.contentTypeHeader,
            'application/x-www-form-urlencoded; charset=UTF-8',
          );
          req.contentLength = bodyBytes.length;
          req.add(bodyBytes);
        }

        final resp = await req.close().timeout(timeout);
        for (final c in resp.cookies) {
          final v = c.value;
          if (v.isNotEmpty && v != '""' && v.toUpperCase() != 'EXPIRED') {
            collectedCookies[c.name] = v;
          }
        }
        final setCookies = resp.headers[HttpHeaders.setCookieHeader] ?? const [];
        for (final sc in setCookies) {
          final lowerSc = sc.toLowerCase();
          if (lowerSc.contains('max-age=0')) continue;
          final m = RegExp(r'^([^=]+)=([^;]+)').firstMatch(sc.trim());
          if (m != null) {
            final v = m.group(2)!.trim();
            if (v.isNotEmpty && v != '""' && v.toUpperCase() != 'EXPIRED') {
              collectedCookies[m.group(1)!.trim()] = v;
            }
          }
        }

        if (followRedirects &&
            resp.isRedirect &&
            resp.headers.value(HttpHeaders.locationHeader) != null) {
          final nextLoc = resp.headers.value(HttpHeaders.locationHeader)!;
          await resp.drain<void>().timeout(timeout);
          current = current.resolve(nextLoc);
          continue;
        }

        final body = await resp.transform(utf8.decoder).join().timeout(timeout);
        return _SimpleResponse(
          statusCode: resp.statusCode,
          body: body,
          cookies: collectedCookies,
        );
      }
      throw const XiaomiAuthException('登录重定向次数过多');
    } on TimeoutException {
      throw const XiaomiAuthException('连接小米服务器超时，请检查网络');
    } on SocketException {
      throw const XiaomiAuthException('无法连接小米账号服务，请检查网络');
    } finally {
      client.close(force: true);
    }
  }
}

class _SimpleResponse {
  const _SimpleResponse({
    required this.statusCode,
    required this.body,
    required this.cookies,
  });

  final int statusCode;
  final String body;
  final Map<String, String> cookies;
}
