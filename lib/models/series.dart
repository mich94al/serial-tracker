class TvSeries {
  final int id;
  final String title;
  final String overview;
  final String? posterPath;
  final String? firstAirDate;
  final double voteAverage;
  final int totalEpisodes;
  final List<SeasonSummary> seasons;

  const TvSeries({
    required this.id,
    required this.title,
    required this.overview,
    this.posterPath,
    this.firstAirDate,
    this.voteAverage = 0,
    this.totalEpisodes = 0,
    this.seasons = const [],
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
        .map((s) => SeasonSummary.fromTmdbJson(s as Map<String, dynamic>))
        .where((s) => s.seasonNumber > 0)
        .toList();

    return TvSeries(
      id: json['id'] as int,
      title: (json['name'] ?? json['original_name'] ?? 'Bez tytułu') as String,
      overview: (json['overview'] ?? '') as String,
      posterPath: json['poster_path'] as String?,
      firstAirDate: json['first_air_date'] as String?,
      voteAverage: ((json['vote_average'] as num?) ?? 0).toDouble(),
      totalEpisodes: (json['number_of_episodes'] as int?) ?? 0,
      seasons: parsedSeasons,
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

  const WatchedSeries({
    required this.seriesId,
    required this.title,
    this.posterPath,
    required this.totalEpisodes,
    required this.watchedKeys,
    this.seasonEpisodeCounts = const {},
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
  }) {
    return WatchedSeries(
      seriesId: seriesId,
      title: title ?? this.title,
      posterPath: posterPath ?? this.posterPath,
      totalEpisodes: totalEpisodes ?? this.totalEpisodes,
      watchedKeys: watchedKeys ?? this.watchedKeys,
      seasonEpisodeCounts: seasonEpisodeCounts ?? this.seasonEpisodeCounts,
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
      };

  factory WatchedSeries.fromJson(Map<String, dynamic> json) {
    final keys = (json['watchedKeys'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toSet();
    final rawCounts =
        (json['seasonEpisodeCounts'] as Map<String, dynamic>?) ?? const {};
    final parsedCounts = <int, int>{};
    for (final entry in rawCounts.entries) {
      final seasonNum = int.tryParse(entry.key);
      final epCount = (entry.value as num?)?.toInt();
      if (seasonNum != null && epCount != null && epCount > 0) {
        parsedCounts[seasonNum] = epCount;
      }
    }

    return WatchedSeries(
      seriesId: json['seriesId'] as int,
      title: (json['title'] ?? 'Bez tytułu') as String,
      posterPath: json['posterPath'] as String?,
      totalEpisodes: (json['totalEpisodes'] as int?) ?? 0,
      watchedKeys: keys,
      seasonEpisodeCounts: parsedCounts,
    );
  }
}
