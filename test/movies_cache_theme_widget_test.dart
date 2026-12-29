import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/screens/my_list_screen.dart';
import 'package:serial_tracker/screens/search_screen.dart';
import 'package:serial_tracker/services/home_widget_service.dart';
import 'package:serial_tracker/services/theme_settings.dart';
import 'package:serial_tracker/services/tmdb_cache.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Movie models & TmdbService movie endpoints', () {
    test('WatchedMovie serializes and deserializes with backward compatibility',
        () {
      final movie = WatchedMovie(
        movieId: 550,
        title: 'Podziemny krąg',
        posterPath: '/fightclub.jpg',
        releaseDate: '1999-10-15',
        runtime: 139,
        status: MovieStatus.watched,
        userRating: 9,
        updatedAt: '2026-12-20T10:00:00.000Z',
      );

      final json = movie.toJson();
      final decoded = WatchedMovie.fromJson(json);

      expect(decoded.movieId, 550);
      expect(decoded.title, 'Podziemny krąg');
      expect(decoded.runtime, 139);
      expect(decoded.status, MovieStatus.watched);
      expect(decoded.isWatched, isTrue);
      expect(decoded.userRating, 9);
      expect(decoded.parsedUpdatedAt, isNotNull);

      // Minimal legacy JSON without optional fields
      final minimal = WatchedMovie.fromJson(const {
        'movieId': 123,
        'title': 'Minimalny film',
      });
      expect(minimal.status, MovieStatus.planToWatch);
      expect(minimal.userRating, isNull);
      expect(minimal.runtime, isNull);
    });

    test('TmdbService demo mode returns movies, genres, details and reviews',
        () async {
      final tmdb = TmdbService(apiKeyOverride: '');
      expect(tmdb.hasApiKey, isFalse);

      final trending = await tmdb.getTrendingMovies();
      expect(trending, isNotEmpty);

      final search = await tmdb.searchMovies('Diuna');
      expect(search.any((m) => m.title.contains('Diuna')), isTrue);

      final genres = await tmdb.getMovieGenres();
      expect(genres, isNotEmpty);

      final details = await tmdb.getMovieDetails(trending.first.id);
      expect(details.runtime, greaterThan(0));

      final reviews = await tmdb.getMovieReviews(trending.first.id);
      expect(reviews, isNotEmpty);
    });

    test('TmdbService parses live movie details and reviews from HTTP',
        () async {
      final mockClient = MockClient((request) async {
        const utf8Headers = {'content-type': 'application/json; charset=utf-8'};
        if (request.url.path.endsWith('/movie/693134')) {
          return http.Response(
            jsonEncode({
              'id': 693134,
              'title': 'Diuna: Część druga',
              'overview': 'Paul Atryda jednoczy się z Fremenami.',
              'poster_path': '/diuna2.jpg',
              'release_date': '2024-02-28',
              'vote_average': 8.3,
              'runtime': 166,
              'genres': [
                {'id': 878, 'name': 'Sci-Fi'},
              ],
            }),
            200,
            headers: utf8Headers,
          );
        }
        if (request.url.path.endsWith('/movie/693134/reviews')) {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'id': 'rev1',
                  'author': 'Marek',
                  'content': 'Świetne kino sci-fi!',
                  'created_at': '2024-03-01T12:00:00Z',
                  'author_details': {'rating': 9.0},
                },
              ],
            }),
            200,
            headers: utf8Headers,
          );
        }
        return http.Response('{}', 404);
      });

      final tmdb = TmdbService(apiKeyOverride: 'test-key', client: mockClient);
      final details = await tmdb.getMovieDetails(693134);
      expect(details.title, 'Diuna: Część druga');
      expect(details.runtime, 166);
      expect(details.genres.map((g) => g.name), contains('Sci-Fi'));

      final reviews = await tmdb.getMovieReviews(693134);
      expect(reviews, hasLength(1));
      expect(reviews.first.author, 'Marek');
    });
  });

  group('WatchStorage movies & combined stats', () {
    test('stores movies and computes Seriale vs Filmy watch time stats',
        () async {
      final storage = WatchStorage();
      await storage.load();

      const tvSeries = TvSeries(
        id: 1,
        title: 'Serial Testowy',
        overview: '',
        episodeRunTime: [50],
        seasons: [
          SeasonSummary(
            seasonNumber: 1,
            name: 'Sezon 1',
            episodeCount: 10,
          ),
        ],
      );
      await storage.addToList(tvSeries);
      await storage.toggleEpisode(
        tvSeries,
        const Episode(
          seasonNumber: 1,
          episodeNumber: 1,
          name: 'Pilot',
          runtime: 50,
        ),
      );
      await storage.toggleEpisode(
        tvSeries,
        const Episode(
          seasonNumber: 1,
          episodeNumber: 2,
          name: 'Odcinek 2',
          runtime: 60,
        ),
      );
      await storage.setSeriesRating(tvSeries, 8);

      const movie = Movie(
        id: 500,
        title: 'Incepcja',
        overview: 'Sen we śnie',
        runtime: 148,
        voteAverage: 8.8,
      );
      await storage.addMovieToList(movie, status: MovieStatus.watched);
      await storage.setMovieRating(movie, 10);

      expect(storage.totalSeriesWatchedMinutes, 110);
      expect(storage.totalMoviesWatchedMinutes, 148);
      expect(storage.totalWatchedMinutes, 258);
      expect(storage.watchedMoviesCount, 1);
      expect(storage.averageUserRating, 9.0);

      // Verify persistence across reload
      final reloaded = WatchStorage();
      await reloaded.load();
      expect(reloaded.getMovie(500)?.isWatched, isTrue);
      expect(reloaded.getMovie(500)?.userRating, 10);
    });
  });

  group('TmdbCache offline fallback', () {
    test('returns fresh cache before TTL and falls back to expired when offline',
        () async {
      final cache = TmdbCache();
      await cache.put('tv_1', {'id': 1, 'name': 'Wiedźmin'});

      final fresh = await cache.get('tv_1', ttl: const Duration(hours: 6));
      expect(fresh?['name'], 'Wiedźmin');

      // With zero TTL, normal get misses, but allowExpired returns cached entry.
      final missed = await cache.get('tv_1', ttl: Duration.zero);
      expect(missed, isNull);

      final stale = await cache.get(
        'tv_1',
        ttl: Duration.zero,
        allowExpired: true,
      );
      expect(stale?['name'], 'Wiedźmin');

      cache.markOfflineFallback();
      expect(cache.isUsingOfflineCache.value, isTrue);
      cache.markOnline();
      expect(cache.isUsingOfflineCache.value, isFalse);

      await cache.clearAll();
      final afterClear = await cache.get(
        'tv_1',
        ttl: const Duration(hours: 6),
        allowExpired: true,
      );
      expect(afterClear, isNull);
    });
  });

  group('ThemeSettings', () {
    test('persists theme choice including AMOLED pure black and dynamic colors',
        () async {
      final settings = ThemeSettings();
      await settings.load();
      expect(settings.themeChoice, AppThemeChoice.dark);
      expect(settings.dynamicPosterColors, isTrue);

      await settings.setThemeChoice(AppThemeChoice.amoled);
      await settings.setDynamicPosterColors(false);

      expect(settings.themeMode, ThemeMode.dark);
      expect(settings.isAmoled, isTrue);
      final darkTheme = settings.buildDarkTheme();
      expect(darkTheme.scaffoldBackgroundColor, Colors.black);

      final reloaded = ThemeSettings();
      await reloaded.load();
      expect(reloaded.themeChoice, AppThemeChoice.amoled);
      expect(reloaded.dynamicPosterColors, isFalse);
    });
  });

  group('HomeWidgetService', () {
    test('builds payload with top 3 watching series and nearest premiere', () {
      final now = DateTime(2026, 5, 10);
      final series = [
        WatchedSeries(
          seriesId: 1,
          title: 'Alfa',
          totalEpisodes: 8,
          watchedKeys: const {'1_1'},
          seasonEpisodeCounts: const {1: 8},
          updatedAt: '2026-05-09T10:00:00.000Z',
          nextEpisodeToAir: const NextEpisodeInfo(
            seasonNumber: 1,
            episodeNumber: 5,
            name: 'Odcinek 5',
            airDate: '2026-05-12',
          ),
        ),
        WatchedSeries(
          seriesId: 2,
          title: 'Beta',
          totalEpisodes: 10,
          watchedKeys: const {'1_1', '1_2'},
          seasonEpisodeCounts: const {1: 10},
          updatedAt: '2026-05-10T08:00:00.000Z',
        ),
        WatchedSeries(
          seriesId: 3,
          title: 'Gamma',
          totalEpisodes: 4,
          watchedKeys: const {'1_1', '1_2', '1_3', '1_4'},
          seasonEpisodeCounts: const {1: 4},
        ),
      ];

      final payload = HomeWidgetService.buildPayload(series, now: now);
      expect(payload.watchingItems, hasLength(2));
      // Most recently updated comes first
      expect(payload.watchingItems.first.title, 'Beta');
      expect(payload.watchingItems.first.nextEpisodeCode, 'S01E03');
      expect(payload.watchingItems[1].title, 'Alfa');
      expect(payload.watchingItems[1].nextEpisodeCode, 'S01E02');
      expect(payload.nextPremiereLabel, contains('Alfa'));
      expect(payload.nextPremiereLabel, contains('za 2 dni'));
    });
  });

  group('MyListScreen search, sorting, collapsible filters & movies', () {
    testWidgets(
      'supports 2-tab Seriale/Filmy split, Grid view, quick movie watched + Undo, and local search',
      (tester) async {
        final storage = WatchStorage();
        await storage.load();
        await storage.addToList(
          const TvSeries(
            id: 10,
            title: 'Breaking Bad',
            overview: '',
          ),
        );
        await storage.addMovieToList(
          const Movie(
            id: 200,
            title: 'Interstellar',
            overview: '',
            runtime: 169,
          ),
          status: MovieStatus.planToWatch,
        );

        final tmdb = TmdbService(apiKeyOverride: '');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MyListScreen(
                tmdb: tmdb,
                storage: storage,
                onGoToSearch: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Starts on Seriale tab showing only Breaking Bad
        expect(find.text('Seriale (1)'), findsOneWidget);
        expect(find.text('Filmy (1)'), findsOneWidget);
        expect(find.text('Breaking Bad'), findsOneWidget);
        expect(find.text('Interstellar'), findsNothing);

        // Collapse filters panel
        expect(find.text('Grupuj wg platformy'), findsOneWidget);
        await tester.tap(find.text('Filtry'));
        await tester.pumpAndSettle();
        expect(find.text('Grupuj wg platformy'), findsNothing);

        // Switch to Filmy tab
        await tester.tap(find.text('Filmy (1)'));
        await tester.pumpAndSettle();
        expect(find.text('Interstellar'), findsOneWidget);
        expect(find.text('Breaking Bad'), findsNothing);

        // Quick mark movie as watched + Undo via SnackBar
        await tester.tap(find.text('Obejrzany'));
        await tester.pumpAndSettle();
        expect(storage.getMovie(200)?.isWatched, isTrue);
        expect(find.text('Cofnij'), findsOneWidget);

        await tester.tap(find.text('Cofnij'));
        await tester.pumpAndSettle();
        expect(storage.getMovie(200)?.isWatched, isFalse);

        // Toggle Grid view and verify GridView renders movie poster card
        await tester.tap(find.byTooltip('Widok siatki plakatów'));
        await tester.pumpAndSettle();
        expect(find.byType(GridView), findsOneWidget);
        expect(find.text('Interstellar'), findsOneWidget);

        // Local search filters by title
        await tester.enterText(find.byType(TextField), 'Inter');
        await tester.pumpAndSettle();
        expect(find.text('Interstellar'), findsOneWidget);
      },
    );
  });

  group('SearchScreen Seriale / Filmy toggle', () {
    testWidgets('switches between Seriale and Filmy in demo mode',
        (tester) async {
      final storage = WatchStorage();
      await storage.load();
      final tmdb = TmdbService(apiKeyOverride: '');

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SearchScreen(
              tmdb: tmdb,
              storage: storage,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Seriale'), findsOneWidget);
      expect(find.text('Filmy'), findsOneWidget);

      await tester.tap(find.text('Filmy'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Diuna'), findsWidgets);
    });
  });
}
