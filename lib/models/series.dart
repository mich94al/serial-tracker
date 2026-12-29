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
  });

  String? get posterUrl =>
      posterPath != null && posterPath!.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w500$posterPath'
          : null;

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

  const Episode({
    required this.seasonNumber,
    required this.episodeNumber,
    required this.name,
    this.overview = '',
    this.airDate,
  });

  String get key => '${seasonNumber}_$episodeNumber';

  static String formatCode(int season, int episode) =>
      'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}';

  factory Episode.fromTmdbJson(Map<String, dynamic> json) {
    return Episode(
      seasonNumber: (json['season_number'] as int?) ?? 1,
      episodeNumber: (json['episode_number'] as int?) ?? 1,
      name: (json['name'] ?? 'Odcinek') as String,
      overview: (json['overview'] ?? '') as String,
      airDate: json['air_date'] as String?,
    );
  }
}

class WatchedSeries {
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
  });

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
      };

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
    );
  }
}
