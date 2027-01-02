import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/database/app_database.dart';
import '../../../core/security/key_store.dart';
import '../models/agent_models.dart';

/// BYOK AI 配置持久化（API Key 严格只写入 KeyStore；非敏感配置写入 AppMeta）。
class AiConfigStore {
  AiConfigStore(this._db, this._keyStore);

  final AppDatabase _db;
  final KeyStore _keyStore;

  static String endpoint(String url) => url.trim().replaceAll(RegExp(r'/+$'), '');
  static String binding(AiProviderKind kind, String url) =>
      sha256.convert(utf8.encode('${kind.code}|${endpoint(url)}')).toString();
  static String keyFor(AiProviderKind kind, String url) =>
      '${SecurityKeys.aiApiKey}_${binding(kind, url)}';

  static String? validateBaseUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '请填写 服务地址';
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return '服务地址 格式不正确';
    }
    if (uri.scheme == 'https') return null;
    if (uri.scheme == 'http') {
      const localHosts = {'localhost', '127.0.0.1', '10.0.2.2', '::1'};
      if (localHosts.contains(uri.host.toLowerCase())) return null;
      return '为保护 API Key 与健康数据，公网地址必须使用 https://';
    }
    return '仅支持 https://（或本机 localhost / 10.0.2.2 的 http://）';
  }

  Future<AiConfig> load() async {
    final rows = await _db.select(_db.appMeta).get();
    final map = {for (final r in rows) r.key: r.value};
    final provider = AiProviderKind.fromCode(map[AppMetaKeys.aiProviderKind]);
    final url = map[AppMetaKeys.aiBaseUrl] ?? '';
    final apiKey = await _keyStore.read(keyFor(provider, url)) ?? '';

    return AiConfig(
      provider: AiProviderKind.fromCode(map[AppMetaKeys.aiProviderKind]),
      baseUrl: map[AppMetaKeys.aiBaseUrl] ?? '',
      modelName: map[AppMetaKeys.aiModelName] ?? '',
      apiKey: apiKey,
      saveMealPhotos: (map[AppMetaKeys.aiSaveMealPhotos] ?? 'true') != 'false',
      shareDailySummary: (map[AppMetaKeys.aiShareDailySummary] ?? 'true') != 'false',
    );
  }

  Future<void> save(AiConfig config) async {
    final normalizedUrl = config.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final urlErr = validateBaseUrl(normalizedUrl);
    if (urlErr != null) {
      throw ArgumentError(urlErr);
    }

    final now = _db.nowMs();
    await _db.batch((b) {
      b.insertAllOnConflictUpdate(_db.appMeta, [
        AppMetaCompanion.insert(
          key: AppMetaKeys.aiProviderKind,
          value: config.provider.code,
          updatedAt: now,
        ),
        AppMetaCompanion.insert(key: AppMetaKeys.aiBaseUrl, value: normalizedUrl, updatedAt: now),
        AppMetaCompanion.insert(
          key: AppMetaKeys.aiModelName,
          value: config.modelName.trim(),
          updatedAt: now,
        ),
        AppMetaCompanion.insert(
          key: AppMetaKeys.aiSaveMealPhotos,
          value: config.saveMealPhotos.toString(),
          updatedAt: now,
        ),
        AppMetaCompanion.insert(
          key: AppMetaKeys.aiShareDailySummary,
          value: config.shareDailySummary.toString(),
          updatedAt: now,
        ),
      ]);
    });

    if (config.apiKey.trim().isEmpty) {
      await _keyStore.delete(keyFor(config.provider, normalizedUrl));
    } else {
      await _keyStore.write(keyFor(config.provider, normalizedUrl), config.apiKey.trim());
    }
    await _keyStore.delete(SecurityKeys.aiApiKey);
  }

  /// Changing a privacy preference must not commit pending endpoint or key edits.
  Future<void> savePrivacy(AiConfig config) async {
    final now = _db.nowMs();
    await _db.batch((b) {
      b.insertAllOnConflictUpdate(_db.appMeta, [
        for (final (key, value) in [
          (AppMetaKeys.aiSaveMealPhotos, config.saveMealPhotos),
          (AppMetaKeys.aiShareDailySummary, config.shareDailySummary),
        ])
          AppMetaCompanion.insert(key: key, value: value.toString(), updatedAt: now),
      ]);
    });
  }

  Future<void> clearApiKey() async {
    final current = await load();
    await _keyStore.delete(keyFor(current.provider, current.baseUrl));
    await _keyStore.delete(SecurityKeys.aiApiKey);
  }
}
