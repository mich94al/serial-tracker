import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../firebase_options.dart';
import '../models/series.dart';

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
          _subscribeFirestore(user.uid);
        }
        notifyListeners();
      });
    }
    _loaded = true;
    notifyListeners();
  }

  void _subscribeFirestore(String uid) {
    _firestoreSub = _db
        .collection('users')
        .doc(uid)
        .collection('watched')
        .snapshots()
        .listen((snapshot) {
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
    });
  }

  Future<void> _loadLocal() async {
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
  }

  Future<void> _saveLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(_items.values.map((e) => e.toJson()).toList());
    await prefs.setString(_storageKey, encoded);
  }

  Future<void> _syncSeries(int seriesId) async {
    await _saveLocal();
    final user = currentUser;
    if (user == null) {
      notifyListeners();
      return;
    }

    final ref = _db
        .collection('users')
        .doc(user.uid)
        .collection('watched')
        .doc('$seriesId');

    final item = _items[seriesId];
    if (item == null) {
      await ref.delete();
    } else {
      await ref.set(item.toJson());
    }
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
    await _syncSeries(series.id);
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _firestoreSub?.cancel();
    super.dispose();
  }
}
