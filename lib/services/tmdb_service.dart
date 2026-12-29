import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/series.dart';

class TmdbService {
  static const String _baseUrl = 'https://api.themoviedb.org/3';
  static const String _defaultApiKey = String.fromEnvironment('TMDB_API_KEY');

  final http.Client? _client;
  final String _apiKey;

  TmdbService({this._client, String? apiKeyOverride})
      : _apiKey = apiKeyOverride ?? _defaultApiKey;

  bool get hasApiKey => _apiKey.trim().isNotEmpty;

  static const List<WatchProviderInfo> popularPolishProviders = [
    WatchProviderInfo(
      providerId: 8,
      providerName: 'Netflix',
      logoPath: '/gkBLKY6aHLKHmlyUlZW21l6hW4X.png',
      displayPriority: 1,
    ),
    WatchProviderInfo(
      providerId: 1899,
      providerName: 'Max',
      logoPath: '/726xnvmkuvv7jkz1byAdffROEX4.png',
      displayPriority: 2,
    ),
    WatchProviderInfo(
      providerId: 337,
      providerName: 'Disney+',
      logoPath: '/iLCmLLMD70OxdD9URgc9pHUpwV.png',
      displayPriority: 3,
    ),
    WatchProviderInfo(
      providerId: 119,
      providerName: 'Prime Video',
      logoPath: '/hZcSuXWwGHuXFqlxbDa4Vg4ry3S.png',
      displayPriority: 4,
    ),
    WatchProviderInfo(
      providerId: 350,
      providerName: 'Apple TV+',
      logoPath: '/aeDW7YrusPzEnc2KJIptzfdxR4F.png',
      displayPriority: 5,
    ),
    WatchProviderInfo(
      providerId: 1773,
      providerName: 'SkyShowtime',
      logoPath: '/jmR7jEAfgu7OruzVGNBnU9BUW0d.png',
      displayPriority: 6,
    ),
    WatchProviderInfo(
      providerId: 2101,
      providerName: 'Canal+',
      logoPath: '/3vuf8findz8bWyaKDXzZ7032jJJ.png',
      displayPriority: 7,
    ),
    WatchProviderInfo(
      providerId: 505,
      providerName: 'Player',
      logoPath: '/wabNWdlaAZ9q12V0FunKf8f57pS.png',
      displayPriority: 8,
    ),
  ];

