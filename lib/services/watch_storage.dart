import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/series.dart';

/// Przechowuje postęp oglądania lokalnie (SharedPreferences).
/// Struktura danych odpowiada docelowej kolekcji Firestore:
/// `users/{uid}/watched/{seriesId}`.
class WatchStorage extends ChangeNotifier {
  static const String _storageKey = 'watched_series_v1';
  final Map<int, WatchedSeries> _items = {};
  bool _loaded = false;

  bool get isLoaded => _loaded;
  List<WatchedSeries> get allSeries =>
      _items.values.toList()..sort((a, b) => a.title.compareTo(b.title));

  WatchedSeries? getSeries(int seriesId) => _items[seriesId];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List<dynamic>;
      _items.clear();
      for (final entry in decoded) {
        final item = WatchedSeries.fromJson(entry as Map<String, dynamic>);
        _items[item.seriesId] = item;
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_items.values.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
    notifyListeners();
  }

  Future<void> toggleEpisode(TvSeries series, Episode episode) async {
    final existing = _items[series.id];
    final keys = Set<String>.from(existing?.watchedKeys ?? const {});
    if (keys.contains(episode.key)) {
      keys.remove(episode.key);
    } else {
      keys.add(episode.key);
    }

    if (keys.isEmpty) {
      _items.remove(series.id);
    } else {
      _items[series.id] = WatchedSeries(
        seriesId: series.id,
        title: series.title,
        posterPath: series.posterPath,
        totalEpisodes: series.totalEpisodes > 0
            ? series.totalEpisodes
            : (existing?.totalEpisodes ?? keys.length),
        watchedKeys: keys,
      );
    }
    await _save();
  }

  Future<void> markSeasonWatched(
    TvSeries series,
    List<Episode> episodes, {
    required bool watched,
  }) async {
    final existing = _items[series.id];
    final keys = Set<String>.from(existing?.watchedKeys ?? const {});
    for (final ep in episodes) {
      if (watched) {
        keys.add(ep.key);
      } else {
        keys.remove(ep.key);
      }
    }

    if (keys.isEmpty) {
      _items.remove(series.id);
    } else {
      _items[series.id] = WatchedSeries(
        seriesId: series.id,
        title: series.title,
        posterPath: series.posterPath,
        totalEpisodes: series.totalEpisodes > 0
            ? series.totalEpisodes
            : (existing?.totalEpisodes ?? keys.length),
        watchedKeys: keys,
      );
    }
    await _save();
  }
}
