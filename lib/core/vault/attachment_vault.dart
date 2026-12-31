import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'attachment_cipher.dart';

/// 落盘后的内容寻址文件元数据。
class VaultFile {
  const VaultFile({
    required this.sha256Hex,
    required this.relativePath,
    required this.byteSize,
    this.encrypted = false,
  });

  final String sha256Hex;
  final String relativePath;
  final int byteSize;
  final bool encrypted;
}

/// 附件保险库：按明文 SHA-256 内容寻址去重存储病历图片与 PDF，
/// 可选挂载 [AttachmentCipher] 实现落盘静态加密，
/// 并严格校验相对路径以防止目录越界。
class AttachmentVault {
  AttachmentVault(this._rootDir, {this.cipher});

  /// `vault/` 根目录。
  final Directory _rootDir;

  /// 可选 AES-256-GCM 静态加密器（生产环境默认启用）。
  final AttachmentCipher? cipher;

  static const _uuid = Uuid();

  Future<void> ensureInitialized() async {
    if (!await _rootDir.exists()) {
      await _rootDir.create(recursive: true);
    }
  }

  /// 将内存字节写入保险库（相同明文内容自动去重，仅落盘一次）。
  Future<VaultFile> putBytes(
    Uint8List bytes, {
    String extension = '',
  }) async {
    await ensureInitialized();
    final digest = sha256.convert(bytes).toString();
    final normalizedExt = _normalizeExtension(extension);
    final relPath = _buildRelPath(digest, normalizedExt);
    final target = _resolveSafe(relPath);

    if (!await target.exists()) {
      await target.parent.create(recursive: true);
      final toWrite = cipher == null ? bytes : await cipher!.encrypt(bytes);
      final tmp = File('${target.path}.${_uuid.v4()}.tmp');
      await tmp.writeAsBytes(toWrite, flush: true);
      await tmp.rename(target.path);
    }

    return VaultFile(
      sha256Hex: digest,
      relativePath: relPath,
      byteSize: bytes.length,
      encrypted: cipher != null,
    );
  }

  /// 将已有文件复制入保险库（未加密时流式复制；启用加密时按明文摘要去重后加密落盘）。
  Future<VaultFile> putFile(File sourceFile, {String? extension}) async {
    if (cipher != null) {
      final bytes = await sourceFile.readAsBytes();
      return putBytes(
        bytes,
        extension: extension ?? p.extension(sourceFile.path),
      );
    }

    await ensureInitialized();
    final digest = (await sha256.bind(sourceFile.openRead()).first).toString();
    final ext = _normalizeExtension(extension ?? p.extension(sourceFile.path));
    final relPath = _buildRelPath(digest, ext);
    final target = _resolveSafe(relPath);
    final size = await sourceFile.length();

    if (!await target.exists()) {
      await target.parent.create(recursive: true);
      final tmp = File('${target.path}.${_uuid.v4()}.tmp');
      await sourceFile.copy(tmp.path);
      await tmp.rename(target.path);
    }

    return VaultFile(
      sha256Hex: digest,
      relativePath: relPath,
      byteSize: size,
    );
  }

  /// 将相对路径安全解析为保险库内的绝对文件对象。
  /// 遇到绝对路径或 `..` 越界时抛出 [ArgumentError]。
  File resolveSafe(String relativePath) => _resolveSafe(relativePath);

  Future<bool> exists(String relativePath) => _resolveSafe(relativePath).exists();

  /// 读取附件明文字节（启用加密时自动解密并验证 GCM 认证标签）。
  Future<Uint8List> readBytes(String relativePath) async {
    final stored = await _resolveSafe(relativePath).readAsBytes();
    if (cipher == null) return stored;
    return cipher!.decrypt(stored);
  }

  /// 清理不在 [activeRelPaths] 中的孤儿文件，返回已删除文件数量。
  /// 调用方须先合并数据库活跃引用、软删除保留期引用、备份读取与待同步引用。
  Future<int> garbageCollect(Set<String> activeRelPaths) async {
    if (!await _rootDir.exists()) return 0;

    final normalizedActive = activeRelPaths
        .map((e) => p.posix.normalize(e.replaceAll('\\', '/')))
        .toSet();
    final rootNorm = p.normalize(_rootDir.absolute.path);
    var deletedCount = 0;

    await for (final entity in _rootDir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final rel = p.posix.normalize(
        p.relative(entity.absolute.path, from: rootNorm).replaceAll('\\', '/'),
      );
      if (!normalizedActive.contains(rel)) {
        await entity.delete();
        deletedCount++;
      }
    }
    return deletedCount;
  }

  String _buildRelPath(String sha256Hex, String normalizedExt) {
    final prefix = sha256Hex.substring(0, 2);
    return p.posix.join(prefix, '$sha256Hex$normalizedExt');
  }

  String _normalizeExtension(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    final withDot = trimmed.startsWith('.') ? trimmed : '.$trimmed';
    // 仅允许简单字母数字扩展名，避免路径注入。
    if (!RegExp(r'^\.[a-z0-9]{1,10}$').hasMatch(withDot)) {
      return '';
    }
    return withDot;
  }

  File _resolveSafe(String relativePath) {
    if (relativePath.isEmpty ||
        p.isAbsolute(relativePath) ||
        relativePath.startsWith('/') ||
        relativePath.startsWith('\\')) {
      throw ArgumentError.value(relativePath, 'relativePath', '必须为保险库内相对路径');
    }

    final rootPath = p.normalize(_rootDir.absolute.path);
    final resolved = p.normalize(p.join(rootPath, relativePath));
    if (!p.isWithin(rootPath, resolved)) {
      throw ArgumentError.value(relativePath, 'relativePath', '禁止越出保险库根目录');
    }
    return File(resolved);
  }
}
