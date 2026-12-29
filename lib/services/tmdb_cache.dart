import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lokalny cache JSON dla zapytań TMDB oparty o SharedPreferences z obsługą TTL
/// oraz automatycznym fallbackiem offline (stale cache) przy braku sieci.
class TmdbCache {
  static const String _prefix = 'tmdb_cache_v1_';

  final ValueNotifier<bool> isUsingOfflineCache = ValueNotifier<bool>(false);

  Future<Map<String, dynamic>?> get(
    String key, {
    Duration ttl = const Duration(hours: 6),
    bool allowExpired = false,
    DateTime? now,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefix$key');
      if (raw == null || raw.isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;

      final savedAtMs = (decoded['savedAt'] as num?)?.toInt();
      final data = decoded['data'];
      if (savedAtMs == null || data is! Map) return null;

      final current = now ?? DateTime.now().toUtc();
      final savedAt =
          DateTime.fromMillisecondsSinceEpoch(savedAtMs, isUtc: true);
      final isExpired = current.difference(savedAt) > ttl;

      if (isExpired && !allowExpired) {
        return null;
      }

      return Map<String, dynamic>.from(data);
    } catch (_) {
      return null;
    }
  }

  Future<void> put(
    String key,
    Map<String, dynamic> data, {
    DateTime? now,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'savedAt': (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch,
        'data': data,
      });
      await prefs.setString('$_prefix$key', payload);
    } catch (_) {
      // Błąd zapisu do cache nie powinien przerywać działania aplikacji.
    }
  }

  void markOnline() {
    if (isUsingOfflineCache.value) {
      isUsingOfflineCache.value = false;
    }
  }

  void markOfflineFallback() {
    if (!isUsingOfflineCache.value) {
      isUsingOfflineCache.value = true;
    }
  }

  Future<int> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith(_prefix)).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
    return keys.length;
  }

  void dispose() {
    isUsingOfflineCache.dispose();
  }
}
