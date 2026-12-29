enum SeriesStatus {
  watching,
  planToWatch,
  completed,
  waitingForNewSeason,
  dropped;

  String get labelPl => switch (this) {
        SeriesStatus.watching => 'W trakcie',
        SeriesStatus.planToWatch => 'Do obejrzenia',
        SeriesStatus.completed => 'Ukończone',
        SeriesStatus.waitingForNewSeason => 'Czekam na nowy sezon',
        SeriesStatus.dropped => 'Porzucone',
      };

  String get sectionTitlePl => switch (this) {
        SeriesStatus.watching => 'Aktualnie oglądane',
        SeriesStatus.waitingForNewSeason => 'Czekam na nowy sezon',
        SeriesStatus.planToWatch => 'Do obejrzenia',
        SeriesStatus.completed => 'Ukończone',
        SeriesStatus.dropped => 'Porzucone',
      };

  String get storageKey => switch (this) {
        SeriesStatus.watching => 'watching',
        SeriesStatus.planToWatch => 'plan_to_watch',
        SeriesStatus.completed => 'completed',
        SeriesStatus.waitingForNewSeason => 'waiting_for_new_season',
        SeriesStatus.dropped => 'dropped',
      };

  static SeriesStatus? fromStorageKey(String? value) {
    if (value == null) return null;
    for (final status in SeriesStatus.values) {
      if (status.storageKey == value) return status;
    }
    return null;
  }
}

/// Formatuje czas oglądania w minutach na czytelny tekst po polsku.
/// Gdy [includeDays] jest `true` i czas >= 24 godz., wyświetla dni i godziny (np. „5 dni 11 godz.”).
String formatWatchDuration(int totalMinutes, {bool includeDays = false}) {
  if (totalMinutes <= 0) return '0 min';

  if (includeDays && totalMinutes >= 24 * 60) {
    final days = totalMinutes ~/ (24 * 60);
    final remHours = (totalMinutes % (24 * 60)) ~/ 60;
    final dayWord = days == 1 ? 'dzień' : 'dni';
    if (remHours == 0) {
      return '$days $dayWord';
    }
    return '$days $dayWord $remHours godz.';
  }

  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) {
    return '$minutes min';
  }
  if (minutes == 0) {
    return '$hours godz.';
  }
  return '$hours godz. $minutes min';
}

const List<String> _polishShortMonths = [
  'sty',
  'lut',
  'mar',
  'kwi',
  'maj',
  'cze',
  'lip',
  'sie',
  'wrz',
  'paź',
  'lis',
  'gru',
];

/// Formatuje datę premiery kolejnego odcinka na etykietę karty (np. „15 sty (za 3 dni)”, „Dzisiaj”, „Jutro”).
String? formatNextEpisodeAirLabel(NextEpisodeInfo info, {DateTime? now}) {
  final airDate = info.parsedAirDate;
  if (airDate == null) return null;

  final reference = now ?? DateTime.now();
  final today = DateTime(reference.year, reference.month, reference.day);
  final target = DateTime(airDate.year, airDate.month, airDate.day);
  final diffDays = target.difference(today).inDays;

  if (diffDays == 0) return 'Dzisiaj';
  if (diffDays == 1) return 'Jutro';

  final monthName = _polishShortMonths[target.month - 1];
  final datePart = target.year == today.year
      ? '${target.day} $monthName'
      : '${target.day} $monthName ${target.year}';

  if (diffDays > 1) {
    final dayWord = diffDays == 1 ? 'dzień' : 'dni';
    return '$datePart (za $diffDays $dayWord)';
  }
  return datePart;
}

class WatchProviderInfo {
  final int providerId;
  final String providerName;
  final String? logoPath;
  final int displayPriority;

  const WatchProviderInfo({
    required this.providerId,
    required this.providerName,
    this.logoPath,
    this.displayPriority = 0,
  });

  String? get logoUrl => logoPath != null && logoPath!.isNotEmpty
      ? 'https://image.tmdb.org/t/p/w185$logoPath'
      : null;

  Map<String, dynamic> toJson() => {
        'providerId': providerId,
        'providerName': providerName,
        'logoPath': logoPath,
        'displayPriority': displayPriority,
      };

  factory WatchProviderInfo.fromJson(Map<String, dynamic> json) {
    return WatchProviderInfo(
      providerId: (json['providerId'] as num?)?.toInt() ?? 0,
      providerName: (json['providerName'] ?? '') as String,
      logoPath: json['logoPath'] as String?,
      displayPriority: (json['displayPriority'] as num?)?.toInt() ?? 0,
    );
  }

  factory WatchProviderInfo.fromTmdbJson(Map<String, dynamic> json) {
    return WatchProviderInfo(
      providerId: (json['provider_id'] as num?)?.toInt() ?? 0,
      providerName: (json['provider_name'] ?? '') as String,
      logoPath: json['logo_path'] as String?,
      displayPriority: (json['display_priority'] as num?)?.toInt() ?? 0,
    );
  }
}

