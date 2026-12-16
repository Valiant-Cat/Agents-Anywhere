import 'package:flutter_secure_storage/flutter_secure_storage.dart';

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

  Future<void> clear() async {
    await Future.wait<void>(<Future<void>>[
      _storage.delete(key: _serverKey),
      _storage.delete(key: _tokenKey),
    ]);
  }
}
