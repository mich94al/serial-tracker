import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../firebase_options.dart';
import '../models/series.dart';
import 'tmdb_service.dart';

/// Przechowuje postęp oglądania w Cloud Firestore (`users/{uid}/watched/{seriesId}`)
/// dla zalogowanego użytkownika oraz lokalnie (SharedPreferences) jako fallback.
class WatchStorage extends ChangeNotifier {
  static const String _storageKey = 'watched_series_v1';
  final Map<int, WatchedSeries> _items = {};
  bool _loaded = false;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _firestoreSub;

  bool get isLoaded => _loaded;
  bool get isFirebaseReady => Firebase.apps.isNotEmpty;
  User? get currentUser =>
      isFirebaseReady ? FirebaseAuth.instance.currentUser : null;

  FirebaseFirestore get _db => FirebaseFirestore.instanceFor(
        app: Firebase.app(),
        databaseId: DefaultFirebaseOptions.firestoreDatabaseId,
      );

  List<WatchedSeries> get allSeries =>
      _items.values.toList()..sort((a, b) => a.title.compareTo(b.title));

  WatchedSeries? getSeries(int seriesId) => _items[seriesId];

  Future<void> load() async {
    await _loadLocal();
    if (isFirebaseReady) {
      _authSub?.cancel();
      _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
        _firestoreSub?.cancel();
        if (user != null) {
          _mergeLocalAndSubscribe(user.uid);
        }
        notifyListeners();
      });
    }
    _loaded = true;
    notifyListeners();
  }

  /// Łączy lokalnie zapisane postępy z chmurą przy pierwszym logowaniu,
  /// aby nie stracić odcinków oznaczonych przed zalogowaniem.
  Future<void> _mergeLocalAndSubscribe(String uid) async {
    final localBackup = Map<int, WatchedSeries>.from(_items);
    final colRef = _db.collection('users').doc(uid).collection('watched');

    try {
      final snap = await colRef.get();
      final remoteMap = <int, WatchedSeries>{};
      for (final doc in snap.docs) {
        final data = doc.data();
        final item = WatchedSeries.fromJson({
          ...data,
          'seriesId': data['seriesId'] ?? int.tryParse(doc.id) ?? 0,
        });
        if (item.seriesId > 0) {
          remoteMap[item.seriesId] = item;
        }
      }

      for (final entry in localBackup.entries) {
        final remote = remoteMap[entry.key];
        final local = entry.value;
        if (remote == null) {
          await colRef.doc('${entry.key}').set(local.toJson());
        } else {
          final mergedKeys = {...remote.watchedKeys, ...local.watchedKeys};
          final mergedCounts = remote.seasonEpisodeCounts.isNotEmpty
              ? remote.seasonEpisodeCounts
              : local.seasonEpisodeCounts;
          final mergedManualStatus = remote.manualStatus ?? local.manualStatus;
          final mergedTmdbStatus = remote.tmdbStatus ?? local.tmdbStatus;
          final mergedNextEpisode =
              remote.nextEpisodeToAir ?? local.nextEpisodeToAir;
          final mergedProviders =
              remote.watchProvidersPl ?? local.watchProvidersPl;
          final mergedProvidersUpdatedAt =
              remote.providersUpdatedAt ?? local.providersUpdatedAt;

          final needsUpdate = mergedKeys.length > remote.watchedKeys.length ||
              (remote.seasonEpisodeCounts.isEmpty && mergedCounts.isNotEmpty) ||
              (remote.manualStatus == null && mergedManualStatus != null) ||
              (remote.tmdbStatus == null && mergedTmdbStatus != null) ||
              (remote.nextEpisodeToAir == null &&
                  mergedNextEpisode != null) ||
              (remote.watchProvidersPl == null && mergedProviders != null) ||
              (remote.providersUpdatedAt == null &&
                  mergedProvidersUpdatedAt != null);

          if (needsUpdate) {
            final merged = remote.copyWith(
              watchedKeys: mergedKeys,
              seasonEpisodeCounts: mergedCounts,
              manualStatus: mergedManualStatus,
              tmdbStatus: mergedTmdbStatus,
              nextEpisodeToAir: mergedNextEpisode,
              watchProvidersPl: mergedProviders,
              providersUpdatedAt: mergedProvidersUpdatedAt,
            );
            await colRef.doc('${entry.key}').set(merged.toJson());
          }
        }
      }
    } catch (e) {
      debugPrint('Błąd wstępnej synchronizacji Firestore: $e');
    }

    _subscribeFirestore(uid);
  }

  void _subscribeFirestore(String uid) {
    _firestoreSub?.cancel();
    _firestoreSub = _db
        .collection('users')
        .doc(uid)
        .collection('watched')
        .snapshots()
        .listen(
      (snapshot) {
        _items.clear();
        for (final doc in snapshot.docs) {
          final data = doc.data();
          final item = WatchedSeries.fromJson({
            ...data,
            'seriesId': data['seriesId'] ?? int.tryParse(doc.id) ?? 0,
          });
          if (item.seriesId > 0) {
            _items[item.seriesId] = item;
          }
        }
        _saveLocal();
        notifyListeners();
      },
      onError: (Object error) {
        debugPrint('Błąd nasłuchu Firestore: $error');
      },
    );
  }

  Future<void> _loadLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw) as List<dynamic>;
      _items.clear();
      for (final entry in decoded) {
        final item = WatchedSeries.fromJson(
          Map<String, dynamic>.from(entry as Map),
        );
        _items[item.seriesId] = item;
      }
    }
  }

  Future<void> _saveLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_items.values.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
  }

  Future<void> _syncSeries(int seriesId) async {
    await _saveLocal();
    notifyListeners();

    final user = currentUser;
    if (user == null) return;

    final ref = _db
        .collection('users')
        .doc(user.uid)
        .collection('watched')
        .doc('$seriesId');

    try {
      final item = _items[seriesId];
      if (item == null) {
        await ref.delete();
      } else {
        await ref.set(item.toJson());
      }
    } catch (e) {
      debugPrint('Błąd zapisu do Firestore: $e');
    }
  }

  Future<void> addToList(
    TvSeries series, {
    SeriesStatus? status,
    WatchProvidersPl? watchProvidersPl,
  }) async {
    final existing = _items[series.id];
    final counts = series.seasonEpisodeCounts.isNotEmpty
        ? series.seasonEpisodeCounts
        : (existing?.seasonEpisodeCounts ?? const {});
    final nowIso = DateTime.now().toUtc().toIso8601String();

    _items[series.id] = WatchedSeries(
      seriesId: series.id,
      title: series.title,
      posterPath: series.posterPath ?? existing?.posterPath,
      totalEpisodes: series.totalEpisodes > 0
          ? series.totalEpisodes
          : (existing?.totalEpisodes ?? 0),
      watchedKeys: existing?.watchedKeys ?? const {},
      seasonEpisodeCounts: counts,
      manualStatus: status ?? existing?.manualStatus,
      tmdbStatus: series.status ?? existing?.tmdbStatus,
      nextEpisodeToAir: series.nextEpisodeToAir ?? existing?.nextEpisodeToAir,
      watchProvidersPl: watchProvidersPl ?? existing?.watchProvidersPl,
      notificationsEnabled: existing?.notificationsEnabled ?? true,
      providersUpdatedAt:
          watchProvidersPl != null ? nowIso : existing?.providersUpdatedAt,
    );
    await _syncSeries(series.id);
  }

  Future<void> removeFromList(int seriesId) async {
    if (!_items.containsKey(seriesId)) return;
    _items.remove(seriesId);
    await _syncSeries(seriesId);
  }

  Future<void> setSeriesStatus(int seriesId, SeriesStatus? status) async {
    final existing = _items[seriesId];
    if (existing == null) return;
    _items[seriesId] = status == null
        ? existing.copyWith(clearManualStatus: true)
        : existing.copyWith(manualStatus: status);
    await _syncSeries(seriesId);
  }

  Future<void> setSeriesNotificationsEnabled(
    int seriesId,
    bool enabled,
  ) async {
    final existing = _items[seriesId];
    if (existing == null) return;
    _items[seriesId] = existing.copyWith(notificationsEnabled: enabled);
    await _syncSeries(seriesId);
  }

  Future<void> updateSeriesMetadata(
    int seriesId, {
    TvSeries? details,
    WatchProvidersPl? watchProvidersPl,
  }) async {
    final existing = _items[seriesId];
    if (existing == null) return;
    if (details == null && watchProvidersPl == null) return;

    final nowIso = DateTime.now().toUtc().toIso8601String();
    _items[seriesId] = existing.copyWith(
      title: details?.title ?? existing.title,
      posterPath: details?.posterPath ?? existing.posterPath,
      totalEpisodes: details != null && details.totalEpisodes > 0
          ? details.totalEpisodes
          : existing.totalEpisodes,
      seasonEpisodeCounts:
          details != null && details.seasonEpisodeCounts.isNotEmpty
              ? details.seasonEpisodeCounts
              : existing.seasonEpisodeCounts,
      tmdbStatus: details?.status ?? existing.tmdbStatus,
      nextEpisodeToAir: details?.nextEpisodeToAir,
      clearNextEpisodeToAir: details != null && details.nextEpisodeToAir == null,
      watchProvidersPl: watchProvidersPl ?? existing.watchProvidersPl,
      providersUpdatedAt:
          watchProvidersPl != null ? nowIso : existing.providersUpdatedAt,
    );
    await _syncSeries(seriesId);
  }

  Future<void> refreshSeriesFromTmdb(int seriesId, TmdbService tmdb) async {
    if (!_items.containsKey(seriesId)) return;

    TvSeries? details;
    WatchProvidersPl? providers;

    try {
      details = await tmdb.getSeriesDetails(seriesId);
    } catch (e) {
      debugPrint('Błąd odświeżania szczegółów serialu $seriesId: $e');
    }

    try {
      providers = await tmdb.getWatchProvidersPl(seriesId);
    } catch (e) {
      debugPrint('Błąd odświeżania platform VOD dla serialu $seriesId: $e');
    }

    if (details != null || providers != null) {
      await updateSeriesMetadata(
        seriesId,
        details: details,
        watchProvidersPl: providers,
      );
    }
  }

  Future<void> refreshAllMetadataFromTmdb(TmdbService tmdb) async {
    final ids = _items.keys.toList();
    for (final seriesId in ids) {
      try {
        await refreshSeriesFromTmdb(seriesId, tmdb);
      } catch (e) {
        debugPrint('Błąd odświeżania metadanych serialu $seriesId: $e');
      }
    }
  }

  Future<void> toggleEpisode(TvSeries series, Episode episode) async {
    final existing = _items[series.id];
    final keys = Set<String>.from(existing?.watchedKeys ?? const {});
    if (keys.contains(episode.key)) {
      keys.remove(episode.key);
    } else {
      keys.add(episode.key);
    }

    final counts = series.seasonEpisodeCounts.isNotEmpty
        ? series.seasonEpisodeCounts
        : (existing?.seasonEpisodeCounts ?? const {});
    _items[series.id] = WatchedSeries(
      seriesId: series.id,
      title: series.title,
      posterPath: series.posterPath ?? existing?.posterPath,
      totalEpisodes: series.totalEpisodes > 0
          ? series.totalEpisodes
          : (existing?.totalEpisodes ?? keys.length),
      watchedKeys: keys,
      seasonEpisodeCounts: counts,
      manualStatus: existing?.manualStatus,
      tmdbStatus: series.status ?? existing?.tmdbStatus,
      nextEpisodeToAir: series.nextEpisodeToAir ?? existing?.nextEpisodeToAir,
      watchProvidersPl: existing?.watchProvidersPl,
      notificationsEnabled: existing?.notificationsEnabled ?? true,
      providersUpdatedAt: existing?.providersUpdatedAt,
    );
    await _syncSeries(series.id);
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

    final counts = series.seasonEpisodeCounts.isNotEmpty
        ? series.seasonEpisodeCounts
        : (existing?.seasonEpisodeCounts ?? const {});
    _items[series.id] = WatchedSeries(
      seriesId: series.id,
      title: series.title,
      posterPath: series.posterPath ?? existing?.posterPath,
      totalEpisodes: series.totalEpisodes > 0
          ? series.totalEpisodes
          : (existing?.totalEpisodes ?? keys.length),
      watchedKeys: keys,
      seasonEpisodeCounts: counts,
      manualStatus: existing?.manualStatus,
      tmdbStatus: series.status ?? existing?.tmdbStatus,
      nextEpisodeToAir: series.nextEpisodeToAir ?? existing?.nextEpisodeToAir,
      watchProvidersPl: existing?.watchProvidersPl,
      notificationsEnabled: existing?.notificationsEnabled ?? true,
      providersUpdatedAt: existing?.providersUpdatedAt,
    );
    await _syncSeries(series.id);
  }

  /// Szybko oznacza kolejny nieobejrzany odcinek dla serialu z „Mojej listy”.
  /// Zwraca kod oznaczonego odcinka (np. `S01E04`) lub `null`, jeśli wszystkie są obejrzane.
  Future<String?> markNextEpisodeWatched(
    int seriesId,
    TmdbService tmdb,
  ) async {
    var item = _items[seriesId];
    if (item == null) return null;

    if (item.seasonEpisodeCounts.isEmpty) {
      final details = await tmdb.getSeriesDetails(seriesId);
      final counts = details.seasonEpisodeCounts;
      item = item.copyWith(
        title: details.title,
        posterPath: details.posterPath ?? item.posterPath,
        totalEpisodes: details.totalEpisodes > 0
            ? details.totalEpisodes
            : item.totalEpisodes,
        seasonEpisodeCounts: counts,
        tmdbStatus: details.status ?? item.tmdbStatus,
        nextEpisodeToAir: details.nextEpisodeToAir,
        clearNextEpisodeToAir: details.nextEpisodeToAir == null,
      );
      _items[seriesId] = item;
    }

    final next = item.nextUnwatched;
    if (next == null) {
      await _syncSeries(seriesId);
      return null;
    }

    final updatedKeys = Set<String>.from(item.watchedKeys)
      ..add('${next.season}_${next.episode}');
    _items[seriesId] = item.copyWith(watchedKeys: updatedKeys);
    await _syncSeries(seriesId);
    return Episode.formatCode(next.season, next.episode);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _firestoreSub?.cancel();
    super.dispose();
  }
}
