import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/screens/my_list_screen.dart';
import 'package:serial_tracker/screens/search_screen.dart';
import 'package:serial_tracker/screens/series_detail_screen.dart';
import 'package:serial_tracker/screens/stats_screen.dart';
import 'package:serial_tracker/services/episode_comments_service.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.indigo,
        brightness: Brightness.dark,
      ),
    ),
    home: Scaffold(body: child),
  );
}

Future<WatchStorage> _createStorage(List<WatchedSeries> seed) async {
  SharedPreferences.setMockInitialValues({
    if (seed.isNotEmpty)
      'watched_series_v1': jsonEncode(seed.map((e) => e.toJson()).toList()),
  });
  final storage = WatchStorage();
  await storage.load();
  return storage;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Duration formatting & watch time statistics', () {
    test('formatWatchDuration formats minutes, hours, and days cleanly', () {
      expect(formatWatchDuration(0), '0 min');
      expect(formatWatchDuration(45), '45 min');
      expect(formatWatchDuration(120), '2 godz.');
      expect(formatWatchDuration(870), '14 godz. 30 min');
      expect(formatWatchDuration(24 * 60, includeDays: true), '1 dzień');
      expect(
        formatWatchDuration(5 * 24 * 60 + 11 * 60, includeDays: true),
        '5 dni 11 godz.',
      );
    });

    test('WatchedSeries runtime fallback chain and legacy JSON compatibility',
        () {
      // Legacy document without new fields
      final legacy = WatchedSeries.fromJson({
        'seriesId': 42,
        'title': 'Legacy Show',
        'totalEpisodes': 10,
        'watchedKeys': ['1_1', '1_2'],
      });
      expect(legacy.userRating, isNull);
      expect(legacy.episodeRatings, isEmpty);
      expect(legacy.averageEpisodeRuntime, isNull);
      expect(legacy.episodeRuntimes, isEmpty);
      // 2 * 45 min default fallback
      expect(legacy.totalWatchedMinutes, 90);

      // With specific runtime + series average fallback
      final modern = legacy.copyWith(
        averageEpisodeRuntime: 50,
        episodeRuntimes: {'1_1': 62},
      );
      expect(modern.runtimeForEpisode('1_1'), 62);
      expect(modern.runtimeForEpisode('1_2'), 50);
      expect(modern.totalWatchedMinutes, 112);
    });

    test('WatchStorage aggregates total time, episodes, ratings, and ranking',
        () async {
      final storage = await _createStorage(const [
        WatchedSeries(
          seriesId: 1,
          title: 'Short Show',
          totalEpisodes: 4,
          watchedKeys: {'1_1', '1_2'},
          averageEpisodeRuntime: 30,
          userRating: 8,
        ),
        WatchedSeries(
          seriesId: 2,
          title: 'Long Show',
          totalEpisodes: 2,
          watchedKeys: {'1_1', '1_2'},
          tmdbStatus: 'Ended',
          averageEpisodeRuntime: 60,
          userRating: 10,
        ),
      ]);
      addTearDown(storage.dispose);

      expect(storage.totalWatchedMinutes, 180);
      expect(storage.totalWatchedEpisodes, 4);
      expect(storage.completedSeriesCount, 1);
      expect(storage.averageUserRating, 9.0);
      expect(
        storage.seriesByWatchTimeDesc.map((e) => e.title).toList(),
        ['Long Show', 'Short Show'],
      );
    });

    testWidgets('StatsScreen renders total watch time in days and ranking',
        (tester) async {
      final storage = await _createStorage(const [
        WatchedSeries(
          seriesId: 1,
          title: 'Marathon Drama',
          totalEpisodes: 30,
          watchedKeys: {
            '1_1',
            '1_2',
            '1_3',
            '1_4',
            '1_5',
            '1_6',
            '1_7',
            '1_8',
            '1_9',
            '1_10',
            '1_11',
            '1_12',
            '1_13',
            '1_14',
            '1_15',
            '1_16',
            '1_17',
            '1_18',
            '1_19',
            '1_20',
            '1_21',
            '1_22',
            '1_23',
            '1_24',
            '1_25',
          },
          averageEpisodeRuntime: 60, // 25 godz. = 1 dzień 1 godz.
          userRating: 9,
        ),
        WatchedSeries(
          seriesId: 2,
          title: 'Mini Comedy',
          totalEpisodes: 2,
          watchedKeys: {'1_1', '1_2'},
          tmdbStatus: 'Ended',
          averageEpisodeRuntime: 30, // 1 godz.
        ),
      ]);
      addTearDown(storage.dispose);

      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrap(
          StatsScreen(
            tmdb: TmdbService(apiKeyOverride: ''),
            storage: storage,
            onGoToSearch: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Łączny czas oglądania'), findsOneWidget);
      expect(find.text('1 dzień 2 godz.'), findsOneWidget);
      expect(find.text('27'), findsOneWidget); // total episodes
      expect(find.text('Marathon Drama'), findsOneWidget);
      expect(find.text('Mini Comedy'), findsOneWidget);
      expect(find.text('9.0 / 10'), findsOneWidget);
    });
  });

  group('Mark up to episode, ratings, and Undo on +1', () {
    test('markUpToEpisode marks across seasons and unmarkEpisode reverts',
        () async {
      final storage = await _createStorage(const []);
      addTearDown(storage.dispose);

      const series = TvSeries(
        id: 10,
        title: 'Multi Season',
        overview: '',
        totalEpisodes: 6,
        episodeRunTime: [40],
        seasons: [
          SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 3),
          SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 3),
        ],
      );

      final added = await storage.markUpToEpisode(series, 2, 2);
      expect(added, 5);
      expect(
        storage.getSeries(10)!.watchedKeys,
        {'1_1', '1_2', '1_3', '2_1', '2_2'},
      );
      expect(storage.getSeries(10)!.totalWatchedMinutes, 200);

      await storage.unmarkEpisode(10, '2_2');
      expect(
        storage.getSeries(10)!.watchedKeys,
        {'1_1', '1_2', '1_3', '2_1'},
      );
    });

    test('setSeriesRating and setEpisodeRating persist and clear cleanly',
        () async {
      final storage = await _createStorage(const []);
      addTearDown(storage.dispose);

      const series = TvSeries(id: 77, title: 'Rated Show', overview: '');
      const ep = Episode(
        seasonNumber: 1,
        episodeNumber: 3,
        name: 'Ep 3',
        runtime: 52,
      );

      await storage.setSeriesRating(series, 9);
      expect(storage.getSeries(77)!.userRating, 9);

      await storage.setEpisodeRating(series, ep, 10);
      expect(storage.getSeries(77)!.episodeRatings['1_3'], 10);
      expect(storage.getSeries(77)!.episodeRuntimes['1_3'], 52);

      await storage.setSeriesRating(series, null);
      await storage.setEpisodeRating(series, ep, null);
      expect(storage.getSeries(77)!.userRating, isNull);
      expect(storage.getSeries(77)!.episodeRatings, isEmpty);
    });

    testWidgets('MyListScreen +1 shows Cofnij SnackBar and reverts on tap',
        (tester) async {
      final storage = await _createStorage(const [
        WatchedSeries(
          seriesId: 1,
          title: 'Undo Show',
          totalEpisodes: 4,
          watchedKeys: {'1_1'},
          seasonEpisodeCounts: {1: 4},
        ),
      ]);
      addTearDown(storage.dispose);

      await tester.pumpWidget(
        _wrap(
          MyListScreen(
            tmdb: TmdbService(apiKeyOverride: ''),
            storage: storage,
            onGoToSearch: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('+1'));
      await tester.pumpAndSettle();

      expect(storage.getSeries(1)!.watchedKeys, {'1_1', '1_2'});
      expect(find.text('Cofnij'), findsOneWidget);

      await tester.tap(find.text('Cofnij'));
      await tester.pumpAndSettle();

      expect(storage.getSeries(1)!.watchedKeys, {'1_1'});
    });
  });

  group('MyListScreen sectioned layout & next episode air date', () {
    test('formatNextEpisodeAirLabel formats Dzisiaj, Jutro, and future days',
        () {
      final now = DateTime(2026, 12, 29);
      expect(
        formatNextEpisodeAirLabel(
          const NextEpisodeInfo(
            seasonNumber: 2,
            episodeNumber: 4,
            name: 'A',
            airDate: '2026-12-29',
          ),
          now: now,
        ),
        'Dzisiaj',
      );
      expect(
        formatNextEpisodeAirLabel(
          const NextEpisodeInfo(
            seasonNumber: 2,
            episodeNumber: 4,
            name: 'A',
            airDate: '2026-12-30',
          ),
          now: now,
        ),
        'Jutro',
      );
      expect(
        formatNextEpisodeAirLabel(
          const NextEpisodeInfo(
            seasonNumber: 2,
            episodeNumber: 4,
            name: 'A',
            airDate: '2027-01-01',
          ),
          now: now,
        ),
        '1 sty 2027 (za 3 dni)',
      );
    });

    testWidgets(
        'MyListScreen orders Aktualnie oglądane first, collapses sections, and shows next air date & rating',
        (tester) async {
      final today = DateTime.now();
      final todayIso =
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

      final storage = await _createStorage([
        WatchedSeries(
          seriesId: 1,
          title: 'Zebra Completed',
          totalEpisodes: 2,
          watchedKeys: const {'1_1', '1_2'},
          seasonEpisodeCounts: const {1: 2},
          tmdbStatus: 'Ended',
        ),
        WatchedSeries(
          seriesId: 2,
          title: 'Active Show',
          totalEpisodes: 6,
          watchedKeys: const {'1_1'},
          seasonEpisodeCounts: const {1: 6},
          userRating: 9,
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 2,
            episodeNumber: 4,
            name: 'Nowy',
            airDate: todayIso,
          ),
        ),
      ]);
      addTearDown(storage.dispose);

      await tester.pumpWidget(
        _wrap(
          MyListScreen(
            tmdb: TmdbService(apiKeyOverride: ''),
            storage: storage,
            onGoToSearch: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Aktualnie oglądane appears above Ukończone
      final watchingHeaderPos =
          tester.getTopLeft(find.text('Aktualnie oglądane'));
      final completedHeaderPos = tester.getTopLeft(find.text('Ukończone').last);
      expect(watchingHeaderPos.dy, lessThan(completedHeaderPos.dy));

      // Next episode air date and user rating badge visible
      expect(find.text('Nowy odcinek: S02E04 • Dzisiaj'), findsOneWidget);
      expect(find.text('9/10'), findsOneWidget);

      // Collapsing Aktualnie oglądane hides Active Show
      await tester.tap(find.text('Aktualnie oglądane'));
      await tester.pumpAndSettle();
      expect(find.text('Active Show'), findsNothing);

      // Expanding restores it
      await tester.tap(find.text('Aktualnie oglądane'));
      await tester.pumpAndSettle();
      expect(find.text('Active Show'), findsOneWidget);
    });
  });

  group('SearchScreen 1s debounce & race condition protection', () {
    testWidgets('triggers search only after 1000ms debounce and resets on typing',
        (tester) async {
      final queries = <String>[];
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/search/tv')) {
          final q = request.url.queryParameters['query'] ?? '';
          queries.add(q);
          return http.Response(
            jsonEncode({
              'results': [
                {'id': 1, 'name': 'Result for $q', 'overview': ''},
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'results': [], 'genres': []}), 200);
      });

      final tmdb = TmdbService(client: client, apiKeyOverride: 'test-key');
      final storage = await _createStorage(const []);
      addTearDown(storage.dispose);

      await tester.pumpWidget(_wrap(SearchScreen(tmdb: tmdb, storage: storage)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Bre');
      await tester.pump(const Duration(milliseconds: 500));
      expect(queries, isEmpty);

      // Typing again resets the 1s timer
      await tester.enterText(find.byType(TextField), 'Breaking');
      await tester.pump(const Duration(milliseconds: 700));
      expect(queries, isEmpty);

      // Reaching 1000ms after last keystroke triggers search once
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(queries, ['Breaking']);
      expect(find.text('Result for Breaking'), findsOneWidget);
    });

    testWidgets('older slow HTTP response does not overwrite newer query',
        (tester) async {
      final firstCompleter = Completer<http.Response>();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/search/tv')) {
          final q = request.url.queryParameters['query'] ?? '';
          if (q == 'old') {
            return firstCompleter.future;
          }
          return http.Response(
            jsonEncode({
              'results': [
                {'id': 2, 'name': 'Fresh Show', 'overview': ''},
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'results': [], 'genres': []}), 200);
      });

      final tmdb = TmdbService(client: client, apiKeyOverride: 'test-key');
      final storage = await _createStorage(const []);
      addTearDown(storage.dispose);

      await tester.pumpWidget(_wrap(SearchScreen(tmdb: tmdb, storage: storage)));
      await tester.pumpAndSettle();

      // Immediate submit for 'old' (hangs on firstCompleter)
      await tester.enterText(find.byType(TextField), 'old');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      // Immediate submit for 'new' (resolves right away)
      await tester.enterText(find.byType(TextField), 'new');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('Fresh Show'), findsOneWidget);

      // Now resolve the stale 'old' response -> must be ignored
      firstCompleter.complete(
        http.Response(
          jsonEncode({
            'results': [
              {'id': 1, 'name': 'Stale Show', 'overview': ''},
            ],
          }),
          200,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fresh Show'), findsOneWidget);
      expect(find.text('Stale Show'), findsNothing);
    });
  });

  group('TMDB reviews & Episode comments with spoiler toggle', () {
    test('TmdbService.getSeriesReviews merges pl-PL and en-US without duplicates',
        () async {
      final client = MockClient((request) async {
        final lang = request.url.queryParameters['language'];
        if (lang == 'pl-PL') {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'id': 'r1',
                  'author': 'Piotr',
                  'content': 'Świetny serial!',
                  'created_at': '2026-01-10T10:00:00Z',
                  'author_details': {'rating': 9},
                },
              ],
            }),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({
            'results': [
              {
                'id': 'r1',
                'author': 'Piotr',
                'content': 'Duplicate',
              },
              {
                'id': 'r2',
                'author': 'Alice',
                'content': 'Great pacing.',
                'author_details': {'rating': 8},
              },
            ],
          }),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final tmdb = TmdbService(client: client, apiKeyOverride: 'key');
      final reviews = await tmdb.getSeriesReviews(1396);
      expect(reviews.length, 2);
      expect(reviews[0].author, 'Piotr');
      expect(reviews[0].rating, 9.0);
      expect(reviews[1].author, 'Alice');
    });

    testWidgets(
        'SeriesDetailScreen shows TMDB reviews, episode rating, and spoiler comments',
        (tester) async {
      final storage = await _createStorage(const []);
      addTearDown(storage.dispose);

      final comments = EpisodeCommentsService(
        useMemoryStore: true,
        overrideUserId: 'uid-1',
        overrideUserName: 'Michał',
        initialMemoryComments: [
          EpisodeComment(
            id: 'c1',
            episodeKey: '1396_1_1',
            seriesId: 1396,
            seasonNumber: 1,
            episodeNumber: 1,
            authorUid: 'uid-2',
            authorName: 'Kasia',
            text: 'Tajny zwrot akcji!',
            isSpoiler: true,
            createdAt: DateTime(2026, 5, 1, 18, 0),
          ),
        ],
      );
      addTearDown(comments.dispose);

      await tester.pumpWidget(
        _wrap(
          SeriesDetailScreen(
            seriesId: 1396,
            initialTitle: 'Breaking Bad',
            tmdb: TmdbService(apiKeyOverride: ''),
            storage: storage,
            commentsService: comments,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Demo review visible after scrolling down
      await tester.scrollUntilVisible(
        find.text('KamilNowak'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('KamilNowak'), findsOneWidget);
      expect(find.text('Pokaż więcej'), findsOneWidget);

      // Scroll back up to S01E01 and open Episode Detail Sheet
      await tester.ensureVisible(find.textContaining('S01E01'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('S01E01'));
      await tester.pumpAndSettle();

      // Spoiler is hidden until tapped
      expect(find.text('Tajny zwrot akcji!'), findsNothing);
      expect(find.text('Pokaż spoiler'), findsOneWidget);

      await tester.ensureVisible(find.text('Pokaż spoiler'));
      await tester.tap(find.text('Pokaż spoiler'));
      await tester.pumpAndSettle();
      expect(find.text('Tajny zwrot akcji!'), findsOneWidget);

      // Post own comment
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Genialny pilot!');
      await tester.tap(find.text('Wyślij'));
      await tester.pumpAndSettle();
      expect(find.text('Genialny pilot!'), findsOneWidget);
    });
  });
}