class WatchProvidersPl {
  final String? link;
  final List<WatchProviderInfo> flatrate;
  final List<WatchProviderInfo> rent;
  final List<WatchProviderInfo> buy;

  const WatchProvidersPl({
    this.link,
    this.flatrate = const [],
    this.rent = const [],
    this.buy = const [],
  });

  static const WatchProvidersPl empty = WatchProvidersPl();

  bool get hasAny => flatrate.isNotEmpty || rent.isNotEmpty || buy.isNotEmpty;

  List<WatchProviderInfo> get allUniqueProviders {
    final seen = <int>{};
    final result = <WatchProviderInfo>[];

    List<WatchProviderInfo> sorted(List<WatchProviderInfo> items) =>
        List<WatchProviderInfo>.from(items)
          ..sort((a, b) => a.displayPriority.compareTo(b.displayPriority));

    for (final category in [sorted(flatrate), sorted(rent), sorted(buy)]) {
      for (final provider in category) {
        if (seen.add(provider.providerId)) {
          result.add(provider);
        }
      }
    }
    return result;
  }

  bool hasProvider(int providerId) =>
      flatrate.any((p) => p.providerId == providerId) ||
      rent.any((p) => p.providerId == providerId) ||
      buy.any((p) => p.providerId == providerId);

  Map<String, dynamic> toJson() => {
        'link': link,
        'flatrate': flatrate.map((p) => p.toJson()).toList(),
        'rent': rent.map((p) => p.toJson()).toList(),
        'buy': buy.map((p) => p.toJson()).toList(),
      };

  static List<WatchProviderInfo> _parseProviderList(
    dynamic raw,
    WatchProviderInfo Function(Map<String, dynamic>) parser,
  ) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => parser(Map<String, dynamic>.from(e)))
        .toList();
  }

  factory WatchProvidersPl.fromJson(Map<String, dynamic> json) {
    return WatchProvidersPl(
      link: json['link'] as String?,
      flatrate: _parseProviderList(json['flatrate'], WatchProviderInfo.fromJson),
      rent: _parseProviderList(json['rent'], WatchProviderInfo.fromJson),
      buy: _parseProviderList(json['buy'], WatchProviderInfo.fromJson),
    );
  }

  factory WatchProvidersPl.fromTmdbJson(Map<String, dynamic> json) {
    return WatchProvidersPl(
      link: json['link'] as String?,
      flatrate:
          _parseProviderList(json['flatrate'], WatchProviderInfo.fromTmdbJson),
      rent: _parseProviderList(json['rent'], WatchProviderInfo.fromTmdbJson),
      buy: _parseProviderList(json['buy'], WatchProviderInfo.fromTmdbJson),
    );
  }
}

class NextEpisodeInfo {
  final int seasonNumber;
  final int episodeNumber;
  final String name;
  final String overview;
  final String? airDate;

  const NextEpisodeInfo({
    required this.seasonNumber,
    required this.episodeNumber,
    required this.name,
    this.overview = '',
    this.airDate,
  });

  String get code => Episode.formatCode(seasonNumber, episodeNumber);

  DateTime? get parsedAirDate =>
      airDate != null && airDate!.trim().isNotEmpty
          ? DateTime.tryParse(airDate!.trim())
          : null;

  Map<String, dynamic> toJson() => {
        'seasonNumber': seasonNumber,
        'episodeNumber': episodeNumber,
        'name': name,
        'overview': overview,
        'airDate': airDate,
      };

  factory NextEpisodeInfo.fromJson(Map<String, dynamic> json) {
    return NextEpisodeInfo(
      seasonNumber: (json['seasonNumber'] as num?)?.toInt() ?? 1,
      episodeNumber: (json['episodeNumber'] as num?)?.toInt() ?? 1,
      name: (json['name'] ?? '') as String,
      overview: (json['overview'] ?? '') as String,
      airDate: json['airDate'] as String?,
    );
  }

  factory NextEpisodeInfo.fromTmdbJson(Map<String, dynamic> json) {
    return NextEpisodeInfo(
      seasonNumber: (json['season_number'] as num?)?.toInt() ?? 1,
      episodeNumber: (json['episode_number'] as num?)?.toInt() ?? 1,
      name: (json['name'] ?? '') as String,
      overview: (json['overview'] ?? '') as String,
      airDate: json['air_date'] as String?,
    );
  }
}

class CastMember {
  final int id;
  final String name;
  final String character;
  final String? profilePath;

  const CastMember({
    required this.id,
    required this.name,
    required this.character,
    this.profilePath,
  });

  String? get profileUrl => profilePath != null && profilePath!.isNotEmpty
      ? 'https://image.tmdb.org/t/p/w185$profilePath'
      : null;

