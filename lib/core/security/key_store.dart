import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// 密钥与敏感配置存储键名。
abstract final class SecurityKeys {
  static const dbKey = 'pulselog_db_key_v1';
  static const vaultKey = 'pulselog_vault_key_v1';
  static const appLockEnabled = 'pulselog_app_lock_enabled_v1';
  static const aiApiKey = 'pulselog_ai_api_key_v1';
}

/// 安全密钥存储抽象接口（生产用系统密钥库，单测用内存实现）。
abstract interface class KeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

/// 基于系统安全存储（Android Keystore / iOS Keychain）的实现。
class SecureKeyStore implements KeyStore {
  const SecureKeyStore([
    this._storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(),
      iOptions: IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    ),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// 内存密钥存储（仅用于单元测试）。
class InMemoryKeyStore implements KeyStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    _data.clear();
  }

  int get length => _data.length;
}

/// 读取或生成 256-bit 随机主密钥（base64url 编码保存）。
Future<Uint8List> getOrCreate256BitKey(KeyStore store, String keyName) async {
  final existing = await store.read(keyName);
  if (existing != null && existing.isNotEmpty) {
    final bytes = base64Url.decode(existing);
    if (bytes.length == 32) return bytes;
  }
  final rng = Random.secure();
  final key = Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
  await store.write(keyName, base64Url.encode(key));
  return key;
}

/// 将 32 字节密钥编码为小写 hex 字符串（适用于 SQLCipher PRAGMA key）。
String keyBytesToHex(Uint8List bytes) {
  final buf = StringBuffer();
  for (final b in bytes) {
    buf.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buf.toString();
}
