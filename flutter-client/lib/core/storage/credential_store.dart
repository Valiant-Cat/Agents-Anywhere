import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models.dart';
import '../network/api_client.dart';

class StoredCredential {
  const StoredCredential({required this.serverUrl, required this.token});

  final String serverUrl;
  final String token;
}

class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _serverKey = 'agents-anywhere.server-url';
  static const _tokenKey = 'agents-anywhere.access-token';
  static const _profileKey = 'aa.native.restoration.login.v1';
  final FlutterSecureStorage _storage;

  Future<StoredCredential?> read() async {
    final values = await Future.wait<String?>(<Future<String?>>[
      _storage.read(key: _serverKey),
      _storage.read(key: _tokenKey),
    ]);
    final server = values[0]?.trim();
    final token = values[1]?.trim();
    if (server == null || server.isEmpty || token == null || token.isEmpty) {
      return null;
    }
    return StoredCredential(serverUrl: server, token: token);
  }

  Future<void> write(StoredCredential credential) async {
    await Future.wait<void>(<Future<void>>[
      _storage.write(key: _serverKey, value: credential.serverUrl),
      _storage.write(key: _tokenKey, value: credential.token),
    ]);
  }

  Future<UserProfile?> readProfile({
    required String serverUrl,
    required String token,
  }) async {
    try {
      final raw = await _storage.read(key: _profileKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final envelope = asJsonMap(decoded);
      final savedServer = stringValue(envelope['server']);
      final fingerprint = stringValue(envelope['credentialFingerprint']);
      final expectedServer = ApiClient.normalizeServerUrl(serverUrl);
      final expectedFingerprint = sha256.convert(utf8.encode(token)).toString();
      if (savedServer != expectedServer || fingerprint != expectedFingerprint) {
        return null;
      }
      final profile = envelope['profile'];
      return profile is Map ? UserProfile.fromJson(asJsonMap(profile)) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> writeProfile({
    required String serverUrl,
    required String token,
    required UserProfile profile,
  }) {
    return _storage.write(
      key: _profileKey,
      value: jsonEncode(<String, dynamic>{
        'server': ApiClient.normalizeServerUrl(serverUrl),
        'credentialFingerprint': sha256.convert(utf8.encode(token)).toString(),
        'profile': profile.toJson(),
      }),
    );
  }

  Future<void> clear() async {
    await Future.wait<void>(<Future<void>>[
      _storage.delete(key: _serverKey),
      _storage.delete(key: _tokenKey),
      _storage.delete(key: _profileKey),
    ]);
  }
}

class AppPreferences {
  AppPreferences({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _appearanceKey = 'agents-anywhere.appearance';
  static const _projectModeKey = 'agents-anywhere.project-mode';
  static const _compactSessionsKey = 'agents-anywhere.compact-sessions';
  static const _plainFadeKey = 'aa.native.chat.reveal.plain-fade';
  final FlutterSecureStorage _storage;

  Future<String> appearance() async {
    return await _storage.read(key: _appearanceKey) ?? 'system';
  }

  Future<void> setAppearance(String value) {
    return _storage.write(key: _appearanceKey, value: value);
  }

  Future<bool> projectMode() async {
    return (await _storage.read(key: _projectModeKey)) != 'false';
  }

  Future<void> setProjectMode(bool value) {
    return _storage.write(key: _projectModeKey, value: '$value');
  }

  Future<bool> compactSessions() async {
    return (await _storage.read(key: _compactSessionsKey)) == 'true';
  }

  Future<void> setCompactSessions(bool value) {
    return _storage.write(key: _compactSessionsKey, value: '$value');
  }

  Future<bool> revealAnimations() async {
    return (await _storage.read(key: _plainFadeKey)) != 'true';
  }

  Future<void> setRevealAnimations(bool enabled) {
    return _storage.write(key: _plainFadeKey, value: '${!enabled}');
  }
}
