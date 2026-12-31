import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// 小米运动健康云端（`hlth.io.mi.com`）纯 Dart 加解密与签名工具。
/// 对齐 `com.mi.health 3.59.0` 协议：`RC4-drop1024` + `SHA256` 会话密钥 + `SHA1` 双重签名。
abstract final class XiaomiCrypto {
  static String md5Upper(String input) =>
      md5.convert(utf8.encode(input)).toString().toUpperCase();

  /// 生成 12 字节 nonce：8 字节随机数 + 4 字节大端分钟时间戳。
  static String genNonce({int timeDiffMs = 0, Random? random}) {
    final rng = random ?? Random.secure();
    final bytes = Uint8List(12);
    for (var i = 0; i < 8; i++) {
      bytes[i] = rng.nextInt(256);
    }
    final minutes = (DateTime.now().millisecondsSinceEpoch + timeDiffMs) ~/ 60000;
    final bd = ByteData.sublistView(bytes);
    bd.setInt32(8, minutes, Endian.big);
    return base64Encode(bytes);
  }

  /// 派生 32 字节会话密钥：`b64(SHA256(b64dec(ssecurity) || b64dec(nonce)))`。
  static String deriveSessionKey(String ssecurityB64, String nonceB64) {
    final sec = base64Decode(ssecurityB64);
    final nonce = base64Decode(nonceB64);
    final combined = Uint8List(sec.length + nonce.length)
      ..setRange(0, sec.length, sec)
      ..setRange(sec.length, sec.length + nonce.length, nonce);
    final digest = sha256.convert(combined).bytes;
    return base64Encode(digest);
  }

  /// 对 `encryptResponse=true` 端点的参数计算 `rc4_hash__`、RC4-drop1024 加密并生成 `signature`。
  static Map<String, String> signEncryptedParams({
    required String method,
    required String path,
    required Map<String, String> params,
    required String nonce,
    required String ssecurity,
  }) {
    final skey = deriveSessionKey(ssecurity, nonce);
    final plain = <String, String>{};
    params.forEach((k, v) {
      if (k.isNotEmpty && v.isNotEmpty) {
        plain[k] = v;
      }
    });

    final uriPath = Uri.tryParse(path)?.path ?? path;
    final upperMethod = method.toUpperCase();

    String sha1B64(List<String> items) =>
        base64Encode(sha1.convert(utf8.encode(items.join('&'))).bytes);

    final sortedPlainKeys = plain.keys.toList()..sort();
    final rc4Hash = sha1B64([
      upperMethod,
      uriPath,
      for (final k in sortedPlainKeys) '$k=${plain[k]}',
      skey,
    ]);
    plain['rc4_hash__'] = rc4Hash;

    final rc4 = Rc4Drop1024(base64Decode(skey));
    final enc = <String, String>{};
    final allKeys = plain.keys.toList()..sort();
    for (final k in allKeys) {
      enc[k] = base64Encode(rc4.crypt(Uint8List.fromList(utf8.encode(plain[k]!))));
    }

    final signature = sha1B64([
      upperMethod,
      uriPath,
      for (final k in allKeys) '$k=${enc[k]}',
      skey,
    ]);

    return {
      ...enc,
      'signature': signature,
      '_nonce': nonce,
    };
  }

  /// 使用同次请求的 `nonce` 与 `ssecurity` 解密服务器返回的 Base64 RC4 密文。
  static String decryptResponseBody({
    required String bodyB64,
    required String nonce,
    required String ssecurity,
  }) {
    final skey = deriveSessionKey(ssecurity, nonce);
    final rc4 = Rc4Drop1024(base64Decode(skey));
    final cipherBytes = base64Decode(bodyB64.trim());
    final plainBytes = rc4.crypt(cipherBytes);
    return utf8.decode(plainBytes);
  }
}

/// RC4-drop1024 流密码实现（丢弃前 1024 字节密钥流）。
class Rc4Drop1024 {
  Rc4Drop1024(Uint8List key, {int drop = 1024})
      : _s = Uint8List(256),
        _i = 0,
        _j = 0 {
    if (key.isEmpty) {
      throw ArgumentError('RC4 key cannot be empty');
    }
    for (var i = 0; i < 256; i++) {
      _s[i] = i;
    }
    var j = 0;
    for (var i = 0; i < 256; i++) {
      j = (j + _s[i] + key[i % key.length]) & 0xFF;
      final tmp = _s[i];
      _s[i] = _s[j];
      _s[j] = tmp;
    }
    for (var n = 0; n < drop; n++) {
      _i = (_i + 1) & 0xFF;
      _j = (_j + _s[_i]) & 0xFF;
      final tmp = _s[_i];
      _s[_i] = _s[_j];
      _s[_j] = tmp;
    }
  }

  final Uint8List _s;
  int _i;
  int _j;

  Uint8List crypt(Uint8List data) {
    final out = Uint8List(data.length);
    for (var n = 0; n < data.length; n++) {
      _i = (_i + 1) & 0xFF;
      _j = (_j + _s[_i]) & 0xFF;
      final tmp = _s[_i];
      _s[_i] = _s[_j];
      _s[_j] = tmp;
      out[n] = data[n] ^ _s[(_s[_i] + _s[_j]) & 0xFF];
    }
    return out;
  }
}
