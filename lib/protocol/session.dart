import 'dart:math';

typedef Json = Map<String, dynamic>;

class IceError implements Exception {
  const IceError(
    this.message, {
    this.retry = false,
    this.status,
    this.code,
  });

  final String message;
  final bool retry;
  final int? status;
  final String? code;

  @override
  String toString() => message;
}

String requiredId(dynamic value) {
  if (value is! String || value.trim().isEmpty) {
    throw const IceError('服务器未提供有效的身份标识');
  }
  return value;
}

final _uuid = RegExp(r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$');

bool isUuid(String value) => _uuid.hasMatch(value);

String uuid(dynamic value) {
  if (value is! String || !_uuid.hasMatch(value)) {
    throw const IceError('服务器返回了无效的 UUID');
  }
  return value.toLowerCase();
}

String generateUuidV4([Random? source]) {
  final random = source ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int start, int end) => [
    for (var i = start; i < end; i++) bytes[i].toRadixString(16).padLeft(2, '0'),
  ].join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

class PairingLink {
  const PairingLink._(this.origin, this.credential);
  final Uri origin;
  final String credential;

  String get maskedPreview {
    final prefix = credential.length >= 6 ? credential.substring(0, 6) : '***';
    return '${origin.origin}/pair#token=$prefix…';
  }

  /// Extract a pairing URL from either a direct URL or a deep-link QR wrapper
  /// such as `t3code://pair?pairingUrl=...` or `icecode://pair?pairingUrl=...`.
  static String extractFromPayload(String payload) {
    final trimmed = payload.trim();
    if (trimmed.isEmpty) {
      throw const IceError('二维码未包含有效的配对链接');
    }
    final wrapper = Uri.tryParse(trimmed);
    if (wrapper != null &&
        {'t3code', 't3code-dev', 't3code-preview', 'icecode'}.contains(
          wrapper.scheme.toLowerCase(),
        )) {
      final nested = wrapper.queryParameters['pairingUrl']?.trim() ?? '';
      if (nested.isNotEmpty) return nested;
    }
    if (trimmed.contains(RegExp(r'\s'))) {
      final embedded = RegExp(
        r'https?://[^\s<>"]+/pair/?#token=[0-9a-fA-F-]+',
      ).firstMatch(trimmed);
      if (embedded != null) return embedded.group(0)!;
    }
    return trimmed;
  }

  static PairingLink parse(String input) {
    final raw = extractFromPayload(input).trim();
    final parts = RegExp(
      r'^(https?://[^/?#\\@%\s]+)\/pair\/?#token=([0-9a-fA-F-]+)$',
    ).firstMatch(raw);
    if (parts == null || !_uuid.hasMatch(parts[2]!)) {
      throw const IceError('请粘贴电脑上生成的完整分享链接');
    }
    final origin = parseOrigin(parts[1]!);
    return PairingLink._(origin, parts[2]!);
  }

  static Uri parseOrigin(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !{'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path.isNotEmpty ||
        value.endsWith(':') ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const IceError('请检查分享地址和端口');
    }
    if (uri.scheme == 'http' && !_localOrTailnetHost(uri.host)) {
      throw const IceError('公网连接需要使用 HTTPS 分享链接');
    }
    return Uri.parse(uri.origin);
  }

  static bool _localOrTailnetHost(String host) {
    final lower = host.toLowerCase();
    if (lower == 'localhost') return true;

    final v6 = lower.startsWith('[') && lower.endsWith(']')
        ? lower.substring(1, lower.length - 1)
        : lower;
    if (v6.contains(':')) {
      if (v6 == '::1' || v6 == '0:0:0:0:0:0:0:1') return true;
      final cleanV6 = v6.split('%').first;
      if (RegExp(r'^[0-9a-f:]+$').hasMatch(cleanV6)) {
        final firstGroup = cleanV6.split(':').first;
        if (firstGroup.isNotEmpty) {
          final full16 = firstGroup.padLeft(4, '0');
          final b0 = int.tryParse(full16.substring(0, 2), radix: 16);
          final b1 = int.tryParse(full16.substring(2, 4), radix: 16);
          if (b0 != null && b1 != null) {
            if ((b0 & 0xfe) == 0xfc) return true;
            if (b0 == 0xfe && (b1 & 0xc0) == 0x80) return true;
          }
        }
      }
      return false;
    }

    final ipv4Parts = lower.split('.');
    if (ipv4Parts.length == 4 &&
        ipv4Parts.every((p) => RegExp(r'^\d{1,3}$').hasMatch(p))) {
      final octets = ipv4Parts.map(int.parse).toList();
      if (octets.every((o) => o >= 0 && o <= 255)) {
        return octets[0] == 127 ||
            (octets[0] == 169 && octets[1] == 254) ||
            octets[0] == 10 ||
            (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
            (octets[0] == 192 && octets[1] == 168) ||
            (octets[0] == 100 && octets[1] >= 64 && octets[1] <= 127);
      }
      return false;
    }

    if (!lower.contains('.')) {
      return RegExp(r'^[a-z0-9][a-z0-9-]{0,62}$').hasMatch(lower);
    }
    for (final suffix in const [
      '.local',
      '.lan',
      '.home.arpa',
      '.internal',
      '.localdomain',
      '.ts.net',
    ]) {
      if (lower.endsWith(suffix) && lower.length > suffix.length) {
        return true;
      }
    }
    return false;
  }
}

class Credential {
  Credential(
    this.id,
    this.origin,
    this.name,
    this.value,
    this.sessionId,
    this.expiresAt, {
    this.lastEnvironmentId,
  }) {
    if (!RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(name)) {
      throw const IceError('无法确认会话 Cookie');
    }
    uuid(value);
    uuid(sessionId);
  }

  final String id;
  final Uri origin;
  final String name;
  final String value;
  final String sessionId;
  final DateTime expiresAt;
  final String? lastEnvironmentId;

  String get cookie => '$name=$value';

  Credential copyWith({
    DateTime? expiresAt,
    String? lastEnvironmentId,
    bool clearLastEnvironment = false,
  }) => Credential(
    id,
    origin,
    name,
    value,
    sessionId,
    expiresAt ?? this.expiresAt,
    lastEnvironmentId: clearLastEnvironment
        ? null
        : (lastEnvironmentId ?? this.lastEnvironmentId),
  );

  factory Credential.issue(
    Uri origin,
    ({String name, String value}) cookie,
    Json body,
  ) {
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return Credential(
      id,
      origin,
      cookie.name,
      cookie.value,
      uuid(body['sessionId']),
      DateTime.parse(body['expiresAt'] as String),
    );
  }

  factory Credential.fromJson(Json data) => Credential(
    requiredId(data['id']),
    PairingLink.parseOrigin(data['origin'] as String),
    data['name'] as String,
    data['value'] as String,
    data['sessionId'] as String,
    DateTime.parse(data['expiresAt'] as String),
    lastEnvironmentId: data['lastEnvironmentId'] as String?,
  );

  Json toJson() => {
    'id': id,
    'origin': origin.origin,
    'name': name,
    'value': value,
    'sessionId': sessionId,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    if (lastEnvironmentId != null) 'lastEnvironmentId': lastEnvironmentId,
  };
}

class Grant {
  const Grant(this.credential, this.permissions);
  final Credential credential;
  final List<String> permissions;

  bool get canRead => permissions.contains('orchestration:read');
  bool get canOperate =>
      canRead && permissions.contains('orchestration:operate');
  bool get canReadFiles =>
      canRead && permissions.contains('filesystem:read');
  bool get canReadDiagnostics => permissions.contains('diagnostics:read');

  factory Grant.verify(Credential key, Json body) {
    final expiresRaw = body['expiresAt'];
    if (body['authenticated'] != true ||
        body['sessionId'] != key.sessionId ||
        body['sessionMethod'] != 'browser-session-cookie' ||
        expiresRaw is! String ||
        DateTime.parse(expiresRaw).isBefore(DateTime.now())) {
      throw const IceError('配对已失效，请重新连接', status: 401);
    }
    final rawList = body.containsKey('permissions') && body['permissions'] != null
        ? body['permissions']
        : body['scopes'];
    final list = rawList is List ? List<String>.from(rawList) : const <String>[];
    final updatedKey = key.copyWith(expiresAt: DateTime.parse(expiresRaw));
    return Grant(updatedKey, list);
  }
}

typedef Environment = ({String id, String label, bool online});

class Environments {
  Environments(Json body)
    : active = uuid(body['activeEnvironmentId']),
      choices = [
        for (final entry in body['environments'] as List)
          (
            id: uuid((entry as Json)['id']),
            label: entry['label'] as String,
            online: entry['online'] as bool,
          ),
      ] {
    if (choices.map((item) => item.id).toSet().length != choices.length ||
        !choices.any((item) => item.id == active)) {
      throw const IceError('当前环境不在授权列表内');
    }
  }

  final String active;
  final List<Environment> choices;

  Environment get selected => choices.firstWhere((item) => item.id == active);

  /// Disambiguates environments that share the same human label by appending
  /// the trailing 6 hex chars of their environment UUID.
  String displayLabel(Environment item) {
    final duplicates =
        choices.where((other) => other.label == item.label).length > 1;
    if (!duplicates) return item.label;
    final tail = item.id.length > 6
        ? item.id.substring(item.id.length - 6)
        : item.id;
    return '${item.label} · $tail';
  }

  String get selectedDisplayLabel => displayLabel(selected);
}

void checkEnvironment(Json data, String expectedId) {
  if (uuid(data['environmentId']) != expectedId) {
    throw const IceError('环境身份不一致，请刷新授权列表');
  }
  if (data['orchestrationProtocolVersion'] != 2) {
    final version = data['orchestrationProtocolVersion'];
    throw IceError(
      '需要协议 V2，服务器协议为 ${version is int ? version : '未知版本'}。请检查双方版本',
    );
  }
}
