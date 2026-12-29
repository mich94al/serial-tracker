import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../firebase_options.dart';
import '../models/series.dart';
import 'tmdb_cache.dart';
import 'tmdb_service.dart';

/// Przechowuje postęp oglądania seriali (`users/{uid}/watched/{seriesId}`)
/// oraz filmów (`users/{uid}/movies/{movieId}`) w Cloud Firestore
/// i lokalnie (SharedPreferences) z pełnym wsparciem trybu offline.
class WatchStorage extends ChangeNotifier {
  static const String _storageKey = 'watched_series_v1';
  static const String _moviesStorageKey = 'watched_movies_v1';

  final Map<int, WatchedSeries> _items = {};
  final Map<int, WatchedMovie> _movies = {};
  bool _loaded = false;
  bool _firestorePersistenceConfigured = false;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _firestoreSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _moviesFirestoreSub;

  bool get isLoaded => _loaded;
  bool get isFirebaseReady => Firebase.apps.isNotEmpty;
  User? get currentUser =>
      isFirebaseReady ? FirebaseAuth.instance.currentUser : null;

  FirebaseFirestore get _db {
    final instance = FirebaseFirestore.instanceFor(
      app: Firebase.app(),
      databaseId: DefaultFirebaseOptions.firestoreDatabaseId,
    );
    if (!_firestorePersistenceConfigured) {
      _firestorePersistenceConfigured = true;
      try {
        instance.settings = const Settings(persistenceEnabled: true);
      } catch (_) {
        // Ustawienia Firestore mogą być już zablokowane po pierwszym użyciu.
      }
    }
    return instance;
  }

  List<WatchedSeries> get allSeries =>
      _items.values.toList()..sort((a, b) => a.title.compareTo(b.title));

  List<WatchedMovie> get allMovies =>
      _movies.values.toList()..sort((a, b) => a.title.compareTo(b.title));

  WatchedSeries? getSeries(int seriesId) => _items[seriesId];
  WatchedMovie? getMovie(int movieId) => _movies[movieId];

  /// Łączny czas oglądania seriali (w minutach).
  int get totalSeriesWatchedMinutes => _items.values.fold<int>(
        0,
        (total, item) => total + item.totalWatchedMinutes,
      );

  /// Łączny czas oglądania filmów (w minutach).
  int get totalMoviesWatchedMinutes => _movies.values.fold<int>(
        0,
        (total, movie) => total + movie.totalWatchedMinutes,
      );

  /// Łączny czas oglądania seriali i filmów (w minutach).
  int get totalWatchedMinutes =>
      totalSeriesWatchedMinutes + totalMoviesWatchedMinutes;

  /// Łączna liczba obejrzanych odcinków we wszystkich serialach.
  int get totalWatchedEpisodes => _items.values.fold<int>(
        0,
        (total, item) => total + item.watchedKeys.length,
      );

  /// Liczba seriali ze statusem Ukończone.
  int get completedSeriesCount => _items.values
      .where((item) => item.effectiveStatus == SeriesStatus.completed)
      .length;

  /// Liczba obejrzanych filmów.
  int get watchedMoviesCount =>
      _movies.values.where((movie) => movie.isWatched).length;

  /// Średnia własna ocena użytkownika ze wszystkich ocenionych seriali i filmów.
  double? get averageUserRating {
    final rated = <int>[
      ..._items.values.map((e) => e.userRating).whereType<int>(),
      ..._movies.values.map((e) => e.userRating).whereType<int>(),
    ];
    if (rated.isEmpty) return null;
    final sum = rated.fold<int>(0, (a, b) => a + b);
    return sum / rated.length;
  }

  /// Ranking seriali od najdłużej oglądanych (tylko te z czasem > 0 min).
  List<WatchedSeries> get seriesByWatchTimeDesc {
    final list = _items.values
        .where((item) => item.totalWatchedMinutes > 0)
        .toList();
    list.sort((a, b) {
      final byTime = b.totalWatchedMinutes.compareTo(a.totalWatchedMinutes);
      if (byTime != 0) return byTime;
      return a.title.compareTo(b.title);
    });
    return list;
  }