  Future<http.Response> _get(Uri uri) {
    final client = _client;
    if (client != null) {
      return client.get(uri);
    }
    return http.get(uri);
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, String> queryParameters = const {},
    String errorPrefix = 'Błąd TMDB',
  }) async {
    final uri = Uri.parse('$_baseUrl$path').replace(
      queryParameters: {
        'api_key': _apiKey,
        ...queryParameters,
      },
    );
    final response = await _get(uri);
    if (response.statusCode != 200) {
      throw Exception('$errorPrefix (${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<TvSeries>> searchSeries(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    if (!hasApiKey) {
      return _buildDemoSeries()
          .where((s) => s.title.toLowerCase().contains(trimmed.toLowerCase()))
          .toList();
    }

    final data = await _getJson(
      '/search/tv',
      queryParameters: {
        'language': 'pl-PL',
        'query': trimmed,
      },
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .whereType<Map>()
        .map((e) => TvSeries.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<TvSeries>> getPopularSeries() async {
    if (!hasApiKey) return _buildDemoSeries();

    final data = await _getJson(
      '/tv/popular',
      queryParameters: const {'language': 'pl-PL'},
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .whereType<Map>()
        .map((e) => TvSeries.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<TvSeries>> getTrendingSeries() async {
    if (!hasApiKey) {
      final list = _buildDemoSeries();
      return [list[3], list[5], list[2], list[1], list[4], list[0]];
    }

    final data = await _getJson(
      '/trending/tv/week',
      queryParameters: const {'language': 'pl-PL'},
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .whereType<Map>()
        .map((e) => TvSeries.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<TvSeries>> getTopRatedSeries() async {
    if (!hasApiKey) {
      final list = List<TvSeries>.from(_buildDemoSeries())
        ..sort((a, b) => b.voteAverage.compareTo(a.voteAverage));
      return list;
    }

    final data = await _getJson(
      '/tv/top_rated',
      queryParameters: const {'language': 'pl-PL'},
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .whereType<Map>()
        .map((e) => TvSeries.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<TvGenre>> getGenres() async {
    if (!hasApiKey) return _demoGenres;

    final data = await _getJson(
      '/genre/tv/list',
      queryParameters: const {'language': 'pl-PL'},
    );
    final genres = (data['genres'] as List<dynamic>? ?? const []);
    return genres
        .whereType<Map>()
        .map((e) => TvGenre.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<TvSeries>> discoverSeries({
    int? watchProviderId,
    int? genreId,
    String sortBy = 'popularity.desc',
  }) async {
    if (!hasApiKey) {
      var list = _buildDemoSeries();
      if (watchProviderId != null) {
        list = list.where((s) {
          final providers = _demoWatchProviders[s.id];
          return providers != null && providers.hasProvider(watchProviderId);
        }).toList();
      }
      if (genreId != null) {
        list = list.where((s) => s.genreIds.contains(genreId)).toList();
      }
      if (sortBy == 'vote_average.desc') {
        list.sort((a, b) => b.voteAverage.compareTo(a.voteAverage));
      } else if (sortBy == 'first_air_date.desc') {
        list.sort((a, b) => (b.firstAirDate ?? '').compareTo(a.firstAirDate ?? ''));
      }
      return list;
    }

    final queryParams = <String, String>{
      'language': 'pl-PL',
      'watch_region': 'PL',
      'sort_by': sortBy,
    };
    if (watchProviderId != null) {
      queryParams['with_watch_providers'] = '$watchProviderId';
    }
    if (genreId != null) {
      queryParams['with_genres'] = '$genreId';
    }

    final data = await _getJson(
      '/discover/tv',
      queryParameters: queryParams,
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .whereType<Map>()
        .map((e) => TvSeries.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<TvSeries> getSeriesDetails(int seriesId) async {
    if (!hasApiKey) {
      final list = _buildDemoSeries();
      return list.firstWhere(
        (s) => s.id == seriesId,
        orElse: () => list.first,
      );
    }

    final data = await _getJson(
      '/tv/$seriesId',
      queryParameters: const {'language': 'pl-PL'},
      errorPrefix: 'Błąd pobierania szczegółów',
    );
    return TvSeries.fromTmdbJson(data);
  }

  Future<WatchProvidersPl> getWatchProvidersPl(int seriesId) async {
    if (!hasApiKey) {
      return _demoWatchProviders[seriesId] ?? WatchProvidersPl.empty;
    }

    final data = await _getJson(
      '/tv/$seriesId/watch/providers',
      errorPrefix: 'Błąd pobierania platform VOD',
    );
    final results = data['results'];
    if (results is Map) {
      final pl = results['PL'];
      if (pl is Map) {
        return WatchProvidersPl.fromTmdbJson(Map<String, dynamic>.from(pl));
      }
    }
    return WatchProvidersPl.empty;
  }

  Future<List<CastMember>> getSeriesCredits(int seriesId) async {
    if (!hasApiKey) {
      return _demoCredits[seriesId] ?? _demoCredits[1396]!;
    }

    final data = await _getJson(
      '/tv/$seriesId/credits',
      queryParameters: const {'language': 'pl-PL'},
      errorPrefix: 'Błąd pobierania obsady',
    );
    final rawCast = (data['cast'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..sort((a, b) {
        final orderA = (a['order'] as num?)?.toInt() ?? 9999;
        final orderB = (b['order'] as num?)?.toInt() ?? 9999;
        return orderA.compareTo(orderB);
      });

    return rawCast.take(15).map(CastMember.fromTmdbJson).toList();
  }

  Future<List<SeriesVideo>> getSeriesVideos(int seriesId) async {
    if (!hasApiKey) {
      return _sortVideos(_demoVideos[seriesId] ?? _demoVideos[1396]!);
    }

    final plVideos = await _fetchYoutubeVideos(seriesId, 'pl-PL');
    final hasPlTrailerOrTeaser = plVideos.any(
      (v) => v.type == 'Trailer' || v.type == 'Teaser',
    );

    if (hasPlTrailerOrTeaser) {
      return _sortVideos(plVideos);
    }

    final enVideos = await _fetchYoutubeVideos(seriesId, 'en-US');
    final seenKeys = <String>{};
    final combined = <SeriesVideo>[];
    for (final video in [...plVideos, ...enVideos]) {
      if (seenKeys.add(video.key)) {
        combined.add(video);
      }
    }
    return _sortVideos(combined);
  }

  Future<List<SeriesVideo>> _fetchYoutubeVideos(
    int seriesId,
    String language,
  ) async {
    final data = await _getJson(
      '/tv/$seriesId/videos',
      queryParameters: {'language': language},
      errorPrefix: 'Błąd pobierania wideo',
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .whereType<Map>()
        .map((e) => SeriesVideo.fromTmdbJson(Map<String, dynamic>.from(e)))
        .where((v) => v.youtubeUri != null)
        .toList();
  }

  static List<SeriesVideo> _sortVideos(List<SeriesVideo> videos) {
    int typeRank(String type) => switch (type) {
          'Trailer' => 0,
          'Teaser' => 1,
          _ => 2,
        };

    return List<SeriesVideo>.from(videos)
      ..sort((a, b) {
        final byType = typeRank(a.type).compareTo(typeRank(b.type));
        if (byType != 0) return byType;

        if (a.official != b.official) {
          return a.official ? -1 : 1;
        }

        final aIsPl = a.iso6391?.toLowerCase() == 'pl';
        final bIsPl = b.iso6391?.toLowerCase() == 'pl';
        if (aIsPl != bIsPl) {
          return aIsPl ? -1 : 1;
        }

        return a.name.compareTo(b.name);
      });
  }

  Future<List<TvSeries>> getSeriesRecommendations(int seriesId) async {
    if (!hasApiKey) {
      return _buildDemoSeries().where((s) => s.id != seriesId).toList();
    }

    final data = await _getJson(
      '/tv/$seriesId/recommendations',
      queryParameters: const {'language': 'pl-PL'},
      errorPrefix: 'Błąd pobierania rekomendacji',
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    return results
        .whereType<Map>()
        .map((e) => TvSeries.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<SeriesReview>> getSeriesReviews(int seriesId) async {
    if (!hasApiKey) {
      return _demoReviews[seriesId] ?? _demoReviews[1396]!;
    }

    final plReviews = await _fetchReviews(seriesId, 'pl-PL');
    final enReviews = await _fetchReviews(seriesId, 'en-US');

    final seenIds = <String>{};
    final combined = <SeriesReview>[];
    for (final review in [...plReviews, ...enReviews]) {
      final key = review.id.isNotEmpty
          ? review.id
          : '${review.author}_${review.createdAt ?? ''}';
      if (review.content.isNotEmpty && seenIds.add(key)) {
        combined.add(review);
      }
    }
    return combined;
  }

  Future<List<SeriesReview>> _fetchReviews(
    int seriesId,
    String language,
  ) async {
    final data = await _getJson(
      '/tv/$seriesId/reviews',
      queryParameters: {'language': language},
      errorPrefix: 'Błąd pobierania recenzji',
    );
    final results = (data['results'] as List<dynamic>? ?? const []);
    final shortLang = language.split('-').first;
    return results
        .whereType<Map>()
        .map(
          (e) => SeriesReview.fromTmdbJson(
            Map<String, dynamic>.from(e),
            language: shortLang,
          ),
        )
        .toList();
  }

  Future<List<Episode>> getSeasonEpisodes(int seriesId, int seasonNumber) async {
    if (!hasApiKey) {
      final demoSeries = _buildDemoSeries().firstWhere(
        (s) => s.id == seriesId,
        orElse: () => _buildDemoSeries().first,
      );
      final baseRuntime = demoSeries.averageEpisodeRuntime ?? 48;
      final seasonSummary = demoSeries.seasons.where(
        (s) => s.seasonNumber == seasonNumber,
      );
      final count = seasonSummary.isNotEmpty
          ? seasonSummary.first.episodeCount
          : 8;
      return List.generate(
        count,
        (i) => Episode(
          seasonNumber: seasonNumber,
          episodeNumber: i + 1,
          name: 'Odcinek ${i + 1} (dane demonstracyjne)',
          overview:
              'Dodaj klucz TMDB_API_KEY w GitHub Secrets, aby pobierać prawdziwe opisy i tytuły po polsku.',
          runtime: baseRuntime + (i % 3) * 3,
        ),
      );
    }

    final data = await _getJson(
      '/tv/$seriesId/season/$seasonNumber',
      queryParameters: const {'language': 'pl-PL'},
      errorPrefix: 'Błąd pobierania sezonu',
    );
    final episodes = (data['episodes'] as List<dynamic>? ?? const []);
    return episodes
        .whereType<Map>()
        .map((e) => Episode.fromTmdbJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static String _formatDateOffset(int daysFromNow) {
    final now = DateTime.now();
    final target = DateTime(now.year, now.month, now.day).add(
      Duration(days: daysFromNow),
    );
    final y = target.year.toString().padLeft(4, '0');
    final m = target.month.toString().padLeft(2, '0');
    final d = target.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static const List<TvGenre> _demoGenres = [
    TvGenre(id: 18, name: 'Dramat'),
    TvGenre(id: 80, name: 'Kryminał'),
    TvGenre(id: 10765, name: 'Sci-Fi i Fantasy'),
    TvGenre(id: 9648, name: 'Tajemnica'),
    TvGenre(id: 35, name: 'Komedia'),
  ];

  static final Map<int, WatchProvidersPl> _demoWatchProviders = {
    1396: WatchProvidersPl(
      link: 'https://www.themoviedb.org/tv/1396-breaking-bad/watch?locale=PL',
      flatrate: const [
        WatchProviderInfo(
          providerId: 8,
          providerName: 'Netflix',
          logoPath: '/gkBLKY6aHLKHmlyUlZW21l6hW4X.png',
          displayPriority: 1,
        ),
      ],
      buy: const [
        WatchProviderInfo(
          providerId: 350,
          providerName: 'Apple TV+',
          logoPath: '/aeDW7YrusPzEnc2KJIptzfdxR4F.png',
          displayPriority: 5,
        ),
      ],
    ),
    71912: const WatchProvidersPl(
      link: 'https://www.themoviedb.org/tv/71912-the-witcher/watch?locale=PL',
      flatrate: [
        WatchProviderInfo(
          providerId: 8,
          providerName: 'Netflix',
          logoPath: '/gkBLKY6aHLKHmlyUlZW21l6hW4X.png',
          displayPriority: 1,
        ),
      ],
    ),
    66732: const WatchProvidersPl(
      link: 'https://www.themoviedb.org/tv/66732-stranger-things/watch?locale=PL',
      flatrate: [
        WatchProviderInfo(
          providerId: 8,
          providerName: 'Netflix',
          logoPath: '/gkBLKY6aHLKHmlyUlZW21l6hW4X.png',
          displayPriority: 1,
        ),
      ],
    ),
    100088: const WatchProvidersPl(
      link: 'https://www.themoviedb.org/tv/100088-the-last-of-us/watch?locale=PL',
      flatrate: [
        WatchProviderInfo(
          providerId: 1899,
          providerName: 'Max',
          logoPath: '/726xnvmkuvv7jkz1byAdffROEX4.png',
          displayPriority: 2,
        ),
      ],
      rent: [
        WatchProviderInfo(
          providerId: 505,
          providerName: 'Player',
          logoPath: '/wabNWdlaAZ9q12V0FunKf8f57pS.png',
          displayPriority: 8,
        ),
      ],
    ),
    136315: const WatchProvidersPl(
      link: 'https://www.themoviedb.org/tv/136315-the-bear/watch?locale=PL',
      flatrate: [
        WatchProviderInfo(
          providerId: 337,
          providerName: 'Disney+',
          logoPath: '/iLCmLLMD70OxdD9URgc9pHUpwV.png',
          displayPriority: 3,
        ),
      ],
    ),
    95396: const WatchProvidersPl(
      link: 'https://www.themoviedb.org/tv/95396-severance/watch?locale=PL',
      flatrate: [
        WatchProviderInfo(
          providerId: 350,
          providerName: 'Apple TV+',
          logoPath: '/aeDW7YrusPzEnc2KJIptzfdxR4F.png',
          displayPriority: 5,
        ),
      ],
    ),
  };

  static const Map<int, List<CastMember>> _demoCredits = {
    1396: [
      CastMember(id: 17419, name: 'Bryan Cranston', character: 'Walter White'),
      CastMember(id: 84497, name: 'Aaron Paul', character: 'Jesse Pinkman'),
      CastMember(id: 134531, name: 'Anna Gunn', character: 'Skyler White'),
    ],
    71912: [
      CastMember(id: 73968, name: 'Henry Cavill', character: 'Geralt z Rivii'),
      CastMember(id: 1621690, name: 'Anya Chalotra', character: 'Yennefer'),
      CastMember(id: 2158104, name: 'Freya Allan', character: 'Ciri'),
    ],
    66732: [
      CastMember(id: 1356210, name: 'Millie Bobby Brown', character: 'Jedenastka'),
      CastMember(id: 1253360, name: 'Finn Wolfhard', character: 'Mike Wheeler'),
      CastMember(id: 35029, name: 'David Harbour', character: 'Jim Hopper'),
    ],
    100088: [
      CastMember(id: 1253360, name: 'Pedro Pascal', character: 'Joel Miller'),
      CastMember(id: 1477961, name: 'Bella Ramsey', character: 'Ellie'),
    ],
    136315: [
      CastMember(id: 109127, name: 'Jeremy Allen White', character: 'Carmy Berzatto'),
      CastMember(id: 1753827, name: 'Ayo Edebiri', character: 'Sydney Adamu'),
      CastMember(id: 112078, name: 'Ebon Moss-Bachrach', character: 'Richie Jerimovich'),
    ],
    95396: [
      CastMember(id: 36801, name: 'Adam Scott', character: 'Mark Scout'),
      CastMember(id: 129104, name: 'Britt Lower', character: 'Helly R.'),
      CastMember(id: 1241, name: 'John Turturro', character: 'Irving Bailiff'),
    ],
  };

  static const Map<int, List<SeriesVideo>> _demoVideos = {
    1396: [
      SeriesVideo(
        key: 'HhesaQXLuRY',
        name: 'Breaking Bad — Oficjalny zwiastun',
        site: 'YouTube',
        type: 'Trailer',
        official: true,
        iso6391: 'pl',
      ),
    ],
    71912: [
      SeriesVideo(
        key: 'ndl1W4ltcmg',
        name: 'Wiedźmin — Oficjalny zwiastun',
        site: 'YouTube',
        type: 'Trailer',
        official: true,
        iso6391: 'pl',
      ),
    ],
    66732: [
      SeriesVideo(
        key: 'b9EkMc79ZSU',
        name: 'Stranger Things — Oficjalny zwiastun',
        site: 'YouTube',
        type: 'Trailer',
        official: true,
        iso6391: 'en',
      ),
    ],
    100088: [
      SeriesVideo(
        key: 'uLtkt8BonwM',
        name: 'The Last of Us — Oficjalny zwiastun',
        site: 'YouTube',
        type: 'Trailer',
        official: true,
        iso6391: 'pl',
      ),
    ],
    136315: [
      SeriesVideo(
        key: 'y-cqqAJIXhs',
        name: 'The Bear — Zwiastun',
        site: 'YouTube',
        type: 'Trailer',
        official: true,
        iso6391: 'en',
      ),
    ],
    95396: [
      SeriesVideo(
        key: 'xEQP4VVuyrY',
        name: 'Severance — Oficjalny zwiastun',
        site: 'YouTube',
        type: 'Trailer',
        official: true,
        iso6391: 'en',
      ),
    ],
  };

  static const Map<int, List<SeriesReview>> _demoReviews = {
    1396: [
      SeriesReview(
        id: 'demo-pl-1',
        author: 'KamilNowak',
        rating: 10.0,
        createdAt: '2026-02-14T18:30:00Z',
        language: 'pl',
        content:
            'Jeden z najlepiej napisanych seriali w historii telewizji. Przemiana Waltera White’a z nieśmiałego nauczyciela chemii w bezwzględnego Heisenberga jest poprowadzona z chirurgiczną precyzją. Każdy sezon podnosi stawkę, a zdjęcia, montaż i muzyka budują niesamowite napięcie aż do genialnego finału.',
      ),
      SeriesReview(
        id: 'demo-en-1',
        author: 'CinemaBuff99',
        rating: 9.0,
        createdAt: '2025-11-03T12:15:00Z',
        language: 'en',
        content:
            'Masterclass in character development and pacing. Bryan Cranston and Aaron Paul deliver unforgettable performances across all five seasons.',
      ),
    ],
    100088: [
      SeriesReview(
        id: 'demo-tlou-1',
        author: 'AnnaK',
        rating: 9.0,
        createdAt: '2026-04-20T20:10:00Z',
        language: 'pl',
        content:
            'Świetna adaptacja gry — klimat postapo, relacja Joela i Ellie oraz scenografia stoją na filmowym poziomie. Trzeci odcinek pierwszego sezonu to absolutne mistrzostwo narracji.',
      ),
    ],
  };

  static List<TvSeries> _buildDemoSeries() => [
        const TvSeries(
          id: 1396,
          title: 'Breaking Bad',
          overview:
              'Nauczyciel chemii z New Mexico dowiaduje się, że ma raka płuc i zaczyna produkować metamfetaminę, aby zabezpieczyć rodzinę.',
          firstAirDate: '2008-01-20',
          voteAverage: 8.9,
          totalEpisodes: 62,
          status: 'Ended',
          episodeRunTime: [47],
          genreIds: [18, 80],
          genres: [
            TvGenre(id: 18, name: 'Dramat'),
            TvGenre(id: 80, name: 'Kryminał'),
          ],
          seasons: [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 7),
            SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 13),
            SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 13),
            SeasonSummary(seasonNumber: 4, name: 'Sezon 4', episodeCount: 13),
            SeasonSummary(seasonNumber: 5, name: 'Sezon 5', episodeCount: 16),
          ],
        ),
        TvSeries(
          id: 71912,
          title: 'Wiedźmin',
          overview:
              'Geralt z Rivii, zmutowany łowca potworów, szuka swojego miejsca w świecie, gdzie ludzie bywają gorsi od bestii.',
          firstAirDate: '2019-12-20',
          voteAverage: 8.0,
          totalEpisodes: 24,
          status: 'Returning Series',
          episodeRunTime: const [60],
          genreIds: const [10765, 18],
          genres: const [
            TvGenre(id: 10765, name: 'Sci-Fi i Fantasy'),
            TvGenre(id: 18, name: 'Dramat'),
          ],
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 4,
            episodeNumber: 1,
            name: 'Nowy rozdział',
            overview: 'Geralt wyrusza na południe w poszukiwaniu Ciri.',
            airDate: _formatDateOffset(3),
          ),
          seasons: const [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 8),
            SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 8),
            SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 8),
          ],
        ),
        TvSeries(
          id: 66732,
          title: 'Stranger Things',
          overview:
              'Zniknięcie chłopca w małym miasteczku Hawkins ujawnia tajne eksperymenty i nadprzyrodzone siły.',
          firstAirDate: '2016-07-15',
          voteAverage: 8.6,
          totalEpisodes: 34,
          status: 'Returning Series',
          episodeRunTime: const [55],
          genreIds: const [10765, 9648],
          genres: const [
            TvGenre(id: 10765, name: 'Sci-Fi i Fantasy'),
            TvGenre(id: 9648, name: 'Tajemnica'),
          ],
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 5,
            episodeNumber: 1,
            name: 'Rozdział pierwszy: Odsiecz',
            overview: 'Hawkins przygotowuje się do ostatecznej konfrontacji.',
            airDate: _formatDateOffset(7),
          ),
          seasons: const [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 8),
            SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 9),
            SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 8),
            SeasonSummary(seasonNumber: 4, name: 'Sezon 4', episodeCount: 9),
          ],
        ),
        TvSeries(
          id: 100088,
          title: 'The Last of Us',
          overview:
              'Dwadzieścia lat po zniszczeniu współczesnej cywilizacji ocalały Joel otrzymuje zadanie wyprowadzenia 14-letniej Ellie ze strefy kwarantanny.',
          firstAirDate: '2023-01-15',
          voteAverage: 8.6,
          totalEpisodes: 16,
          status: 'Returning Series',
          episodeRunTime: const [58],
          genreIds: const [18, 10765],
          genres: const [
            TvGenre(id: 18, name: 'Dramat'),
            TvGenre(id: 10765, name: 'Sci-Fi i Fantasy'),
          ],
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 2,
            episodeNumber: 4,
            name: 'Droga przez ruiny',
            overview: 'Ellie i Joel stawiają czoła nowym zagrożeniom.',
            airDate: _formatDateOffset(0),
          ),
          seasons: const [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 9),
            SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 7),
          ],
        ),
        TvSeries(
          id: 136315,
          title: 'The Bear',
          overview:
              'Młody szef kuchni z prestiżowych restauracji wraca do Chicago, by poprowadzić rodzinny bar z kanapkami.',
          firstAirDate: '2022-06-23',
          voteAverage: 8.5,
          totalEpisodes: 28,
          status: 'Returning Series',
          episodeRunTime: const [32],
          genreIds: const [18, 35],
          genres: const [
            TvGenre(id: 18, name: 'Dramat'),
            TvGenre(id: 35, name: 'Komedia'),
          ],
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 4,
            episodeNumber: 2,
            name: 'Serwis',
            overview: 'Zespół próbuje utrzymać tempo w zatłoczony piątkowy wieczór.',
            airDate: _formatDateOffset(1),
          ),
          seasons: const [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 8),
            SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 10),
            SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 10),
          ],
        ),
        TvSeries(
          id: 95396,
          title: 'Severance',
          overview:
              'Pracownicy korporacji Lumon Industries przechodzą zabieg rozdzielenia wspomnień z pracy i życia prywatnego.',
          firstAirDate: '2022-02-18',
          voteAverage: 8.4,
          totalEpisodes: 19,
          status: 'Returning Series',
          episodeRunTime: const [48],
          genreIds: const [18, 10765, 9648],
          genres: const [
            TvGenre(id: 18, name: 'Dramat'),
            TvGenre(id: 10765, name: 'Sci-Fi i Fantasy'),
            TvGenre(id: 9648, name: 'Tajemnica'),
          ],
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 2,
            episodeNumber: 10,
            name: 'Chłodny port',
            overview: 'Tajemnice działu rafinacji makrodanych wychodzą na jaw.',
            airDate: _formatDateOffset(14),
          ),
          seasons: const [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 9),
            SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 10),
          ],
        ),
      ];
}