  factory CastMember.fromTmdbJson(Map<String, dynamic> json) {
    return CastMember(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '') as String,
      character: (json['character'] ?? '') as String,
      profilePath: json['profile_path'] as String?,
    );
  }
}

class SeriesVideo {
  final String key;
  final String name;
  final String site;
  final String type;
  final bool official;
  final String? iso6391;

  const SeriesVideo({
    required this.key,
    required this.name,
    required this.site,
    required this.type,
    this.official = false,
    this.iso6391,
  });

  Uri? get youtubeUri =>
      site.toLowerCase() == 'youtube' && key.isNotEmpty
          ? Uri.parse('https://www.youtube.com/watch?v=$key')
          : null;

  factory SeriesVideo.fromTmdbJson(Map<String, dynamic> json) {
    return SeriesVideo(
      key: (json['key'] ?? '') as String,
      name: (json['name'] ?? '') as String,
      site: (json['site'] ?? '') as String,
      type: (json['type'] ?? '') as String,
      official: (json['official'] as bool?) ?? false,
      iso6391: json['iso_639_1'] as String?,
    );
  }
}

class SeriesReview {
  final String id;
  final String author;
  final String content;
  final String? createdAt;
  final double? rating;
  final String? language;

  const SeriesReview({
    required this.id,
    required this.author,
    required this.content,
    this.createdAt,
    this.rating,
    this.language,
  });

  DateTime? get parsedCreatedAt =>
      createdAt != null && createdAt!.trim().isNotEmpty
          ? DateTime.tryParse(createdAt!.trim())
          : null;

  String? get formattedDate {
    final dt = parsedCreatedAt;
    if (dt == null) return null;
    final month = _polishShortMonths[dt.month - 1];
    return '${dt.day} $month ${dt.year}';
  }

  factory SeriesReview.fromTmdbJson(
    Map<String, dynamic> json, {
    String? language,
  }) {
    final details = json['author_details'];
    double? rating;
    if (details is Map) {
      final rawRating = details['rating'];
      if (rawRating is num) {
        rating = rawRating.toDouble();
      }
    }
    final rawAuthor = (json['author'] ?? '').toString().trim();
    return SeriesReview(
      id: (json['id'] ?? '').toString(),
      author: rawAuthor.isNotEmpty ? rawAuthor : 'Anonimowy widz',
      content: (json['content'] ?? '').toString().trim(),
      createdAt: json['created_at'] as String?,
      rating: rating,
      language: language,
    );
  }
}

class EpisodeComment {
  final String id;
  final String episodeKey;
  final int seriesId;
  final int seasonNumber;
  final int episodeNumber;
  final String authorUid;
  final String authorName;
  final String? authorPhotoUrl;
  final String text;
  final bool isSpoiler;
  final DateTime createdAt;

  const EpisodeComment({
    required this.id,
    required this.episodeKey,
    required this.seriesId,
    required this.seasonNumber,
    required this.episodeNumber,
    required this.authorUid,
    required this.authorName,
    this.authorPhotoUrl,
    required this.text,
    this.isSpoiler = false,
    required this.createdAt,
  });

  static String buildEpisodeKey(
    int seriesId,
    int seasonNumber,
    int episodeNumber,
  ) =>
      '${seriesId}_${seasonNumber}_$episodeNumber';

  String get formattedDate {
    final local = createdAt.toLocal();
    final month = _polishShortMonths[local.month - 1];
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.day} $month ${local.year}, $hh:$mm';
  }

  Map<String, dynamic> toJson() => {
        'episodeKey': episodeKey,
        'seriesId': seriesId,
        'seasonNumber': seasonNumber,
        'episodeNumber': episodeNumber,
        'authorUid': authorUid,
        'authorName': authorName,
        'authorPhotoUrl': authorPhotoUrl,
        'text': text,
        'isSpoiler': isSpoiler,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  factory EpisodeComment.fromJson(String id, Map<String, dynamic> json) {
    final rawDate = json['createdAt'];
    DateTime parsedDate;
    if (rawDate is String) {
      parsedDate = DateTime.tryParse(rawDate) ?? DateTime.now().toUtc();
    } else if (rawDate is DateTime) {
      parsedDate = rawDate;
    } else {
      parsedDate = DateTime.now().toUtc();
    }

    return EpisodeComment(
      id: id,
      episodeKey: (json['episodeKey'] ?? '') as String,
      seriesId: (json['seriesId'] as num?)?.toInt() ?? 0,
      seasonNumber: (json['seasonNumber'] as num?)?.toInt() ?? 1,
      episodeNumber: (json['episodeNumber'] as num?)?.toInt() ?? 1,
      authorUid: (json['authorUid'] ?? '') as String,
      authorName: (json['authorName'] ?? 'Użytkownik') as String,
      authorPhotoUrl: json['authorPhotoUrl'] as String?,
      text: (json['text'] ?? '') as String,
      isSpoiler: (json['isSpoiler'] as bool?) ?? false,
      createdAt: parsedDate,
    );
  }
}

