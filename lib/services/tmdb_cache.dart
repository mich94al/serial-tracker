import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lokalny cache JSON dla zapytań TMDB z obsługą TTL oraz fallbackiem offline.
///
/// Na Web (`kIsWeb`) używa szybkiego cache w pamięci RAM (LRU), aby nie zapychać
/// limitu ~5 MB w `window.localStorage` (co powodowało `QuotaExceededError` na iOS/Web),
/// oraz jednorazowo sprząta ewentualne stare wpisy `tmdb_cache_v1_*` z `localStorage`.
/// Na Android/iOS zapisuje wpisy w `SharedPreferences` z limitem liczby wpisów (LRU).
class TmdbCache {
  static const String prefix = 'tmdb_cache_v1_';
  static const int maxMemoryEntries = 80;
  static const int maxPersistentEntries = 100;

  final ValueNotifier<bool> isUsingOfflineCache = ValueNotifier<bool>(false);
  final LinkedHashMap<String, ({int savedAtMs, Map<String, dynamic> data})>
      _memoryCache = LinkedHashMap();

  bool _webStorageCleaned = false;

  Future<void> _cleanupLegacyWebCacheIfNeeded() async {
    if (!kIsWeb || _webStorageCleaned) return;
    _webStorageCleaned = true;
    try {
      await clearPersistentCache();
    } catch (_) {}
  }

  /// Usuwa wszystkie wpisy `tmdb_cache_v1_*` z `SharedPreferences` / `localStorage`.
  static Future<int> clearPersistentCache() async {
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
    for (final k in keys) {
      await prefs.remove(k);
    }
    return keys.length;
  }

  Future<Map<String, dynamic>?> get(
    String key, {
    Duration ttl = const Duration(hours: 6),
    bool allowExpired = false,
    DateTime? now,
  }) async {
    await _cleanupLegacyWebCacheIfNeeded();
    final current = now ?? DateTime.now().toUtc();

    // 1. Szybki odczyt z cache w pamięci RAM (zawsze na Web, oraz jako L1 na mobile).
    final memEntry = _memoryCache.remove(key);
    if (memEntry != null) {
      // Przesuń na koniec (najświeżej użyty — LRU).
      _memoryCache[key] = memEntry;
      final savedAt =
          DateTime.fromMillisecondsSinceEpoch(memEntry.savedAtMs, isUtc: true);
      final isExpired = current.difference(savedAt) > ttl;
      if (!isExpired || allowExpired) {
        return Map<String, dynamic>.from(memEntry.data);
      }
      if (kIsWeb) return null;
    }

    if (kIsWeb) return null;

    // 2. Odczyt z trwałego cache (Android / iOS / testy).
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$prefix$key');
      if (raw == null || raw.isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;

      final savedAtMs = (decoded['savedAt'] as num?)?.toInt();
      final data = decoded['data'];
      if (savedAtMs == null || data is! Map) return null;

      final savedAt =
          DateTime.fromMillisecondsSinceEpoch(savedAtMs, isUtc: true);
      final isExpired = current.difference(savedAt) > ttl;

      if (isExpired && !allowExpired) {
        return null;
      }

      final typedData = Map<String, dynamic>.from(data);
      _putMemory(key, savedAtMs, typedData);
      return Map<String, dynamic>.from(typedData);
    } catch (_) {
      return null;
    }
  }

  void _putMemory(String key, int savedAtMs, Map<String, dynamic> data) {
    _memoryCache.remove(key);
    _memoryCache[key] = (
      savedAtMs: savedAtMs,
      data: Map<String, dynamic>.from(data),
    );
    while (_memoryCache.length > maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  Future<void> put(
    String key,
    Map<String, dynamic> data, {
    DateTime? now,
  }) async {
    await _cleanupLegacyWebCacheIfNeeded();
    final savedAtMs = (now ?? DateTime.now().toUtc()).millisecondsSinceEpoch;
    _putMemory(key, savedAtMs, data);

    // Na Web nie zapisujemy dużych JSON-ów TMDB do localStorage (limit ~5 MB).
    if (kIsWeb) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'savedAt': savedAtMs,
        'data': data,
      });
      try {
        await prefs.setString('$prefix$key', payload);
      } catch (_) {
        // W razie błędu miejsca usuń najstarsze wpisy cache i spróbuj raz jeszcze.
        await _evictOldestPersistent(prefs, keepCount: maxPersistentEntries ~/ 2);
        await prefs.setString('$prefix$key', payload);
      }
      await _evictOldestPersistent(prefs, keepCount: maxPersistentEntries);
    } catch (_) {
      // Błąd zapisu do cache nie powinien przerywać działania aplikacji.
    }
  }

  Future<void> _evictOldestPersistent(
    SharedPreferences prefs, {
    required int keepCount,
  }) async {
    final keys = prefs.getKeys().where((k) => k.startsWith(prefix)).toList();
    if (keys.length <= keepCount) return;

    final entries = <({String key, int savedAtMs})>[];
    for (final k in keys) {
      var ts = 0;
      try {
        final raw = prefs.getString(k);
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map && decoded['savedAt'] is num) {
            ts = (decoded['savedAt'] as num).toInt();
          }
        }
      } catch (_) {}
      entries.add((key: k, savedAtMs: ts));
    }
    entries.sort((a, b) => a.savedAtMs.compareTo(b.savedAtMs));
    final toRemove = entries.length - keepCount;
    for (var i = 0; i < toRemove; i++) {
      await prefs.remove(entries[i].key);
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
    final memCount = _memoryCache.length;
    _memoryCache.clear();
    final persistentCount = await clearPersistentCache();
    return persistentCount > memCount ? persistentCount : memCount;
  }

  void dispose() {
    isUsingOfflineCache.dispose();
  }
}
