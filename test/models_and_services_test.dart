import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SeriesStatus & models', () {
    test('SeriesStatus labels and storage keys round-trip', () {
      expect(SeriesStatus.watching.labelPl, 'W trakcie');
      expect(SeriesStatus.planToWatch.labelPl, 'Do obejrzenia');
      expect(SeriesStatus.completed.labelPl, 'Ukończone');
      expect(SeriesStatus.waitingForNewSeason.labelPl, 'Czekam na nowy sezon');
      expect(SeriesStatus.dropped.labelPl, 'Porzucone');

      for (final status in SeriesStatus.values) {
        expect(SeriesStatus.fromStorageKey(status.storageKey), status);
      }
      expect(SeriesStatus.fromStorageKey('unknown'), isNull);
      expect(SeriesStatus.fromStorageKey(null), isNull);
    });

    test('WatchProvidersPl deduplicates and orders unique providers', () {
      const providers = WatchProvidersPl(
        link: 'https://www.themoviedb.org/tv/1/watch?locale=PL',
        flatrate: [
          WatchProviderInfo(
            providerId: 1899,
            providerName: 'Max',
            logoPath: '/max.png',
            displayPriority: 5,
          ),
          WatchProviderInfo(
            providerId: 8,
            providerName: 'Netflix',
            logoPath: '/netflix.png',
            displayPriority: 1,
          ),
        ],
        rent: [
          WatchProviderInfo(
            providerId: 8,
            providerName: 'Netflix',
            logoPath: '/netflix.png',
            displayPriority: 1,
          ),
          WatchProviderInfo(
            providerId: 505,
            providerName: 'Player',
            logoPath: '/player.png',
            displayPriority: 2,
          ),
        ],
        buy: [
          WatchProviderInfo(
            providerId: 350,
            providerName: 'Apple TV+',
            logoPath: '/apple.png',
            displayPriority: 1,
          ),
        ],
      );

      expect(providers.hasAny, isTrue);
      expect(providers.hasProvider(8), isTrue);
      expect(providers.hasProvider(505), isTrue);
      expect(providers.hasProvider(350), isTrue);
      expect(providers.hasProvider(999), isFalse);
      expect(
        providers.allUniqueProviders.map((p) => p.providerId).toList(),
        [8, 1899, 505, 350],
      );
      expect(
        providers.flatrate.last.logoUrl,
        'https://image.tmdb.org/t/p/w185/netflix.png',
      );
      expect(WatchProvidersPl.empty.hasAny, isFalse);
    });

    test('NextEpisodeInfo, CastMember, SeriesVideo, and TvSeries parsing', () {
      final next = NextEpisodeInfo.fromTmdbJson({
        'season_number': 2,
        'episode_number': 5,
        'name': 'Finał',
        'overview': 'Opis odcinka',
        'air_date': '2026-05-10',
      });
      expect(next.code, 'S02E05');
      expect(next.parsedAirDate, DateTime(2026, 5, 10));

      final cast = CastMember.fromTmdbJson({
        'id': 42,
        'name': 'Jan Kowalski',
        'character': 'Bohater',
        'profile_path': '/actor.jpg',
      });
      expect(cast.profileUrl, 'https://image.tmdb.org/t/p/w185/actor.jpg');

      final ytVideo = SeriesVideo.fromTmdbJson({
        'key': 'abc123',
        'name': 'Zwiastun',
        'site': 'YouTube',
        'type': 'Trailer',
        'official': true,
        'iso_639_1': 'pl',
      });
      expect(
        ytVideo.youtubeUri,
        Uri.parse('https://www.youtube.com/watch?v=abc123'),
      );

      final vimeoVideo = SeriesVideo.fromTmdbJson({
        'key': '999',
        'name': 'Teaser',
        'site': 'Vimeo',
        'type': 'Teaser',
      });
      expect(vimeoVideo.youtubeUri, isNull);

      final series = TvSeries.fromTmdbJson({
        'id': 71912.0,
        'name': 'Wiedźmin',
        'overview': 'Fantasy',
        'number_of_episodes': 24,
        'status': 'Returning Series',
        'genres': [
          {'id': 10765, 'name': 'Sci-Fi i Fantasy'},
          {'id': 18, 'name': 'Dramat'},
        ],
        'next_episode_to_air': {
          'season_number': 4,
          'episode_number': 1,
          'name': 'Start',
          'air_date': '2027-01-01',
        },
        'seasons': [
          {'season_number': 0, 'name': 'Specials', 'episode_count': 2},
          {'season_number': 1, 'name': 'Sezon 1', 'episode_count': 8},
        ],
      });
      expect(series.id, 71912);
      expect(series.status, 'Returning Series');
      expect(series.genreIds, [10765, 18]);
      expect(series.genres.length, 2);
      expect(series.nextEpisodeToAir?.code, 'S04E01');
      expect(series.seasons.length, 1);
    });
  });

  group('WatchedSeries serialization & effectiveStatus', () {
    test('deserializes legacy document cleanly with defaults', () {
      final legacy = WatchedSeries.fromJson({
        'seriesId': 1396.0,
        'title': 'Breaking Bad',
        'totalEpisodes': 62,
        'watchedKeys': ['1_1', '1_2'],
        'seasonEpisodeCounts': {'1': 7, '2': 13},
      });

      expect(legacy.seriesId, 1396);
      expect(legacy.title, 'Breaking Bad');
      expect(legacy.totalEpisodes, 62);
      expect(legacy.watchedKeys, {'1_1', '1_2'});
      expect(legacy.seasonEpisodeCounts, {1: 7, 2: 13});
      expect(legacy.manualStatus, isNull);
      expect(legacy.tmdbStatus, isNull);
      expect(legacy.nextEpisodeToAir, isNull);
      expect(legacy.watchProvidersPl, isNull);
      expect(legacy.notificationsEnabled, isTrue);
      expect(legacy.providersUpdatedAt, isNull);
      expect(legacy.effectiveStatus, SeriesStatus.watching);
    });

    test('round-trips full WatchedSeries JSON including nested metadata', () {
      const original = WatchedSeries(
        seriesId: 100088,
        title: 'The Last of Us',
        posterPath: '/poster.jpg',
        totalEpisodes: 16,
        watchedKeys: {'1_1'},
        seasonEpisodeCounts: {1: 9, 2: 7},
        manualStatus: SeriesStatus.dropped,
        tmdbStatus: 'Returning Series',
        nextEpisodeToAir: NextEpisodeInfo(
          seasonNumber: 2,
          episodeNumber: 2,
          name: 'Następny',
          overview: 'Opis',
          airDate: '2026-12-30',
        ),
        watchProvidersPl: WatchProvidersPl(
          link: 'https://www.themoviedb.org/tv/100088/watch?locale=PL',
          flatrate: [
            WatchProviderInfo(
              providerId: 1899,
              providerName: 'Max',
              logoPath: '/max.png',
              displayPriority: 2,
            ),
          ],
          rent: [
            WatchProviderInfo(
              providerId: 505,
              providerName: 'Player',
              logoPath: '/player.png',
              displayPriority: 8,
            ),
          ],
        ),
        notificationsEnabled: false,
        providersUpdatedAt: '2026-12-29T00:00:00.000Z',
      );

      final json = jsonDecode(jsonEncode(original.toJson()))
          as Map<String, dynamic>;
      final decoded = WatchedSeries.fromJson(json);

      expect(decoded.seriesId, original.seriesId);
      expect(decoded.title, original.title);
      expect(decoded.posterPath, original.posterPath);
      expect(decoded.totalEpisodes, original.totalEpisodes);
      expect(decoded.watchedKeys, original.watchedKeys);
      expect(decoded.seasonEpisodeCounts, original.seasonEpisodeCounts);
      expect(decoded.manualStatus, SeriesStatus.dropped);
      expect(decoded.tmdbStatus, 'Returning Series');
      expect(decoded.nextEpisodeToAir?.code, 'S02E02');
      expect(decoded.nextEpisodeToAir?.airDate, '2026-12-30');
      expect(decoded.watchProvidersPl?.hasProvider(1899), isTrue);
      expect(decoded.watchProvidersPl?.rent.first.providerName, 'Player');
      expect(decoded.notificationsEnabled, isFalse);
      expect(decoded.providersUpdatedAt, '2026-12-29T00:00:00.000Z');
    });

    test('computes all 5 effectiveStatus values and clears manualStatus', () {
      const base = WatchedSeries(
        seriesId: 1,
        title: 'Test',
        totalEpisodes: 2,
        watchedKeys: {},
        seasonEpisodeCounts: {1: 2},
      );
      expect(base.effectiveStatus, SeriesStatus.planToWatch);

      final watching = base.copyWith(watchedKeys: {'1_1'});
      expect(watching.effectiveStatus, SeriesStatus.watching);

      final completedEnded = base.copyWith(
        watchedKeys: {'1_1', '1_2'},
        tmdbStatus: 'Ended',
      );
      expect(completedEnded.effectiveStatus, SeriesStatus.completed);

      final waitingReturning = completedEnded.copyWith(
        tmdbStatus: 'Returning Series',
      );
      expect(
        waitingReturning.effectiveStatus,
        SeriesStatus.waitingForNewSeason,
      );

      final waitingNextEp = completedEnded.copyWith(
        nextEpisodeToAir: const NextEpisodeInfo(
          seasonNumber: 2,
          episodeNumber: 1,
          name: 'Premiera',
        ),
      );
      expect(waitingNextEp.effectiveStatus, SeriesStatus.waitingForNewSeason);

      final dropped = watching.copyWith(manualStatus: SeriesStatus.dropped);
      expect(dropped.effectiveStatus, SeriesStatus.dropped);

      final cleared = dropped.copyWith(clearManualStatus: true);
      expect(cleared.manualStatus, isNull);
      expect(cleared.effectiveStatus, SeriesStatus.watching);
    });
  });

  group('TmdbService demo mode', () {
    final tmdb = TmdbService(apiKeyOverride: '');

    test('hasApiKey is false and all demo endpoints return data', () async {
      expect(tmdb.hasApiKey, isFalse);

      final popular = await tmdb.getPopularSeries();
      expect(popular.length, 6);

      final trending = await tmdb.getTrendingSeries();
      expect(trending.length, 6);

      final topRated = await tmdb.getTopRatedSeries();
      expect(topRated.first.id, 1396); // Breaking Bad (8.9)

      final genres = await tmdb.getGenres();
      expect(genres.any((g) => g.id == 18), isTrue);

      final providers = await tmdb.getWatchProvidersPl(100088);
      expect(providers.hasProvider(1899), isTrue);
      expect(providers.link, isNotNull);

      final netflixSciFi = await tmdb.discoverSeries(
        watchProviderId: 8,
        genreId: 10765,
      );
      expect(netflixSciFi.map((s) => s.id).toSet(), {71912, 66732});

      final credits = await tmdb.getSeriesCredits(1396);
      expect(credits, isNotEmpty);
      expect(credits.first.name, 'Bryan Cranston');

      final videos = await tmdb.getSeriesVideos(71912);
      expect(videos, isNotEmpty);
      expect(videos.first.youtubeUri, isNotNull);

      final recs = await tmdb.getSeriesRecommendations(1396);
      expect(recs.any((s) => s.id == 1396), isFalse);
      expect(recs.length, 5);

      final tlou = await tmdb.getSeriesDetails(100088);
      expect(tlou.nextEpisodeToAir?.parsedAirDate, isNotNull);
    });
  });

  group('TmdbService mocked HTTP client', () {
    test('uses expected endpoints and PL query parameters', () async {
      final requestedUris = <Uri>[];
      final client = MockClient((request) async {
        requestedUris.add(request.url);
        if (request.url.path.endsWith('/discover/tv')) {
          return http.Response(jsonEncode({'results': []}), 200);
        }
        if (request.url.path.endsWith('/watch/providers')) {
          return http.Response(
            jsonEncode({
              'results': {
                'PL': {
                  'link': 'https://www.themoviedb.org/tv/10/watch?locale=PL',
                  'flatrate': [
                    {
                      'provider_id': 8,
                      'provider_name': 'Netflix',
                      'logo_path': '/n.png',
                      'display_priority': 1,
                    }
                  ],
                },
              },
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/trending/tv/week')) {
          return http.Response(jsonEncode({'results': []}), 200);
        }
        if (request.url.path.endsWith('/tv/top_rated')) {
          return http.Response(jsonEncode({'results': []}), 200);
        }
        if (request.url.path.endsWith('/genre/tv/list')) {
          return http.Response(jsonEncode({'genres': []}), 200);
        }
        if (request.url.path.endsWith('/recommendations')) {
          return http.Response(jsonEncode({'results': []}), 200);
        }
        if (request.url.path.endsWith('/credits')) {
          final cast = List.generate(
            20,
            (i) => {
              'id': i + 1,
              'name': 'Actor ${20 - i}',
              'character': 'Role $i',
              'order': 20 - i,
            },
          );
          return http.Response(jsonEncode({'cast': cast}), 200);
        }
        return http.Response('{}', 404);
      });

      final tmdb = TmdbService(client: client, apiKeyOverride: 'TEST_KEY');

      await tmdb.discoverSeries(watchProviderId: 8, genreId: 18);
      final discoverUri = requestedUris.last;
      expect(discoverUri.path, '/3/discover/tv');
      expect(discoverUri.queryParameters['api_key'], 'TEST_KEY');
      expect(discoverUri.queryParameters['language'], 'pl-PL');
      expect(discoverUri.queryParameters['watch_region'], 'PL');
      expect(discoverUri.queryParameters['with_watch_providers'], '8');
      expect(discoverUri.queryParameters['with_genres'], '18');
      expect(discoverUri.queryParameters['sort_by'], 'popularity.desc');

      final plProviders = await tmdb.getWatchProvidersPl(10);
      expect(requestedUris.last.path, '/3/tv/10/watch/providers');
      expect(plProviders.hasProvider(8), isTrue);
      expect(
        plProviders.link,
        'https://www.themoviedb.org/tv/10/watch?locale=PL',
      );

      await tmdb.getTrendingSeries();
      expect(requestedUris.last.path, '/3/trending/tv/week');
      expect(requestedUris.last.queryParameters['language'], 'pl-PL');

      await tmdb.getTopRatedSeries();
      expect(requestedUris.last.path, '/3/tv/top_rated');
      expect(requestedUris.last.queryParameters['language'], 'pl-PL');

      await tmdb.getGenres();
      expect(requestedUris.last.path, '/3/genre/tv/list');
      expect(requestedUris.last.queryParameters['language'], 'pl-PL');

      await tmdb.getSeriesRecommendations(10);
      expect(requestedUris.last.path, '/3/tv/10/recommendations');
      expect(requestedUris.last.queryParameters['language'], 'pl-PL');

      final credits = await tmdb.getSeriesCredits(10);
      expect(requestedUris.last.path, '/3/tv/10/credits');
      expect(credits.length, 15);
      expect(credits.first.name, 'Actor 1');
    });

    test('getWatchProvidersPl returns empty when PL entry is absent', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'results': {
              'US': {'flatrate': []},
            },
          }),
          200,
        );
      });

      final tmdb = TmdbService(client: client, apiKeyOverride: 'TEST_KEY');
      final providers = await tmdb.getWatchProvidersPl(99);
      expect(providers.hasAny, isFalse);
      expect(providers.link, isNull);
    });

    test('getSeriesVideos falls back from pl-PL to en-US when no trailer/teaser',
        () async {
      final languages = <String?>[];
      final client = MockClient((request) async {
        final lang = request.url.queryParameters['language'];
        languages.add(lang);
        if (lang == 'pl-PL') {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'key': 'pl_clip',
                  'name': 'Klip PL',
                  'site': 'YouTube',
                  'type': 'Clip',
                  'official': true,
                  'iso_639_1': 'pl',
                },
              ],
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'results': [
              {
                'key': 'en_teaser',
                'name': 'EN Teaser',
                'site': 'YouTube',
                'type': 'Teaser',
                'official': true,
                'iso_639_1': 'en',
              },
              {
                'key': 'en_trailer_unofficial',
                'name': 'Fan Trailer',
                'site': 'YouTube',
                'type': 'Trailer',
                'official': false,
                'iso_639_1': 'en',
              },
              {
                'key': 'en_trailer_official',
                'name': 'Official Trailer',
                'site': 'YouTube',
                'type': 'Trailer',
                'official': true,
                'iso_639_1': 'en',
              },
              {
                'key': 'vimeo_trailer',
                'name': 'Vimeo Trailer',
                'site': 'Vimeo',
                'type': 'Trailer',
                'official': true,
                'iso_639_1': 'en',
              },
            ],
          }),
          200,
        );
      });

      final tmdb = TmdbService(client: client, apiKeyOverride: 'TEST_KEY');
      final videos = await tmdb.getSeriesVideos(71912);

      expect(languages, ['pl-PL', 'en-US']);
      expect(
        videos.map((v) => v.key).toList(),
        ['en_trailer_official', 'en_trailer_unofficial', 'en_teaser', 'pl_clip'],
      );
    });
  });

  group('WatchStorage', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    const sampleSeries = TvSeries(
      id: 100088,
      title: 'The Last of Us',
      overview: 'Opis',
      totalEpisodes: 16,
      status: 'Returning Series',
      nextEpisodeToAir: NextEpisodeInfo(
        seasonNumber: 2,
        episodeNumber: 4,
        name: 'Droga',
        airDate: '2026-12-29',
      ),
      seasons: [
        SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 9),
        SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 7),
      ],
    );

    const sampleProviders = WatchProvidersPl(
      link: 'https://www.themoviedb.org/tv/100088/watch?locale=PL',
      flatrate: [
        WatchProviderInfo(
          providerId: 1899,
          providerName: 'Max',
          logoPath: '/max.png',
          displayPriority: 2,
        ),
      ],
    );

    test('supports addToList, status, notifications, and removeFromList',
        () async {
      final storage = WatchStorage();
      await storage.load();

      await storage.addToList(
        sampleSeries,
        watchProvidersPl: sampleProviders,
      );
      var item = storage.getSeries(sampleSeries.id);
      expect(item, isNotNull);
      expect(item!.watchedKeys, isEmpty);
      expect(item.effectiveStatus, SeriesStatus.planToWatch);
      expect(item.watchProvidersPl?.hasProvider(1899), isTrue);
      expect(item.providersUpdatedAt, isNotNull);
      expect(item.notificationsEnabled, isTrue);

      await storage.setSeriesStatus(sampleSeries.id, SeriesStatus.dropped);
      expect(storage.getSeries(sampleSeries.id)!.effectiveStatus,
          SeriesStatus.dropped);

      await storage.setSeriesStatus(sampleSeries.id, null);
      expect(storage.getSeries(sampleSeries.id)!.manualStatus, isNull);
      expect(storage.getSeries(sampleSeries.id)!.effectiveStatus,
          SeriesStatus.planToWatch);

      await storage.setSeriesNotificationsEnabled(sampleSeries.id, false);
      expect(storage.getSeries(sampleSeries.id)!.notificationsEnabled, isFalse);

      // Verify persistence across reload
      final reloaded = WatchStorage();
      await reloaded.load();
      final reloadedItem = reloaded.getSeries(sampleSeries.id);
      expect(reloadedItem, isNotNull);
      expect(reloadedItem!.notificationsEnabled, isFalse);
      expect(reloadedItem.watchProvidersPl?.hasProvider(1899), isTrue);

      await storage.removeFromList(sampleSeries.id);
      expect(storage.getSeries(sampleSeries.id), isNull);
    });

    test('toggleEpisode preserves metadata and keeps series when last unchecked',
        () async {
      final storage = WatchStorage();
      await storage.load();
      await storage.addToList(
        sampleSeries,
        status: SeriesStatus.watching,
        watchProvidersPl: sampleProviders,
      );
      await storage.setSeriesNotificationsEnabled(sampleSeries.id, false);

      const ep = Episode(seasonNumber: 1, episodeNumber: 1, name: 'Pilot');
      await storage.toggleEpisode(sampleSeries, ep);
      var item = storage.getSeries(sampleSeries.id)!;
      expect(item.watchedKeys, {'1_1'});
      expect(item.manualStatus, SeriesStatus.watching);
      expect(item.notificationsEnabled, isFalse);
      expect(item.watchProvidersPl?.hasProvider(1899), isTrue);
      expect(item.nextEpisodeToAir?.code, 'S02E04');

      // Uncheck last episode -> keep item on list
      await storage.toggleEpisode(sampleSeries, ep);
      item = storage.getSeries(sampleSeries.id)!;
      expect(item.watchedKeys, isEmpty);
      expect(item.manualStatus, SeriesStatus.watching);
      expect(item.notificationsEnabled, isFalse);
      expect(item.watchProvidersPl?.hasProvider(1899), isTrue);

      // Uncheck season -> keep item on list
      await storage.markSeasonWatched(sampleSeries, [ep], watched: true);
      expect(storage.getSeries(sampleSeries.id)!.watchedKeys, {'1_1'});
      await storage.markSeasonWatched(sampleSeries, [ep], watched: false);
      expect(storage.getSeries(sampleSeries.id), isNotNull);
      expect(storage.getSeries(sampleSeries.id)!.watchedKeys, isEmpty);
    });

    test('refreshSeriesFromTmdb updates details and providers in demo mode',
        () async {
      final storage = WatchStorage();
      final tmdb = TmdbService(apiKeyOverride: '');
      await storage.load();

      await storage.addToList(
        const TvSeries(
          id: 71912,
          title: 'Stary tytuł',
          overview: '',
        ),
      );
      await storage.refreshSeriesFromTmdb(71912, tmdb);

      final updated = storage.getSeries(71912)!;
      expect(updated.title, 'Wiedźmin');
      expect(updated.tmdbStatus, 'Returning Series');
      expect(updated.nextEpisodeToAir, isNotNull);
      expect(updated.watchProvidersPl?.hasProvider(8), isTrue);
      expect(updated.providersUpdatedAt, isNotNull);
    });
  });
}
