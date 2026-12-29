import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/screens/search_screen.dart';
import 'package:serial_tracker/screens/series_detail_screen.dart';
import 'package:serial_tracker/services/home_widget_service.dart';
import 'package:serial_tracker/services/tmdb_cache.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubTmdbService extends TmdbService {
  final TvSeries _details;
  final Map<int, List<Episode>> _seasonEpisodes;

  _StubTmdbService(this._details, this._seasonEpisodes)
      : super(apiKeyOverride: '');

  @override
  Future<TvSeries> getSeriesDetails(int seriesId, {bool forceRefresh = false}) async =>
      _details;

  @override
  Future<List<Episode>> getSeasonEpisodes(
    int seriesId,
    int seasonNumber, {
    bool forceRefresh = false,
  }) async =>
      _seasonEpisodes[seasonNumber] ?? const [];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Episode.isUnaired & WatchStorage guard', () {
    test('identifies future airDate as unaired and past/today/null as aired', () {
      final now = DateTime(2026, 6, 15);
      const past = Episode(
        seasonNumber: 1,
        episodeNumber: 1,
        name: 'Past',
        airDate: '2026-06-14',
      );
      const today = Episode(
        seasonNumber: 1,
        episodeNumber: 2,
        name: 'Today',
        airDate: '2026-06-15',
      );
      const future = Episode(
        seasonNumber: 1,
        episodeNumber: 3,
        name: 'Future',
        airDate: '2026-06-16',
      );
      const noDate = Episode(
        seasonNumber: 1,
        episodeNumber: 4,
        name: 'No date',
      );

      expect(past.isUnaired(now: now), isFalse);
      expect(today.isUnaired(now: now), isFalse);
      expect(future.isUnaired(now: now), isTrue);
      expect(noDate.isUnaired(now: now), isFalse);
    });

    test('WatchStorage blocks toggleEpisode and skips unaired in markSeasonWatched',
        () async {
      final storage = WatchStorage();
      await storage.load();
      const series = TvSeries(
        id: 77,
        title: 'Test Show',
        overview: '',
        seasons: [
          SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 2),
        ],
      );
      const airedEp = Episode(
        seasonNumber: 1,
        episodeNumber: 1,
        name: 'Pilot',
        airDate: '2020-01-01',
      );
      const futureEp = Episode(
        seasonNumber: 1,
        episodeNumber: 2,
        name: 'Future Finale',
        airDate: '2099-12-31',
      );

      await storage.toggleEpisode(series, futureEp);
      expect(storage.getSeries(77), isNull);

      await storage.markSeasonWatched(
        series,
        const [airedEp, futureEp],
        watched: true,
      );
      final saved = storage.getSeries(77);
      expect(saved?.watchedKeys, {'1_1'});
      expect(saved?.watchedKeys.contains('1_2'), isFalse);
    });
  });

  group('SeriesDetailScreen unaired lock & season highlights', () {
    testWidgets(
      'disables checkbox for unaired episode and highlights completed & in-progress seasons',
      (tester) async {
        final storage = WatchStorage();
        await storage.load();

        const series = TvSeries(
          id: 500,
          title: 'Future Drama',
          overview: 'Opis',
          seasons: [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 1),
            SeasonSummary(seasonNumber: 2, name: 'Sezon 2', episodeCount: 2),
            SeasonSummary(seasonNumber: 3, name: 'Sezon 3', episodeCount: 1),
          ],
        );

        const s1Ep1 = Episode(
          seasonNumber: 1,
          episodeNumber: 1,
          name: 'S1 Aired',
          airDate: '2020-01-01',
        );
        const s2Ep1 = Episode(
          seasonNumber: 2,
          episodeNumber: 1,
          name: 'S2 Aired',
          airDate: '2021-01-01',
        );
        const s2Ep2 = Episode(
          seasonNumber: 2,
          episodeNumber: 2,
          name: 'S2 Unaired',
          airDate: '2099-05-01',
        );

        await storage.toggleEpisode(series, s1Ep1);
        await storage.toggleEpisode(series, s2Ep1);

        final tmdb = _StubTmdbService(series, {
          1: const [s1Ep1],
          2: const [s2Ep1, s2Ep2],
          3: const [
            Episode(
              seasonNumber: 3,
              episodeNumber: 1,
              name: 'S3 Unaired',
              airDate: '2099-09-01',
            ),
          ],
        });

        await tester.pumpWidget(
          MaterialApp(
            home: SeriesDetailScreen(
              seriesId: 500,
              initialTitle: 'Future Drama',
              tmdb: tmdb,
              storage: storage,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll down to seasons section in SeriesDetailScreen
        await tester.scrollUntilVisible(
          find.text('Sezon 1'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Season 1 is fully watched (green check_circle), Season 2 is in progress (timelapse)
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
        expect(find.byIcon(Icons.timelapse), findsOneWidget);
        expect(find.text('1/1'), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);

        // Season 2 should already be auto-selected (next unwatched episode is S02E02)
        final season2ChoiceChip = tester.widget<ChoiceChip>(
          find.ancestor(
            of: find.text('Sezon 2'),
            matching: find.byType(ChoiceChip),
          ),
        );
        expect(season2ChoiceChip.selected, isTrue);

        await tester.scrollUntilVisible(
          find.text('Nie wyemitowano'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Nie wyemitowano'), findsOneWidget);
        final unairedTile = find.ancestor(
          of: find.textContaining('S2 Unaired'),
          matching: find.byType(ListTile),
        );
        final unairedCheckbox = tester.widget<Checkbox>(
          find.descendant(
            of: unairedTile,
            matching: find.byType(Checkbox),
          ),
        );
        expect(unairedCheckbox.onChanged, isNull);
      },
    );
  });

  group('SearchScreen collapsible filters', () {
    testWidgets('collapses and expands filter rows when tapping Filtry chip',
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

      expect(find.text('Filtry'), findsOneWidget);
      expect(find.text('Popularne'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);

      await tester.tap(find.text('Filtry'));
      await tester.pumpAndSettle();

      expect(find.text('Popularne'), findsNothing);
      expect(find.text('Netflix'), findsNothing);

      await tester.tap(find.text('Filtry'));
      await tester.pumpAndSettle();

      expect(find.text('Popularne'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
    });
  });

  group('Consistency: +1, HomeWidget, and TmdbCache quota safety', () {
    test(
      'markNextEpisodeWatchedWithKey and HomeWidgetService block unaired next episode',
      () async {
        final storage = WatchStorage();
        await storage.load();

        const series = TvSeries(
          id: 88,
          title: 'Ongoing Hit',
          overview: '',
          seasons: [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 2),
          ],
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 1,
            episodeNumber: 2,
            name: 'Future Ep 2',
            airDate: '2099-08-20',
          ),
        );
        const ep1 = Episode(
          seasonNumber: 1,
          episodeNumber: 1,
          name: 'Aired Ep 1',
          airDate: '2025-01-01',
        );

        await storage.toggleEpisode(series, ep1);
        final saved = storage.getSeries(88)!;
        expect(saved.nextUnwatchedLabel, 'S01E02');
        expect(saved.isNextUnwatchedUnaired(), isTrue);

        // +1 / widget callback must refuse to mark S01E02
        final result = await storage.markNextEpisodeWatchedWithKey(
          88,
          TmdbService(apiKeyOverride: ''),
        );
        expect(result, isNull);
        expect(storage.getSeries(88)?.watchedKeys, {'1_1'});

        // HomeWidgetService excludes caught-up series waiting for unaired episode
        final payload = HomeWidgetService.buildPayload([saved]);
        expect(payload.watchingItems, isEmpty);
      },
    );

    test('TmdbCache.clearPersistentCache removes legacy cache keys only',
        () async {
      SharedPreferences.setMockInitialValues({
        '${TmdbCache.prefix}tv_1': '{"savedAt":1,"data":{"id":1}}',
        '${TmdbCache.prefix}tv_2': '{"savedAt":2,"data":{"id":2}}',
        'unrelated_user_pref': 'keep_me',
      });

      final removed = await TmdbCache.clearPersistentCache();
      expect(removed, 2);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('unrelated_user_pref'), 'keep_me');
      expect(prefs.getString('${TmdbCache.prefix}tv_1'), isNull);
    });
  });
}
