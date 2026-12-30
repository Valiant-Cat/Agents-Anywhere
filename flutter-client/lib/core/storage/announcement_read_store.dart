import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models.dart';
import '../network/api_client.dart';

class AnnouncementReadStore {
  AnnouncementReadStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'agentsAnywhere.announcementRead.v1';
  final FlutterSecureStorage _storage;

  Future<bool> isUnread(
    PublicAnnouncement announcement, {
    required String serverUrl,
  }) async {
    final published = announcement.publishedDate;
    if (published == null) return false;
    final entries = await _readEntries();
    final stored = DateTime.tryParse(entries[_scope(serverUrl)] ?? '');
    return stored == null || published.isAfter(stored);
  }

  Future<void> markRead(
    PublicAnnouncement announcement, {
    required String serverUrl,
  }) async {
    final published = announcement.publishedDate;
    if (published == null) return;
    final entries = await _readEntries();
    final scope = _scope(serverUrl);
    final stored = DateTime.tryParse(entries[scope] ?? '');
    if (stored != null && !published.isAfter(stored)) return;
    entries[scope] = announcement.publishedAt;
    await _storage.write(key: _key, value: jsonEncode(entries));
  }

  Future<Map<String, String>> _readEntries() async {
    final raw = await _storage.read(key: _key);
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      return <String, String>{
        for (final entry in decoded.entries)
          entry.key.toString(): entry.value.toString(),
      };
    } catch (_) {
      return <String, String>{};
    }
  }

  String _scope(String serverUrl) {
    try {
      return ApiClient.normalizeServerUrl(serverUrl);
    } catch (_) {
      return serverUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    }
  }
}
