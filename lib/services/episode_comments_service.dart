import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../firebase_options.dart';
import '../models/series.dart';

/// Serwis komentarzy do pojedynczych odcinków oparty o kolekcję Firestore `episode_comments`.
/// Gdy Firebase nie jest zainicjalizowany (np. w testach lub trybie lokalnym),
/// korzysta z lekkiego magazynu w pamięci.
class EpisodeCommentsService {
  static const String collectionName = 'episode_comments';
  static const int maxCommentLength = 1000;

  final bool useMemoryStore;
  final String? overrideUserId;
  final String? overrideUserName;

  final Map<String, List<EpisodeComment>> _memoryByEpisode = {};
  final StreamController<String> _memoryUpdates =
      StreamController<String>.broadcast();
  int _memoryIdCounter = 0;

  EpisodeCommentsService({
    this.useMemoryStore = false,
    this.overrideUserId,
    this.overrideUserName,
    List<EpisodeComment> initialMemoryComments = const [],
  }) {
    for (final comment in initialMemoryComments) {
      _memoryByEpisode.putIfAbsent(comment.episodeKey, () => []).add(comment);
    }
  }

  bool get _isFirestoreAvailable =>
      !useMemoryStore && Firebase.apps.isNotEmpty;

  String? get currentUserId {
    if (overrideUserId != null) return overrideUserId;
    if (!_isFirestoreAvailable) return null;
    return FirebaseAuth.instance.currentUser?.uid;
  }

  String? get currentUserName {
    if (overrideUserName != null) return overrideUserName;
    if (!_isFirestoreAvailable) return null;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    final display = user.displayName?.trim();
    if (display != null && display.isNotEmpty) return display;
    final email = user.email?.trim();
    if (email != null && email.isNotEmpty) {
      return email.split('@').first;
    }
    return 'Użytkownik';
  }

  String? get currentUserPhotoUrl {
    if (!_isFirestoreAvailable) return null;
    return FirebaseAuth.instance.currentUser?.photoURL;
  }

  bool get canPost => currentUserId != null;

  FirebaseFirestore get _db => FirebaseFirestore.instanceFor(
        app: Firebase.app(),
        databaseId: DefaultFirebaseOptions.firestoreDatabaseId,
      );

  Stream<List<EpisodeComment>> watchComments({
    required int seriesId,
    required int seasonNumber,
    required int episodeNumber,
  }) {
    final episodeKey = EpisodeComment.buildEpisodeKey(
      seriesId,
      seasonNumber,
      episodeNumber,
    );

    if (!_isFirestoreAvailable) {
      return _watchMemoryComments(episodeKey);
    }

    if (currentUserId == null) {
      return Stream<List<EpisodeComment>>.value(const []);
    }

    return _db
        .collection(collectionName)
        .where('episodeKey', isEqualTo: episodeKey)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => EpisodeComment.fromJson(doc.id, doc.data()))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  Stream<List<EpisodeComment>> _watchMemoryComments(String episodeKey) async* {
    List<EpisodeComment> currentList() {
      final list = List<EpisodeComment>.from(
        _memoryByEpisode[episodeKey] ?? const [],
      )..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    }

    yield currentList();
    await for (final updatedKey in _memoryUpdates.stream) {
      if (updatedKey == episodeKey || updatedKey == '*') {
        yield currentList();
      }
    }
  }

  Future<EpisodeComment> addComment({
    required int seriesId,
    required int seasonNumber,
    required int episodeNumber,
    required String text,
    bool isSpoiler = false,
  }) async {
    final uid = currentUserId;
    if (uid == null || uid.isEmpty) {
      throw StateError('Zaloguj się przez Google, aby dodać komentarz.');
    }

    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Komentarz nie może być pusty.');
    }
    if (trimmed.length > maxCommentLength) {
      throw ArgumentError(
        'Komentarz może mieć maksymalnie $maxCommentLength znaków.',
      );
    }

    final episodeKey = EpisodeComment.buildEpisodeKey(
      seriesId,
      seasonNumber,
      episodeNumber,
    );
    final authorName = (currentUserName ?? 'Użytkownik').trim();
    final safeAuthorName =
        authorName.length > 80 ? authorName.substring(0, 80) : authorName;
    final now = DateTime.now().toUtc();

    final payload = EpisodeComment(
      id: '',
      episodeKey: episodeKey,
      seriesId: seriesId,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      authorUid: uid,
      authorName: safeAuthorName.isEmpty ? 'Użytkownik' : safeAuthorName,
      authorPhotoUrl: currentUserPhotoUrl,
      text: trimmed,
      isSpoiler: isSpoiler,
      createdAt: now,
    );

    if (!_isFirestoreAvailable) {
      final id = 'mem_${++_memoryIdCounter}';
      final created = EpisodeComment(
        id: id,
        episodeKey: payload.episodeKey,
        seriesId: payload.seriesId,
        seasonNumber: payload.seasonNumber,
        episodeNumber: payload.episodeNumber,
        authorUid: payload.authorUid,
        authorName: payload.authorName,
        authorPhotoUrl: payload.authorPhotoUrl,
        text: payload.text,
        isSpoiler: payload.isSpoiler,
        createdAt: payload.createdAt,
      );
      _memoryByEpisode.putIfAbsent(episodeKey, () => []).add(created);
      _memoryUpdates.add(episodeKey);
      return created;
    }

    final docRef = await _db.collection(collectionName).add(payload.toJson());
    return EpisodeComment(
      id: docRef.id,
      episodeKey: payload.episodeKey,
      seriesId: payload.seriesId,
      seasonNumber: payload.seasonNumber,
      episodeNumber: payload.episodeNumber,
      authorUid: payload.authorUid,
      authorName: payload.authorName,
      authorPhotoUrl: payload.authorPhotoUrl,
      text: payload.text,
      isSpoiler: payload.isSpoiler,
      createdAt: payload.createdAt,
    );
  }

  Future<void> deleteComment(EpisodeComment comment) async {
    final uid = currentUserId;
    if (uid == null || uid != comment.authorUid) {
      throw StateError('Możesz usuwać wyłącznie własne komentarze.');
    }

    if (!_isFirestoreAvailable) {
      _memoryByEpisode[comment.episodeKey]
          ?.removeWhere((c) => c.id == comment.id);
      _memoryUpdates.add(comment.episodeKey);
      return;
    }

    await _db.collection(collectionName).doc(comment.id).delete();
  }

  void dispose() {
    _memoryUpdates.close();
  }
}