class TvGenre {
  final int id;
  final String name;

  const TvGenre({
    required this.id,
    required this.name,
  });

  factory TvGenre.fromTmdbJson(Map<String, dynamic> json) {
    return TvGenre(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '') as String,
    );
  }
}

class TvSeries {
  final int id;
  final String title;
  final String overview;
  final String? posterPath;
  final String? firstAirDate;
  final double voteAverage;
  final int totalEpisodes;
  final List<SeasonSummary> seasons;
  final String? status;
  final NextEpisodeInfo? nextEpisodeToAir;
  final List<int> genreIds;
  final List<TvGenre> genres;
  final List<int> episodeRunTime;

  const TvSeries({
    required this.id,
    required this.title,
    required this.overview,
    this.posterPath,
    this.firstAirDate,
    this.voteAverage = 0,
    this.totalEpisodes = 0,
    this.seasons = const [],
    this.status,
    this.nextEpisodeToAir,
    this.genreIds = const [],
    this.genres = const [],
    this.episodeRunTime = const [],
  });

  String? get posterUrl =>
      posterPath != null && posterPath!.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w500$posterPath'
          : null;

  int? get averageEpisodeRuntime {
    final valid = episodeRunTime.where((m) => m > 0).toList();
    if (valid.isEmpty) return null;
    final sum = valid.fold<int>(0, (acc, v) => acc + v);
    return (sum / valid.length).round();
  }

  Map<int, int> get seasonEpisodeCounts => {
        for (final s in seasons)
          if (s.seasonNumber > 0 && s.episodeCount > 0)
            s.seasonNumber: s.episodeCount,
      };

  factory TvSeries.fromTmdbJson(Map<String, dynamic> json) {
    final seasonsJson = (json['seasons'] as List<dynamic>?) ?? const [];
    final parsedSeasons = seasonsJson
        .whereType<Map>()
        .map((s) => SeasonSummary.fromTmdbJson(Map<String, dynamic>.from(s)))
        .where((s) => s.seasonNumber > 0)
        .toList();

    final rawNext = json['next_episode_to_air'];
    final nextEpisode = rawNext is Map
        ? NextEpisodeInfo.fromTmdbJson(Map<String, dynamic>.from(rawNext))
        : null;

    final rawGenres = json['genres'];
    final parsedGenres = rawGenres is List
        ? rawGenres
            .whereType<Map>()
            .map((g) => TvGenre.fromTmdbJson(Map<String, dynamic>.from(g)))
            .toList()
        : const <TvGenre>[];

    final rawGenreIds = json['genre_ids'];
    final parsedGenreIds = rawGenreIds is List
        ? rawGenreIds.whereType<num>().map((e) => e.toInt()).toList()
        : parsedGenres.map((g) => g.id).toList();

    final rawRunTimes = json['episode_run_time'];
    final parsedRunTimes = rawRunTimes is List
        ? rawRunTimes
            .whereType<num>()
            .map((e) => e.toInt())
            .where((m) => m > 0)
            .toList()
        : const <int>[];

    return TvSeries(
      id: (json['id'] as num).toInt(),
      title: (json['name'] ?? json['original_name'] ?? 'Bez tytułu') as String,
      overview: (json['overview'] ?? '') as String,
      posterPath: json['poster_path'] as String?,
      firstAirDate: json['first_air_date'] as String?,
      voteAverage: ((json['vote_average'] as num?) ?? 0).toDouble(),
      totalEpisodes: (json['number_of_episodes'] as num?)?.toInt() ?? 0,
      seasons: parsedSeasons,
      status: json['status'] as String?,
      nextEpisodeToAir: nextEpisode,
      genreIds: parsedGenreIds,
      genres: parsedGenres,
      episodeRunTime: parsedRunTimes,
    );
  }
}

class SeasonSummary {
  final int seasonNumber;
  final String name;
  final int episodeCount;

  const SeasonSummary({
    required this.seasonNumber,
    required this.name,
    required this.episodeCount,
  });

  factory SeasonSummary.fromTmdbJson(Map<String, dynamic> json) {
    final num = (json['season_number'] as int?) ?? 0;
    return SeasonSummary(
      seasonNumber: num,
      name: (json['name'] ?? 'Sezon $num') as String,
      episodeCount: (json['episode_count'] as int?) ?? 0,
    );
  }
}

class Episode {
  final int seasonNumber;
  final int episodeNumber;
  final String name;
  final String overview;
  final String? airDate;
  final int? runtime;

  const Episode({
    required this.seasonNumber,
    required this.episodeNumber,
    required this.name,
    this.overview = '',
    this.airDate,
    this.runtime,
  });

  String get key => '${seasonNumber}_$episodeNumber';

