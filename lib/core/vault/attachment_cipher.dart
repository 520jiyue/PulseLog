import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// 附件静态加密器（AES-256-GCM）。
///
/// 二进制格式：`magic("PLAF", 4B) + version(1B=1) + nonce(12B) + ciphertext + mac(16B)`
class AttachmentCipher {
  AttachmentCipher(Uint8List keyBytes)
      : assert(keyBytes.length == 32, '密钥必须为 32 字节 (256-bit)'),
        _secretKey = SecretKey(keyBytes);

  static final _magic = <int>[0x50, 0x4C, 0x41, 0x46]; // "PLAF"
  static const _version = 1;
  static const _nonceLength = 12;
  static const _macLength = 16;
  static const _headerLength = 4 + 1 + _nonceLength;

  final SecretKey _secretKey;
  final AesGcm _algorithm = AesGcm.with256bits();

  Future<Uint8List> encrypt(Uint8List plaintext) async {
    final nonce = _algorithm.newNonce();
    final secretBox = await _algorithm.encrypt(
      plaintext,
      secretKey: _secretKey,
      nonce: nonce,
    );
    final out = BytesBuilder(copy: false)
      ..add(_magic)
      ..addByte(_version)
      ..add(secretBox.nonce)
      ..add(secretBox.cipherText)
      ..add(secretBox.mac.bytes);
    return out.toBytes();
  }

  Future<Uint8List> decrypt(Uint8List envelope) async {
    if (envelope.length < _headerLength + _macLength) {
      throw const FormatException('加密附件格式无效或已损坏（长度不足）');
    }
    for (var i = 0; i < _magic.length; i++) {
      if (envelope[i] != _magic[i]) {
        throw const FormatException('加密附件魔数不匹配');
      }
    }
    if (envelope[4] != _version) {
      throw FormatException('不支持的加密附件版本: ${envelope[4]}');
    }

    final nonce = envelope.sublist(5, 5 + _nonceLength);
    final cipherEnd = envelope.length - _macLength;
    final cipherText = envelope.sublist(_headerLength, cipherEnd);
    final mac = Mac(envelope.sublist(cipherEnd));

    final box = SecretBox(cipherText, nonce: nonce, mac: mac);
    final clear = await _algorithm.decrypt(box, secretKey: _secretKey);
    return Uint8List.fromList(clear);
  }
}
