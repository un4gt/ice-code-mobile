import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../data/cipher.dart';
import '../protocol/session.dart';

abstract class Vault {
  Future<List<Credential>> load();
  Future<void> save(Credential key);
  Future<void> remove(String id);

  // Extended capabilities with safe in-memory defaults so existing test mocks
  // (`MemoryVault`, `_EmptyVault`) work without boilerplate.
  static final _fallbackCipherKeys = <String, Uint8List>{};
  static final _fallbackLastActive = <int, String?>{};

  Future<Uint8List> loadOrCreateCipherKey(String connectionId) async =>
      _fallbackCipherKeys.putIfAbsent(
        '${identityHashCode(this)}:$connectionId',
        PayloadCipher.generateKeyBytes,
      );

  Future<void> removeCipherKey(String connectionId) async {
    _fallbackCipherKeys.remove('${identityHashCode(this)}:$connectionId');
  }

  Future<String?> loadLastActiveId() async =>
      _fallbackLastActive[identityHashCode(this)];

  Future<void> saveLastActiveId(String? connectionId) async {
    _fallbackLastActive[identityHashCode(this)] = connectionId;
  }
}

class SecureVault extends Vault {
  SecureVault() : _prefix = 'ice.connection.v1.';
  SecureVault.forIntegrationTest() : _prefix = 'ice.test.connection.v1.';

  final String _prefix;
  String get _cipherKeyPrefix => '${_prefix}cipher.';
  String get _lastActiveKey => '${_prefix}meta.lastActive';

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );

  @override
  Future<List<Credential>> load() async {
    final values = await _storage.readAll();
    final keys = <Credential>[];
    for (final entry in values.entries) {
      if (!entry.key.startsWith(_prefix)) continue;
      if (entry.key.startsWith(_cipherKeyPrefix) ||
          entry.key == _lastActiveKey) {
        continue;
      }
      final key = Credential.fromJson(jsonDecode(entry.value) as Json);
      if ('$_prefix${key.id}' != entry.key) {
        throw const IceError('本机配对记录不一致');
      }
      keys.add(key);
    }
    return keys;
  }

  @override
  Future<void> save(Credential key) =>
      _storage.write(key: '$_prefix${key.id}', value: jsonEncode(key.toJson()));

  @override
  Future<void> remove(String id) async {
    await _storage.delete(key: '$_prefix$id');
    await removeCipherKey(id);
  }

  @override
  Future<Uint8List> loadOrCreateCipherKey(String connectionId) async {
    final storageKey = '$_cipherKeyPrefix$connectionId';
    final existing = await _storage.read(key: storageKey);
    if (existing != null && existing.isNotEmpty) {
      final decoded = base64Decode(existing);
      if (decoded.length == 32) return decoded;
    }
    final generated = PayloadCipher.generateKeyBytes();
    await _storage.write(key: storageKey, value: base64Encode(generated));
    return generated;
  }

  @override
  Future<void> removeCipherKey(String connectionId) =>
      _storage.delete(key: '$_cipherKeyPrefix$connectionId');

  @override
  Future<String?> loadLastActiveId() => _storage.read(key: _lastActiveKey);

  @override
  Future<void> saveLastActiveId(String? connectionId) {
    if (connectionId == null) {
      return _storage.delete(key: _lastActiveKey);
    }
    return _storage.write(key: _lastActiveKey, value: connectionId);
  }
}