  DateTime? get parsedAirDate =>
      airDate != null && airDate!.trim().isNotEmpty
          ? DateTime.tryParse(airDate!.trim())
          : null;

  /// Zwraca `true`, jeśli data emisji odcinka wypada w przyszłości.
  bool isUnaired({DateTime? now}) {
    final air = parsedAirDate;
    if (air == null) return false;
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);
    final airDay = DateTime(air.year, air.month, air.day);
    return airDay.isAfter(today);
  }

  static String formatCode(int season, int episode) =>
      'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';

  factory Episode.fromTmdbJson(Map<String, dynamic> json) {
    final rawRuntime = (json['runtime'] as num?)?.toInt();
    return Episode(
      seasonNumber: (json['season_number'] as int?) ?? 1,
      episodeNumber: (json['episode_number'] as int?) ?? 1,
      name: (json['name'] ?? 'Odcinek') as String,
      overview: (json['overview'] ?? '') as String,
      airDate: json['air_date'] as String?,
      runtime: rawRuntime != null && rawRuntime > 0 ? rawRuntime : null,
    );
  }
}

class WatchedSeries {
  static const int defaultFallbackRuntimeMinutes = 45;

  final int seriesId;
  final String title;
  final String? posterPath;
  final int totalEpisodes;
  final Set<String> watchedKeys;
  final Map<int, int> seasonEpisodeCounts;
  final SeriesStatus? manualStatus;
  final String? tmdbStatus;
  final NextEpisodeInfo? nextEpisodeToAir;
  final WatchProvidersPl? watchProvidersPl;
  final bool notificationsEnabled;
  final String? providersUpdatedAt;
  final int? userRating;
  final Map<String, int> episodeRatings;
  final int? averageEpisodeRuntime;
  final Map<String, int> episodeRuntimes;
  final String? updatedAt;

  const WatchedSeries({
    required this.seriesId,
    required this.title,
    this.posterPath,
    required this.totalEpisodes,
    required this.watchedKeys,
    this.seasonEpisodeCounts = const {},
    this.manualStatus,
    this.tmdbStatus,
    this.nextEpisodeToAir,
    this.watchProvidersPl,
    this.notificationsEnabled = true,
    this.providersUpdatedAt,
    this.userRating,
    this.episodeRatings = const {},
    this.averageEpisodeRuntime,
    this.episodeRuntimes = const {},
    this.updatedAt,
  });

  DateTime? get parsedUpdatedAt =>
      updatedAt != null ? DateTime.tryParse(updatedAt!) : null;

  String? get posterUrl =>
      posterPath != null && posterPath!.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w500$posterPath'
          : null;

  double get progress {
    if (totalEpisodes <= 0) return 0;
    final ratio = watchedKeys.length / totalEpisodes;
    return ratio > 1 ? 1 : ratio;
  }

  bool get isCompleted =>
      totalEpisodes > 0 && watchedKeys.length >= totalEpisodes;

  /// Zwraca czas trwania danego odcinka w minutach z fallbackiem na średnią serialu lub 45 min.
  int runtimeForEpisode(String episodeKey) {
    final specific = episodeRuntimes[episodeKey];
    if (specific != null && specific > 0) return specific;
    if (averageEpisodeRuntime != null && averageEpisodeRuntime! > 0) {
      return averageEpisodeRuntime!;
    }
    return defaultFallbackRuntimeMinutes;
  }

  /// Łączny czas oglądania obejrzanych odcinków tego serialu w minutach.
  int get totalWatchedMinutes {
    var total = 0;
    for (final key in watchedKeys) {
      total += runtimeForEpisode(key);
    }
    return total;
  }

  SeriesStatus get effectiveStatus {
    if (manualStatus != null) return manualStatus!;
    if (watchedKeys.isEmpty) return SeriesStatus.planToWatch;
    if (isCompleted) {
      if (tmdbStatus == 'Returning Series' ||
          tmdbStatus == 'In Production' ||
          nextEpisodeToAir != null) {
        return SeriesStatus.waitingForNewSeason;
      }
      return SeriesStatus.completed;
    }
    return SeriesStatus.watching;
  }

  ({int season, int episode})? get nextUnwatched {
    if (seasonEpisodeCounts.isEmpty) return null;
    final seasons = seasonEpisodeCounts.keys.toList()..sort();
    for (final s in seasons) {
      final count = seasonEpisodeCounts[s] ?? 0;
      for (var ep = 1; ep <= count; ep++) {
        if (!watchedKeys.contains('${s}_$ep')) {
          return (season: s, episode: ep);
        }
      }
    }
    return null;
  }

  String? get nextUnwatchedLabel {
    final next = nextUnwatched;
    if (next == null) return null;
    return Episode.formatCode(next.season, next.episode);
  }

