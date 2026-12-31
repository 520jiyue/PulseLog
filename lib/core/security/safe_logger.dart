import 'package:flutter/foundation.dart';

/// 脱敏日志工具：避免在日志中泄露密钥、手机号、身份证号或敏感诊断正文。
abstract final class SafeLogger {
  static final _phonePattern = RegExp(r'\b1[3-9]\d{9}\b');
  static final _idCardPattern =
      RegExp(r'\b\d{17}[\dXx]\b');
  static final _hexKeyPattern = RegExp(r'\b[0-9a-fA-F]{32,}\b');
  static final _keyValuePattern = RegExp(
    r'(password|passwd|secret|token|key|diagnosis|chief_complaint)\s*[:=]\s*[^\s,;]+',
    caseSensitive: false,
  );

  /// 对文本做敏感信息脱敏处理。
  static String redact(String message) {
    return message
        .replaceAll(_idCardPattern, '[REDACTED_ID]')
        .replaceAll(_phonePattern, '[REDACTED_PHONE]')
        .replaceAll(_hexKeyPattern, '[REDACTED_HEX]')
        .replaceAllMapped(_keyValuePattern, (m) => '${m.group(1)}=[REDACTED]');
  }

  /// 仅在 debug / profile 模式下输出脱敏后的诊断信息。
  static void info(String tag, String message) {
    if (kReleaseMode) return;
    debugPrint('[$tag] ${redact(message)}');
  }

  /// 错误日志：始终脱敏，不直接打印原始堆栈中的用户正文。
  static void warn(String tag, String message) {
    if (kReleaseMode) return;
    debugPrint('[$tag][WARN] ${redact(message)}');
  }
}
