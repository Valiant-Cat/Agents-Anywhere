import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../models.dart';
import '../network/api_client.dart';

class LocalCacheStore {
  LocalCacheStore._(this._directory);

  static const int _archiveVersion = 1;
  static const int _maximumArchiveBytes = 64 * 1024 * 1024;
  static const int _maximumSessions = 8;
  static const int _maximumTotalBytes = 128 * 1024 * 1024;

  final Directory _directory;

  static Future<LocalCacheStore?> open({
    required String serverUrl,
    required String accountId,
  }) async {
    try {
      final support = await getApplicationSupportDirectory();
      final normalized = ApiClient.normalizeServerUrl(serverUrl);
      final scope = sha256
          .convert(utf8.encode('$normalized\u001f$accountId'))
          .toString();
      final directory = Directory(
        '${support.path}/AgentsAnywhere/Offline/v1/$scope',
      );
      await directory.create(recursive: true);
      return LocalCacheStore._(directory);
    } catch (_) {
      return null;
    }
  }

  Future<DashboardData?> readDashboard() async {
    final value = await _read('dashboard');
    if (value is! Map) return null;
    try {
      return DashboardData.fromSnapshot(asJsonMap(value));
    } catch (_) {
      return null;
    }
  }

  Future<void> writeDashboard(DashboardData dashboard) {
    return _write('dashboard', dashboard.toJson());
  }

  Future<Map<String, dynamic>?> readSession(String id) async {
    final value = await _read(_sessionKey(id));
    return value is Map ? asJsonMap(value) : null;
  }

  Future<void> writeSession(String id, Map<String, dynamic> archive) async {
    final key = _sessionKey(id);
    final isNew = !await File(_url(key).path).exists();
    await _write(key, archive);
    if (isNew) await _trimSessions();
  }

  Future<void> removeSession(String id) async {
    final file = _url(_sessionKey(id));
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Cache cleanup must never interrupt account or session operations.
    }
  }

  Future<void> clear() async {
    try {
      if (await _directory.exists()) {
        await _directory.delete(recursive: true);
      }
    } catch (_) {
      // Cache cleanup is best-effort.
    }
  }

  Future<Object?> _read(String key) async {
    try {
      final file = _url(key);
      if (!await file.exists()) return null;
      final length = await file.length();
      if (length > _maximumArchiveBytes) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final envelope = asJsonMap(decoded);
      if (intValue(envelope['version']) != _archiveVersion) return null;
      return envelope['value'];
    } catch (_) {
      return null;
    }
  }

  Future<void> _write(String key, Object? value) async {
    try {
      await _directory.create(recursive: true);
      final bytes = utf8.encode(
        jsonEncode(<String, dynamic>{
          'version': _archiveVersion,
          'value': value,
        }),
      );
      if (bytes.length > _maximumArchiveBytes) return;
      final target = _url(key);
      final temporary = File('${target.path}.tmp');
      await temporary.writeAsBytes(bytes, flush: true);
      await temporary.rename(target.path);
    } catch (_) {
      // A full or unavailable disk must not prevent reading or sending.
    }
  }

  Future<void> _trimSessions() async {
    try {
      if (!await _directory.exists()) return;
      final sessions = <File>[];
      await for (final entity in _directory.list(followLinks: false)) {
        if (entity is File &&
            entity.uri.pathSegments.isNotEmpty &&
            entity.uri.pathSegments.last.startsWith('session-') &&
            entity.path.endsWith('.json')) {
          sessions.add(entity);
        }
      }
      final dated = <(File, DateTime, int)>[];
      for (final file in sessions) {
        final stat = await file.stat();
        dated.add((file, stat.modified, stat.size));
      }
      dated.sort((left, right) => right.$2.compareTo(left.$2));
      var total = 0;
      for (var index = 0; index < dated.length; index++) {
        final item = dated[index];
        total += item.$3;
        if (index >= _maximumSessions || total > _maximumTotalBytes) {
          try {
            await item.$1.delete();
          } catch (_) {
            // Best-effort cache trimming.
          }
        }
      }
    } catch (_) {
      // Best-effort cache trimming.
    }
  }

  String _sessionKey(String id) {
    return 'session-${sha256.convert(utf8.encode(id))}';
  }

  File _url(String key) {
    return File('${_directory.path}/$key.json');
  }
}