  /// Sprawdza na podstawie `nextEpisodeToAir`, czy dany odcinek `(season, episode)`
  /// nie został jeszcze wyemitowany.
  bool isEpisodeUnairedByNextAir(int season, int episode, {DateTime? now}) {
    final nextAir = nextEpisodeToAir;
    if (nextAir == null) return false;
    final airDate = nextAir.parsedAirDate;
    if (airDate != null) {
      final current = now ?? DateTime.now();
      final today = DateTime(current.year, current.month, current.day);
      final airDay = DateTime(airDate.year, airDate.month, airDate.day);
      if (!airDay.isAfter(today)) return false;
    }
    return season > nextAir.seasonNumber ||
        (season == nextAir.seasonNumber && episode >= nextAir.episodeNumber);
  }

  /// Zwraca `true`, jeśli najbliższy nieobejrzany odcinek nie został jeszcze wyemitowany.
  bool isNextUnwatchedUnaired({DateTime? now}) {
    final next = nextUnwatched;
    if (next == null) return false;
    return isEpisodeUnairedByNextAir(next.season, next.episode, now: now);
  }

  WatchedSeries copyWith({
    String? title,
    String? posterPath,
    int? totalEpisodes,
    Set<String>? watchedKeys,
    Map<int, int>? seasonEpisodeCounts,
    SeriesStatus? manualStatus,
    bool clearManualStatus = false,
    String? tmdbStatus,
    NextEpisodeInfo? nextEpisodeToAir,
    bool clearNextEpisodeToAir = false,
    WatchProvidersPl? watchProvidersPl,
    bool? notificationsEnabled,
    String? providersUpdatedAt,
    int? userRating,
    bool clearUserRating = false,
    Map<String, int>? episodeRatings,
    int? averageEpisodeRuntime,
    Map<String, int>? episodeRuntimes,
    String? updatedAt,
  }) {
    return WatchedSeries(
      seriesId: seriesId,
      title: title ?? this.title,
      posterPath: posterPath ?? this.posterPath,
      totalEpisodes: totalEpisodes ?? this.totalEpisodes,
      watchedKeys: watchedKeys ?? this.watchedKeys,
      seasonEpisodeCounts: seasonEpisodeCounts ?? this.seasonEpisodeCounts,
      manualStatus:
          clearManualStatus ? null : (manualStatus ?? this.manualStatus),
      tmdbStatus: tmdbStatus ?? this.tmdbStatus,
      nextEpisodeToAir: clearNextEpisodeToAir
          ? null
          : (nextEpisodeToAir ?? this.nextEpisodeToAir),
      watchProvidersPl: watchProvidersPl ?? this.watchProvidersPl,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      providersUpdatedAt: providersUpdatedAt ?? this.providersUpdatedAt,
      userRating: clearUserRating ? null : (userRating ?? this.userRating),
      episodeRatings: episodeRatings ?? this.episodeRatings,
      averageEpisodeRuntime:
          averageEpisodeRuntime ?? this.averageEpisodeRuntime,
      episodeRuntimes: episodeRuntimes ?? this.episodeRuntimes,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'seriesId': seriesId,
        'title': title,
        'posterPath': posterPath,
        'totalEpisodes': totalEpisodes,
        'watchedKeys': watchedKeys.toList(),
        'seasonEpisodeCounts': {
          for (final entry in seasonEpisodeCounts.entries)
            '${entry.key}': entry.value,
        },
        'manualStatus': manualStatus?.storageKey,
        'tmdbStatus': tmdbStatus,
        'nextEpisodeToAir': nextEpisodeToAir?.toJson(),
        'watchProvidersPl': watchProvidersPl?.toJson(),
        'notificationsEnabled': notificationsEnabled,
        'providersUpdatedAt': providersUpdatedAt,
        'userRating': userRating,
        'episodeRatings': episodeRatings,
        'averageEpisodeRuntime': averageEpisodeRuntime,
        'episodeRuntimes': episodeRuntimes,
        'updatedAt': updatedAt,
      };

  static Map<String, int> _parseIntMap(
    dynamic raw, {
    int? minValue,
    int? maxValue,
  }) {
    final result = <String, int>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        final key = entry.key.toString();
        final value = (entry.value as num?)?.toInt();
        if (value == null) continue;
        if (minValue != null && value < minValue) continue;
        if (maxValue != null && value > maxValue) continue;
        result[key] = value;
      }
    }
    return result;
  }

  factory WatchedSeries.fromJson(Map<String, dynamic> json) {
    final keys = (json['watchedKeys'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toSet();
    final rawCounts = json['seasonEpisodeCounts'];
    final parsedCounts = <int, int>{};
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        final seasonNum = int.tryParse(entry.key.toString());
        final epCount = (entry.value as num?)?.toInt();
        if (seasonNum != null && epCount != null && epCount > 0) {
          parsedCounts[seasonNum] = epCount;
        }
      }
    }

    final rawNext = json['nextEpisodeToAir'];
    final parsedNext = rawNext is Map
        ? NextEpisodeInfo.fromJson(Map<String, dynamic>.from(rawNext))
        : null;

    final rawProviders = json['watchProvidersPl'];
    final parsedProviders = rawProviders is Map
        ? WatchProvidersPl.fromJson(Map<String, dynamic>.from(rawProviders))
        : null;

    final rawUserRating = (json['userRating'] as num?)?.toInt();
    final parsedUserRating =
        rawUserRating != null && rawUserRating >= 1 && rawUserRating <= 10
            ? rawUserRating
            : null;

    final rawAvgRuntime = (json['averageEpisodeRuntime'] as num?)?.toInt();
    final parsedAvgRuntime =
        rawAvgRuntime != null && rawAvgRuntime > 0 ? rawAvgRuntime : null;

    return WatchedSeries(
      seriesId: (json['seriesId'] as num).toInt(),
      title: (json['title'] ?? 'Bez tytułu') as String,
      posterPath: json['posterPath'] as String?,
      totalEpisodes: (json['totalEpisodes'] as num?)?.toInt() ?? 0,
      watchedKeys: keys,
      seasonEpisodeCounts: parsedCounts,
      manualStatus: SeriesStatus.fromStorageKey(json['manualStatus'] as String?),
      tmdbStatus: json['tmdbStatus'] as String?,
      nextEpisodeToAir: parsedNext,
      watchProvidersPl: parsedProviders,
      notificationsEnabled: (json['notificationsEnabled'] as bool?) ?? true,
      providersUpdatedAt: json['providersUpdatedAt'] as String?,
      userRating: parsedUserRating,
      episodeRatings: _parseIntMap(
        json['episodeRatings'],
        minValue: 1,
        maxValue: 10,
      ),
      averageEpisodeRuntime: parsedAvgRuntime,
      episodeRuntimes: _parseIntMap(
        json['episodeRuntimes'],
        minValue: 1,
      ),
      updatedAt: json['updatedAt'] as String?,
    );
  }
}

