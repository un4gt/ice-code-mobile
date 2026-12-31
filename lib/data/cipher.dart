import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import '../protocol/session.dart';

/// Authenticated encryption wrapper (ChaCha20-Poly1305 AEAD, 256-bit key).
/// Envelope layout:
///   [0]      version byte (0x01)
///   [1..13]  96-bit random nonce (12 bytes)
///   [13..-16] ciphertext
///   [-16..]  128-bit Poly1305 authentication tag (16 bytes)
///
/// Associated data (AAD) binds:
///   connectionId + environmentId + scope + recordKey + revision
class PayloadCipher {
  PayloadCipher();

  static const int envelopeVersion = 1;
  static const int nonceLength = 12;
  static const int macLength = 16;
  static final _algorithm = Chacha20.poly1305Aead();

  static Uint8List generateKeyBytes([Random? random]) {
    final rng = random ?? Random.secure();
    return Uint8List.fromList(
      List<int>.generate(32, (_) => rng.nextInt(256)),
    );
  }

  static List<int> buildAad({
    required String connectionId,
    required String environmentId,
    required String scope,
    required String recordKey,
    required int revision,
  }) => utf8.encode(
    'ice-aead-v1|$connectionId|$environmentId|$scope|$recordKey|$revision',
  );

  Future<Uint8List> encryptJson({
    required Uint8List keyBytes,
    required List<int> aad,
    required Json payload,
  }) async {
    if (keyBytes.length != 32) {
      throw const IceError('本地加密密钥长度无效');
    }
    final rng = Random.secure();
    final nonce = List<int>.generate(nonceLength, (_) => rng.nextInt(256));
    final cleartext = utf8.encode(jsonEncode(payload));
    final box = await _algorithm.encrypt(
      cleartext,
      secretKey: SecretKey(keyBytes),
      nonce: nonce,
      aad: aad,
    );
    final out = BytesBuilder(copy: false)
      ..addByte(envelopeVersion)
      ..add(box.nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return out.takeBytes();
  }

  Future<Json> decryptJson({
    required Uint8List keyBytes,
    required List<int> aad,
    required Uint8List envelope,
  }) async {
    if (keyBytes.length != 32) {
      throw const IceError('本地加密密钥长度无效');
    }
    if (envelope.length < 1 + nonceLength + macLength) {
      throw const IceError('加密记录已损坏');
    }
    final version = envelope[0];
    if (version != envelopeVersion) {
      throw IceError('不支持的加密记录版本（v$version）');
    }
    final nonce = Uint8List.sublistView(envelope, 1, 1 + nonceLength);
    final macStart = envelope.length - macLength;
    final cipherText = Uint8List.sublistView(envelope, 1 + nonceLength, macStart);
    final macBytes = Uint8List.sublistView(envelope, macStart);
    final box = SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes));
    try {
      final clear = await _algorithm.decrypt(
        box,
        secretKey: SecretKey(keyBytes),
        aad: aad,
      );
      return jsonDecode(utf8.decode(clear)) as Json;
    } on SecretBoxAuthenticationError {
      throw const IceError('本地加密草稿完整性校验失败');
    }
  }
}