  /// Ranking obejrzanych filmów od najdłuższych.
  List<WatchedMovie> get moviesByWatchTimeDesc {
    final list = _movies.values
        .where((movie) => movie.totalWatchedMinutes > 0)
        .toList();
    list.sort((a, b) {
      final byTime = b.totalWatchedMinutes.compareTo(a.totalWatchedMinutes);
      if (byTime != 0) return byTime;
      return a.title.compareTo(b.title);
    });
    return list;
  }

  Future<void> load() async {
    await _loadLocal();
    if (isFirebaseReady) {
      _authSub?.cancel();
      _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
        _firestoreSub?.cancel();
        _moviesFirestoreSub?.cancel();
        if (user != null) {
          _mergeLocalAndSubscribe(user.uid);
        }
        notifyListeners();
      });
    }
    _loaded = true;
    notifyListeners();
  }

  /// Łączy lokalnie zapisane postępy seriali i filmów z chmurą przy pierwszym logowaniu.
  Future<void> _mergeLocalAndSubscribe(String uid) async {
    await _mergeSeries(uid);
    await _mergeMovies(uid);
    _subscribeFirestore(uid);
    _subscribeMoviesFirestore(uid);
  }

  Future<void> _mergeSeries(String uid) async {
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
          final mergedUserRating = remote.userRating ?? local.userRating;
          final mergedEpisodeRatings = <String, int>{
            ...local.episodeRatings,
            ...remote.episodeRatings,
          };
          final mergedAvgRuntime =
              remote.averageEpisodeRuntime ?? local.averageEpisodeRuntime;
          final mergedEpisodeRuntimes = <String, int>{
            ...local.episodeRuntimes,
            ...remote.episodeRuntimes,
          };

          final needsUpdate = mergedKeys.length > remote.watchedKeys.length ||
              (remote.seasonEpisodeCounts.isEmpty && mergedCounts.isNotEmpty) ||
              (remote.manualStatus == null && mergedManualStatus != null) ||
              (remote.tmdbStatus == null && mergedTmdbStatus != null) ||
              (remote.nextEpisodeToAir == null &&
                  mergedNextEpisode != null) ||
              (remote.watchProvidersPl == null && mergedProviders != null) ||
              (remote.providersUpdatedAt == null &&
                  mergedProvidersUpdatedAt != null) ||
              (remote.userRating == null && mergedUserRating != null) ||
              mergedEpisodeRatings.length > remote.episodeRatings.length ||
              (remote.averageEpisodeRuntime == null &&
                  mergedAvgRuntime != null) ||
              mergedEpisodeRuntimes.length > remote.episodeRuntimes.length;

          if (needsUpdate) {
            final merged = remote.copyWith(
              watchedKeys: mergedKeys,
              seasonEpisodeCounts: mergedCounts,
              manualStatus: mergedManualStatus,
              tmdbStatus: mergedTmdbStatus,
              nextEpisodeToAir: mergedNextEpisode,
              watchProvidersPl: mergedProviders,
              providersUpdatedAt: mergedProvidersUpdatedAt,
              userRating: mergedUserRating,
              episodeRatings: mergedEpisodeRatings,
              averageEpisodeRuntime: mergedAvgRuntime,
              episodeRuntimes: mergedEpisodeRuntimes,
              updatedAt: remote.updatedAt ?? local.updatedAt,
            );
            await colRef.doc('${entry.key}').set(merged.toJson());
          }
        }
      }
    } catch (e) {
      debugPrint('Błąd wstępnej synchronizacji seriali Firestore: $e');
    }
  }

  Future<void> _mergeMovies(String uid) async {
    final localBackup = Map<int, WatchedMovie>.from(_movies);
    final colRef = _db.collection('users').doc(uid).collection('movies');

    try {
      final snap = await colRef.get();
      final remoteMap = <int, WatchedMovie>{};
      for (final doc in snap.docs) {
        final data = doc.data();
        final movie = WatchedMovie.fromJson({
          ...data,
          'movieId': data['movieId'] ?? int.tryParse(doc.id) ?? 0,
        });
        if (movie.movieId > 0) {
          remoteMap[movie.movieId] = movie;
        }
      }

      for (final entry in localBackup.entries) {
        final remote = remoteMap[entry.key];
        final local = entry.value;
        if (remote == null) {
          await colRef.doc('${entry.key}').set(local.toJson());
        } else {
          final mergedStatus =
              (remote.isWatched || local.isWatched)
                  ? MovieStatus.watched
                  : MovieStatus.planToWatch;
          final mergedRating = remote.userRating ?? local.userRating;
          final mergedRuntime = remote.runtime ?? local.runtime;
          final mergedProviders =
              remote.watchProvidersPl ?? local.watchProvidersPl;

          final needsUpdate = mergedStatus != remote.status ||
              (remote.userRating == null && mergedRating != null) ||
              (remote.runtime == null && mergedRuntime != null) ||
              (remote.watchProvidersPl == null && mergedProviders != null);

          if (needsUpdate) {
            final merged = remote.copyWith(
              status: mergedStatus,
              userRating: mergedRating,
              runtime: mergedRuntime,
              watchProvidersPl: mergedProviders,
              updatedAt: remote.updatedAt ?? local.updatedAt,
            );
            await colRef.doc('${entry.key}').set(merged.toJson());
          }
        }
      }
    } catch (e) {
      debugPrint('Błąd wstępnej synchronizacji filmów Firestore: $e');
    }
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
        debugPrint('Błąd nasłuchu seriali Firestore: $error');
      },
    );
  }

  void _subscribeMoviesFirestore(String uid) {
    _moviesFirestoreSub?.cancel();
    _moviesFirestoreSub = _db
        .collection('users')
        .doc(uid)
        .collection('movies')
        .snapshots()
        .listen(
      (snapshot) {
        _movies.clear();
        for (final doc in snapshot.docs) {
          final data = doc.data();
          final movie = WatchedMovie.fromJson({
            ...data,
            'movieId': data['movieId'] ?? int.tryParse(doc.id) ?? 0,
          });
          if (movie.movieId > 0) {
            _movies[movie.movieId] = movie;
          }
        }
        _saveLocalMovies();
        notifyListeners();
      },
      onError: (Object error) {
        debugPrint('Błąd nasłuchu filmów Firestore: $error');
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

    final rawMovies = prefs.getString(_moviesStorageKey);
    if (rawMovies != null && rawMovies.isNotEmpty) {
      final decodedMovies = jsonDecode(rawMovies) as List<dynamic>;
      _movies.clear();
      for (final entry in decodedMovies) {
        final movie = WatchedMovie.fromJson(
          Map<String, dynamic>.from(entry as Map),
        );
        _movies[movie.movieId] = movie;
      }
    }
  }

  Future<void> _safeSetLocalString(String key, String value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      try {
        await prefs.setString(key, value);
      } catch (_) {
        // W przypadku QuotaExceededError (np. zapełnione localStorage na Web/iOS)
        // najpierw wyczyść ewentualny stary cache TMDB i spróbuj ponownie.
        await TmdbCache.clearPersistentCache();
        await prefs.setString(key, value);
      }
    } catch (e) {
      debugPrint('Błąd zapisu lokalnego ($key): $e');
    }
  }

  Future<void> _saveLocal() async {
    final encoded = jsonEncode(_items.values.map((e) => e.toJson()).toList());
    await _safeSetLocalString(_storageKey, encoded);
  }

  Future<void> _saveLocalMovies() async {
    final encoded = jsonEncode(_movies.values.map((e) => e.toJson()).toList());
    await _safeSetLocalString(_moviesStorageKey, encoded);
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
      debugPrint('Błąd zapisu serialu do Firestore: $e');
    }
  }

  Future<void> _syncMovie(int movieId) async {
    await _saveLocalMovies();
    notifyListeners();

    final user = currentUser;
    if (user == null) return;

    final ref = _db
        .collection('users')
        .doc(user.uid)
        .collection('movies')
        .doc('$movieId');

    try {
      final movie = _movies[movieId];
      if (movie == null) {
        await ref.delete();
      } else {
        await ref.set(movie.toJson());
      }
    } catch (e) {
      debugPrint('Błąd zapisu filmu do Firestore: $e');
    }
  }

  String _nowIso() => DateTime.now().toUtc().toIso8601String();

  WatchedSeries _buildUpdatedItem(
    TvSeries series, {
    WatchedSeries? existing,
    Set<String>? watchedKeys,
    SeriesStatus? manualStatus,
    bool clearManualStatus = false,
    WatchProvidersPl? watchProvidersPl,
    String? providersUpdatedAt,
    int? userRating,
    bool clearUserRating = false,
    Map<String, int>? episodeRatings,
    Map<String, int>? episodeRuntimes,
    bool touchUpdatedAt = true,
  }) {
    final counts = series.seasonEpisodeCounts.isNotEmpty
        ? series.seasonEpisodeCounts
        : (existing?.seasonEpisodeCounts ?? const {});
    final keys = watchedKeys ?? existing?.watchedKeys ?? const {};

    return WatchedSeries(
      seriesId: series.id,
      title: series.title,
      posterPath: series.posterPath ?? existing?.posterPath,
      totalEpisodes: series.totalEpisodes > 0
          ? series.totalEpisodes
          : (existing?.totalEpisodes ?? keys.length),
      watchedKeys: keys,
      seasonEpisodeCounts: counts,
      manualStatus:
          clearManualStatus ? null : (manualStatus ?? existing?.manualStatus),
      tmdbStatus: series.status ?? existing?.tmdbStatus,
      nextEpisodeToAir: series.nextEpisodeToAir ?? existing?.nextEpisodeToAir,
      watchProvidersPl: watchProvidersPl ?? existing?.watchProvidersPl,
      notificationsEnabled: existing?.notificationsEnabled ?? true,
      providersUpdatedAt: providersUpdatedAt ?? existing?.providersUpdatedAt,
      userRating:
          clearUserRating ? null : (userRating ?? existing?.userRating),
      episodeRatings: episodeRatings ?? existing?.episodeRatings ?? const {},
      averageEpisodeRuntime:
          series.averageEpisodeRuntime ?? existing?.averageEpisodeRuntime,
      episodeRuntimes:
          episodeRuntimes ?? existing?.episodeRuntimes ?? const {},
      updatedAt: touchUpdatedAt ? _nowIso() : existing?.updatedAt,
    );
  }

  // ===========================================================================
  // SERIALE
  // ===========================================================================

  Future<void> addToList(
    TvSeries series, {
    SeriesStatus? status,
    WatchProvidersPl? watchProvidersPl,
  }) async {
    final existing = _items[series.id];
    final nowIso = _nowIso();

    _items[series.id] = _buildUpdatedItem(
      series,
      existing: existing,
      manualStatus: status,
      watchProvidersPl: watchProvidersPl,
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
        ? existing.copyWith(clearManualStatus: true, updatedAt: _nowIso())
        : existing.copyWith(manualStatus: status, updatedAt: _nowIso());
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

  Future<void> setSeriesRating(
    TvSeries series,
    int? rating, {
    WatchProvidersPl? watchProvidersPl,
  }) async {
    if (rating != null && (rating < 1 || rating > 10)) {
      throw ArgumentError.value(rating, 'rating', 'Ocena musi być w skali 1–10');
    }
    final existing = _items[series.id];
    final nowIso = _nowIso();
    _items[series.id] = _buildUpdatedItem(
      series,
      existing: existing,
      watchProvidersPl: watchProvidersPl,
      providersUpdatedAt:
          watchProvidersPl != null ? nowIso : existing?.providersUpdatedAt,
      userRating: rating,
      clearUserRating: rating == null,
    );
    await _syncSeries(series.id);
  }

  Future<void> setEpisodeRating(
    TvSeries series,
    Episode episode,
    int? rating,
  ) async {
    if (rating != null && (rating < 1 || rating > 10)) {
      throw ArgumentError.value(rating, 'rating', 'Ocena musi być w skali 1–10');
    }
    final existing = _items[series.id];
    final ratings = Map<String, int>.from(existing?.episodeRatings ?? const {});
    if (rating == null) {
      ratings.remove(episode.key);
    } else {
      ratings[episode.key] = rating;
    }

    final runtimes =
        Map<String, int>.from(existing?.episodeRuntimes ?? const {});
    if (episode.runtime != null && episode.runtime! > 0) {
      runtimes[episode.key] = episode.runtime!;
    }

    _items[series.id] = _buildUpdatedItem(
      series,
      existing: existing,
      episodeRatings: ratings,
      episodeRuntimes: runtimes,
    );
    await _syncSeries(series.id);
  }

  Future<void> cacheEpisodeRuntimes(
    int seriesId,
    List<Episode> episodes,
  ) async {
    final existing = _items[seriesId];
    if (existing == null || episodes.isEmpty) return;

    final updated = Map<String, int>.from(existing.episodeRuntimes);
    var changed = false;
    for (final ep in episodes) {
      if (ep.runtime != null &&
          ep.runtime! > 0 &&
          updated[ep.key] != ep.runtime) {
        updated[ep.key] = ep.runtime!;
        changed = true;
      }
    }
    if (!changed) return;

    _items[seriesId] = existing.copyWith(episodeRuntimes: updated);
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

    final nowIso = _nowIso();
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
      averageEpisodeRuntime:
          details?.averageEpisodeRuntime ?? existing.averageEpisodeRuntime,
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
    final seriesIds = _items.keys.toList();
    for (final seriesId in seriesIds) {
      try {
        await refreshSeriesFromTmdb(seriesId, tmdb);
      } catch (e) {
        debugPrint('Błąd odświeżania metadanych serialu $seriesId: $e');
      }
    }
    final movieIds = _movies.keys.toList();
    for (final movieId in movieIds) {
      try {
        await refreshMovieFromTmdb(movieId, tmdb);
      } catch (e) {
        debugPrint('Błąd odświeżania metadanych filmu $movieId: $e');
      }
    }
  }

  Future<void> toggleEpisode(TvSeries series, Episode episode) async {
    final existing = _items[series.id];
    final keys = Set<String>.from(existing?.watchedKeys ?? const {});
    if (keys.contains(episode.key)) {
      keys.remove(episode.key);
    } else {
      if (episode.isUnaired()) return;
      keys.add(episode.key);
    }

    final runtimes =
        Map<String, int>.from(existing?.episodeRuntimes ?? const {});
    if (episode.runtime != null && episode.runtime! > 0) {
      runtimes[episode.key] = episode.runtime!;
    }

    _items[series.id] = _buildUpdatedItem(
      series,
      existing: existing,
      watchedKeys: keys,
      episodeRuntimes: runtimes,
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
    final runtimes =
        Map<String, int>.from(existing?.episodeRuntimes ?? const {});
    for (final ep in episodes) {
      if (watched) {
        if (ep.isUnaired()) continue;
        keys.add(ep.key);
      } else {
        keys.remove(ep.key);
      }
      if (ep.runtime != null && ep.runtime! > 0) {
        runtimes[ep.key] = ep.runtime!;
      }
    }

    _items[series.id] = _buildUpdatedItem(
      series,
      existing: existing,
      watchedKeys: keys,
      episodeRuntimes: runtimes,
    );
    await _syncSeries(series.id);
  }

  Set<String> computeKeysUpToEpisode(
    TvSeries series,
    int targetSeason,
    int targetEpisode,
  ) {
    final existing = _items[series.id];
    final counts = series.seasonEpisodeCounts.isNotEmpty
        ? series.seasonEpisodeCounts
        : (existing?.seasonEpisodeCounts ?? const <int, int>{});

    final result = <String>{};
    if (counts.isEmpty) {
      for (var ep = 1; ep <= targetEpisode; ep++) {
        result.add('${targetSeason}_$ep');
      }
      return result;
    }

    final sortedSeasons = counts.keys.toList()..sort();
    for (final s in sortedSeasons) {
      if (s < 1 || s > targetSeason) continue;
      final maxEp = s < targetSeason ? (counts[s] ?? 0) : targetEpisode;
      for (var ep = 1; ep <= maxEp; ep++) {
        result.add('${s}_$ep');
      }
    }
    if (!sortedSeasons.contains(targetSeason)) {
      for (var ep = 1; ep <= targetEpisode; ep++) {
        result.add('${targetSeason}_$ep');
      }
    }
    return result;
  }

  Future<int> markUpToEpisode(
    TvSeries series,
    int targetSeason,
    int targetEpisode, {
    List<Episode> currentSeasonEpisodes = const [],
    WatchProvidersPl? watchProvidersPl,
  }) async {
    final existing = _items[series.id];
    final keys = Set<String>.from(existing?.watchedKeys ?? const {});
    final beforeCount = keys.length;

    final toAdd = computeKeysUpToEpisode(series, targetSeason, targetEpisode);
    final unairedKeys = <String>{
      for (final ep in currentSeasonEpisodes)
        if (ep.isUnaired()) ep.key,
    };
    for (final key in toAdd) {
      if (unairedKeys.contains(key)) continue;
      final parts = key.split('_');
      if (parts.length == 2) {
        final s = int.tryParse(parts[0]);
        final e = int.tryParse(parts[1]);
        if (s != null &&
            e != null &&
            (existing?.isEpisodeUnairedByNextAir(s, e) ?? false)) {
          continue;
        }
      }
      keys.add(key);
    }

    final runtimes =
        Map<String, int>.from(existing?.episodeRuntimes ?? const {});
    for (final ep in currentSeasonEpisodes) {
      if (ep.runtime != null && ep.runtime! > 0) {
        runtimes[ep.key] = ep.runtime!;
      }
    }

    final nowIso = _nowIso();
    _items[series.id] = _buildUpdatedItem(
      series,
      existing: existing,
      watchedKeys: keys,
      watchProvidersPl: watchProvidersPl,
      providersUpdatedAt:
          watchProvidersPl != null ? nowIso : existing?.providersUpdatedAt,
      episodeRuntimes: runtimes,
    );
    await _syncSeries(series.id);
    return keys.length - beforeCount;
  }

  Future<void> unmarkEpisode(int seriesId, String episodeKey) async {
    final existing = _items[seriesId];
    if (existing == null || !existing.watchedKeys.contains(episodeKey)) return;

    final updatedKeys = Set<String>.from(existing.watchedKeys)
      ..remove(episodeKey);
    _items[seriesId] = existing.copyWith(
      watchedKeys: updatedKeys,
      updatedAt: _nowIso(),
    );
    await _syncSeries(seriesId);
  }

  Future<({String code, String key})?> markNextEpisodeWatchedWithKey(
    int seriesId,
    TmdbService tmdb, {
    DateTime? now,
  }) async {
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
        averageEpisodeRuntime:
            details.averageEpisodeRuntime ?? item.averageEpisodeRuntime,
      );
      _items[seriesId] = item;
    }

    final next = item.nextUnwatched;
    if (next == null) {
      await _syncSeries(seriesId);
      return null;
    }

    // 1. Szybka blokada na podstawie metadanych nextEpisodeToAir.
    if (item.isEpisodeUnairedByNextAir(next.season, next.episode, now: now)) {
      return null;
    }

    // 2. Dodatkowa weryfikacja daty emisji odcinka w TMDB (jeśli dostępny klucz).
    if (tmdb.hasApiKey) {
      try {
        final seasonEpisodes =
            await tmdb.getSeasonEpisodes(seriesId, next.season);
        for (final ep in seasonEpisodes) {
          if (ep.episodeNumber == next.episode && ep.isUnaired(now: now)) {
            return null;
          }
        }
      } catch (_) {
        // Offline fallback — polegamy na sprawdzeniu nextEpisodeToAir powyżej.
      }
    }

    final key = '${next.season}_${next.episode}';
    final updatedKeys = Set<String>.from(item.watchedKeys)..add(key);
    _items[seriesId] = item.copyWith(
      watchedKeys: updatedKeys,
      updatedAt: _nowIso(),
    );
    await _syncSeries(seriesId);
    return (code: Episode.formatCode(next.season, next.episode), key: key);
  }

  Future<String?> markNextEpisodeWatched(
    int seriesId,
    TmdbService tmdb,
  ) async {
    final result = await markNextEpisodeWatchedWithKey(seriesId, tmdb);
    return result?.code;
  }

  // ===========================================================================
  // FILMY
  // ===========================================================================

  Future<void> addMovieToList(
    Movie movie, {
    MovieStatus status = MovieStatus.planToWatch,
    WatchProvidersPl? watchProvidersPl,
  }) async {
    final existing = _movies[movie.id];
    final nowIso = _nowIso();

    _movies[movie.id] = WatchedMovie(
      movieId: movie.id,
      title: movie.title,
      posterPath: movie.posterPath ?? existing?.posterPath,
      releaseDate: movie.releaseDate ?? existing?.releaseDate,
      runtime: movie.runtime ?? existing?.runtime,
      status: status,
      userRating: existing?.userRating,
      watchProvidersPl: watchProvidersPl ?? existing?.watchProvidersPl,
      providersUpdatedAt:
          watchProvidersPl != null ? nowIso : existing?.providersUpdatedAt,
      updatedAt: nowIso,
    );
    await _syncMovie(movie.id);
  }

  Future<void> setMovieStatus(int movieId, MovieStatus status) async {
    final existing = _movies[movieId];
    if (existing == null) return;
    _movies[movieId] = existing.copyWith(
      status: status,
      updatedAt: _nowIso(),
    );
    await _syncMovie(movieId);
  }

  Future<void> setMovieRating(
    Movie movie,
    int? rating, {
    WatchProvidersPl? watchProvidersPl,
  }) async {
    if (rating != null && (rating < 1 || rating > 10)) {
      throw ArgumentError.value(rating, 'rating', 'Ocena musi być w skali 1–10');
    }
    final existing = _movies[movie.id];
    final nowIso = _nowIso();

    _movies[movie.id] = WatchedMovie(
      movieId: movie.id,
      title: movie.title,
      posterPath: movie.posterPath ?? existing?.posterPath,
      releaseDate: movie.releaseDate ?? existing?.releaseDate,
      runtime: movie.runtime ?? existing?.runtime,
      status: existing?.status ?? MovieStatus.watched,
      userRating: rating,
      watchProvidersPl: watchProvidersPl ?? existing?.watchProvidersPl,
      providersUpdatedAt:
          watchProvidersPl != null ? nowIso : existing?.providersUpdatedAt,
      updatedAt: nowIso,
    );
    await _syncMovie(movie.id);
  }

  Future<void> removeMovieFromList(int movieId) async {
    if (!_movies.containsKey(movieId)) return;
    _movies.remove(movieId);
    await _syncMovie(movieId);
  }

  Future<void> updateMovieMetadata(
    int movieId, {
    Movie? details,
    WatchProvidersPl? watchProvidersPl,
  }) async {
    final existing = _movies[movieId];
    if (existing == null) return;
    if (details == null && watchProvidersPl == null) return;

    final nowIso = _nowIso();
    _movies[movieId] = existing.copyWith(
      title: details?.title ?? existing.title,
      posterPath: details?.posterPath ?? existing.posterPath,
      releaseDate: details?.releaseDate ?? existing.releaseDate,
      runtime: details?.runtime ?? existing.runtime,
      watchProvidersPl: watchProvidersPl ?? existing.watchProvidersPl,
      providersUpdatedAt:
          watchProvidersPl != null ? nowIso : existing.providersUpdatedAt,
    );
    await _syncMovie(movieId);
  }

  Future<void> refreshMovieFromTmdb(int movieId, TmdbService tmdb) async {
    if (!_movies.containsKey(movieId)) return;

    Movie? details;
    WatchProvidersPl? providers;
    try {
      details = await tmdb.getMovieDetails(movieId);
    } catch (e) {
      debugPrint('Błąd odświeżania szczegółów filmu $movieId: $e');
    }
    try {
      providers = await tmdb.getMovieWatchProvidersPl(movieId);
    } catch (e) {
      debugPrint('Błąd odświeżania platform VOD filmu $movieId: $e');
    }

    if (details != null || providers != null) {
      await updateMovieMetadata(
        movieId,
        details: details,
        watchProvidersPl: providers,
      );
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _firestoreSub?.cancel();
    _moviesFirestoreSub?.cancel();
    super.dispose();
  }
}