enum MediaType {
  tv,
  movie;

  String get singularPl => switch (this) {
        MediaType.tv => 'Serial',
        MediaType.movie => 'Film',
      };

  String get pluralPl => switch (this) {
        MediaType.tv => 'Seriale',
        MediaType.movie => 'Filmy',
      };

  String get storageKey => switch (this) {
        MediaType.tv => 'tv',
        MediaType.movie => 'movie',
      };
}

enum MovieStatus {
  planToWatch,
  watched;

  String get labelPl => switch (this) {
        MovieStatus.planToWatch => 'Do obejrzenia',
        MovieStatus.watched => 'Obejrzane',
      };

  String get storageKey => switch (this) {
        MovieStatus.planToWatch => 'plan_to_watch',
        MovieStatus.watched => 'watched',
      };

  static MovieStatus fromStorageKey(String? value) {
    if (value == 'watched') return MovieStatus.watched;
    return MovieStatus.planToWatch;
  }
}

enum MyListSortOption {
  recent,
  ratingDesc,
  nextAirDate,
  completionDesc,
  alphabetical;

  String get labelPl => switch (this) {
        MyListSortOption.recent => 'Ostatnio zmienione',
        MyListSortOption.ratingDesc => 'Moja ocena (malejąco)',
        MyListSortOption.nextAirDate => 'Najbliższa premiera',
        MyListSortOption.completionDesc => '% ukończenia',
        MyListSortOption.alphabetical => 'Alfabetycznie (A–Z)',
      };

  String get storageKey => switch (this) {
        MyListSortOption.recent => 'recent',
        MyListSortOption.ratingDesc => 'rating_desc',
        MyListSortOption.nextAirDate => 'next_air_date',
        MyListSortOption.completionDesc => 'completion_desc',
        MyListSortOption.alphabetical => 'alphabetical',
      };

  static MyListSortOption fromStorageKey(String? value) {
    for (final option in MyListSortOption.values) {
      if (option.storageKey == value) return option;
    }
    return MyListSortOption.alphabetical;
  }
}

class Movie {
  final int id;
  final String title;
  final String overview;
  final String? posterPath;
  final String? releaseDate;
  final double voteAverage;
  final int? runtime;
  final String? status;
  final List<int> genreIds;
  final List<TvGenre> genres;

  const Movie({
    required this.id,
    required this.title,
    required this.overview,
    this.posterPath,
    this.releaseDate,
    this.voteAverage = 0,
    this.runtime,
    this.status,
    this.genreIds = const [],
    this.genres = const [],
  });

  String? get posterUrl => posterPath != null && posterPath!.isNotEmpty
      ? 'https://image.tmdb.org/t/p/w500$posterPath'
      : null;

  String? get releaseYear {
    final raw = releaseDate?.trim();
    if (raw == null || raw.length < 4) return null;
    return raw.substring(0, 4);
  }

  factory Movie.fromTmdbJson(Map<String, dynamic> json) {
    final rawGenres = json['genres'];
    final parsedGenres = rawGenres is List
        ? rawGenres
            .whereType<Map>()
            .map((g) => TvGenre.fromTmdbJson(Map<String, dynamic>.from(g)))
            .toList()
        : const <TvGenre>[];

    final rawGenreIds = json['genre_ids'];
    final parsedGenreIds = rawGenreIds is List
        ? rawGenreIds.whereType<num>().map((e) => e.toInt()).toList()
        : parsedGenres.map((g) => g.id).toList();

    final rawRuntime = (json['runtime'] as num?)?.toInt();

    return Movie(
      id: (json['id'] as num).toInt(),
      title: (json['title'] ?? json['original_title'] ?? 'Bez tytułu') as String,
      overview: (json['overview'] ?? '') as String,
      posterPath: json['poster_path'] as String?,
      releaseDate: json['release_date'] as String?,
      voteAverage: ((json['vote_average'] as num?) ?? 0).toDouble(),
      runtime: rawRuntime != null && rawRuntime > 0 ? rawRuntime : null,
      status: json['status'] as String?,
      genreIds: parsedGenreIds,
      genres: parsedGenres,
    );
  }
}

class WatchedMovie {
  static const int defaultFallbackRuntimeMinutes = 110;

  final int movieId;
  final String title;
  final String? posterPath;
  final String? releaseDate;
  final int? runtime;
  final MovieStatus status;
  final int? userRating;
  final WatchProvidersPl? watchProvidersPl;
  final String? providersUpdatedAt;
  final String? updatedAt;

  const WatchedMovie({
    required this.movieId,
    required this.title,
    this.posterPath,
    this.releaseDate,
    this.runtime,
    this.status = MovieStatus.planToWatch,
    this.userRating,
    this.watchProvidersPl,
    this.providersUpdatedAt,
    this.updatedAt,
  });

  String? get posterUrl => posterPath != null && posterPath!.isNotEmpty
      ? 'https://image.tmdb.org/t/p/w500$posterPath'
      : null;

  bool get isWatched => status == MovieStatus.watched;

  int get effectiveRuntimeMinutes =>
      (runtime != null && runtime! > 0) ? runtime! : defaultFallbackRuntimeMinutes;

  int get totalWatchedMinutes => isWatched ? effectiveRuntimeMinutes : 0;

  DateTime? get parsedUpdatedAt =>
      updatedAt != null ? DateTime.tryParse(updatedAt!) : null;

  WatchedMovie copyWith({
    String? title,
    String? posterPath,
    String? releaseDate,
    int? runtime,
    MovieStatus? status,
    int? userRating,
    bool clearUserRating = false,
    WatchProvidersPl? watchProvidersPl,
    String? providersUpdatedAt,
    String? updatedAt,
  }) {
    return WatchedMovie(
      movieId: movieId,
      title: title ?? this.title,
      posterPath: posterPath ?? this.posterPath,
      releaseDate: releaseDate ?? this.releaseDate,
      runtime: runtime ?? this.runtime,
      status: status ?? this.status,
      userRating: clearUserRating ? null : (userRating ?? this.userRating),
      watchProvidersPl: watchProvidersPl ?? this.watchProvidersPl,
      providersUpdatedAt: providersUpdatedAt ?? this.providersUpdatedAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'movieId': movieId,
        'title': title,
        'posterPath': posterPath,
        'releaseDate': releaseDate,
        'runtime': runtime,
        'status': status.storageKey,
        'userRating': userRating,
        'watchProvidersPl': watchProvidersPl?.toJson(),
        'providersUpdatedAt': providersUpdatedAt,
        'updatedAt': updatedAt,
      };

  factory WatchedMovie.fromJson(Map<String, dynamic> json) {
    final rawProviders = json['watchProvidersPl'];
    final parsedProviders = rawProviders is Map
        ? WatchProvidersPl.fromJson(Map<String, dynamic>.from(rawProviders))
        : null;

    final rawRating = (json['userRating'] as num?)?.toInt();
    final parsedRating =
        rawRating != null && rawRating >= 1 && rawRating <= 10
            ? rawRating
            : null;

    final rawRuntime = (json['runtime'] as num?)?.toInt();

    return WatchedMovie(
      movieId: (json['movieId'] as num).toInt(),
      title: (json['title'] ?? 'Bez tytułu') as String,
      posterPath: json['posterPath'] as String?,
      releaseDate: json['releaseDate'] as String?,
      runtime: rawRuntime != null && rawRuntime > 0 ? rawRuntime : null,
      status: MovieStatus.fromStorageKey(json['status'] as String?),
      userRating: parsedRating,
      watchProvidersPl: parsedProviders,
      providersUpdatedAt: json['providersUpdatedAt'] as String?,
      updatedAt: json['updatedAt'] as String?,
    );
  }
}
