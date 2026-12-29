import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/screens/series_detail_screen.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PartialFailureTmdbService extends TmdbService {
  final TvSeries details;
  final List<Episode> episodes;
  final bool failProviders;
  final bool failCredits;
  final bool failVideos;
  final bool failRecommendations;

  _PartialFailureTmdbService({
    required this.details,
    this.episodes = const [],
    this.failProviders = false,
    this.failCredits = false,
    this.failVideos = false,
    this.failRecommendations = false,
  });

  @override
  Future<TvSeries> getSeriesDetails(int seriesId) async => details;

  @override
  Future<WatchProvidersPl> getWatchProvidersPl(int seriesId) async {
    if (failProviders) throw Exception('Providers failed');
    return WatchProvidersPl.empty;
  }

  @override
  Future<List<CastMember>> getSeriesCredits(int seriesId) async {
    if (failCredits) throw Exception('Credits failed');
    return const [];
  }

  @override
  Future<List<SeriesVideo>> getSeriesVideos(int seriesId) async {
    if (failVideos) throw Exception('Videos failed');
    return const [];
  }

  @override
  Future<List<TvSeries>> getSeriesRecommendations(int seriesId) async {
    if (failRecommendations) throw Exception('Recommendations failed');
    return const [];
  }

  @override
  Future<List<Episode>> getSeasonEpisodes(
    int seriesId,
    int seasonNumber,
  ) async =>
      episodes;
}

class _CountingTmdbService extends TmdbService {
  int detailsCalls = 0;
  int providersCalls = 0;

  @override
  Future<TvSeries> getSeriesDetails(int seriesId) {
    detailsCalls++;
    return super.getSeriesDetails(seriesId);
  }

  @override
  Future<WatchProvidersPl> getWatchProvidersPl(int seriesId) {
    providersCalls++;
    return super.getWatchProvidersPl(seriesId);
  }
}

void main() {
  late WatchStorage storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = WatchStorage();
    await storage.load();
  });

  tearDown(() {
    storage.dispose();
  });

  Widget buildApp({
    required int seriesId,
    required String title,
    required TmdbService tmdb,
  }) {
    return MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
      ),
      home: SeriesDetailScreen(
        seriesId: seriesId,
        initialTitle: title,
        tmdb: tmdb,
        storage: storage,
      ),
    );
  }

  testWidgets('renders rich details in demo mode', (tester) async {
    final tmdb = TmdbService(); // demo mode (no API key)
    await tester.pumpWidget(
      buildApp(seriesId: 1396, title: 'Breaking Bad', tmdb: tmdb),
    );
    await tester.pumpAndSettle();

    expect(find.text('Breaking Bad'), findsWidgets);
    expect(find.text('Dodaj do Mojej listy'), findsOneWidget);
    expect(find.text('Zobacz zwiastun'), findsOneWidget);
    expect(find.text('Dramat'), findsOneWidget);
    expect(find.text('Kryminał'), findsOneWidget);
    expect(find.text('Zakończony'), findsOneWidget);

    expect(find.text('Gdzie obejrzeć w Polsce'), findsOneWidget);
    expect(find.text('Abonament'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Kupno'), findsOneWidget);
    expect(find.text('Apple TV+'), findsOneWidget);
    expect(find.text('Dane: JustWatch'), findsOneWidget);
    expect(find.text('Zobacz na JustWatch'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Główna obsada'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Główna obsada'), findsOneWidget);
    expect(find.text('Bryan Cranston'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Podobne seriale'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Podobne seriale'), findsOneWidget);
    expect(find.text('Wiedźmin'), findsOneWidget);
  });

  testWidgets(
    'add to list, change status to Porzucone, toggle notifications, and remove',
    (tester) async {
      final tmdb = TmdbService();
      await tester.pumpWidget(
        buildApp(seriesId: 71912, title: 'Wiedźmin', tmdb: tmdb),
      );
      await tester.pumpAndSettle();

      // Next episode banner visible for Wiedźmin in demo mode
      expect(find.textContaining('S04E01'), findsOneWidget);
      expect(find.textContaining('Nowy rozdział'), findsOneWidget);

      // Add to list
      await tester.tap(find.text('Dodaj do Mojej listy'));
      await tester.pumpAndSettle();

      final added = storage.getSeries(71912);
      expect(added, isNotNull);
      expect(added!.watchedKeys, isEmpty);
      expect(added.effectiveStatus, SeriesStatus.planToWatch);
      expect(added.notificationsEnabled, isTrue);
      expect(added.watchProvidersPl, isNotNull);
      expect(added.watchProvidersPl!.hasProvider(8), isTrue);

      // Controls are now visible
      expect(find.text('Dodaj do Mojej listy'), findsNothing);
      expect(find.text('Do obejrzenia'), findsOneWidget);
      expect(find.byIcon(Icons.notifications_active), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);

      // Change status to Porzucone
      await tester.tap(find.text('Do obejrzenia'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Porzucone').last);
      await tester.pumpAndSettle();

      expect(storage.getSeries(71912)?.manualStatus, SeriesStatus.dropped);
      expect(
        storage.getSeries(71912)?.effectiveStatus,
        SeriesStatus.dropped,
      );
      expect(find.text('Porzucone'), findsOneWidget);

      // Toggle notifications off
      await tester.tap(find.byIcon(Icons.notifications_active));
      await tester.pumpAndSettle();

      expect(storage.getSeries(71912)?.notificationsEnabled, isFalse);
      expect(find.byIcon(Icons.notifications_off), findsOneWidget);

      // Remove from list
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();

      expect(storage.getSeries(71912), isNull);
      expect(find.text('Dodaj do Mojej listy'), findsOneWidget);
      expect(find.text('Usunięto „Wiedźmin” z Mojej listy.'), findsOneWidget);
    },
  );

  testWidgets('tapping a recommended series navigates to its detail screen', (
    tester,
  ) async {
    final tmdb = TmdbService();
    await tester.pumpWidget(
      buildApp(seriesId: 1396, title: 'Breaking Bad', tmdb: tmdb),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Podobne seriale'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    // Ensure card is visible before tapping
    await tester.ensureVisible(find.text('Wiedźmin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wiedźmin'));
    await tester.pumpAndSettle();

    expect(find.byType(SeriesDetailScreen), findsOneWidget);
    expect(find.text('Wiedźmin'), findsWidgets);
    expect(find.textContaining('S04E01'), findsOneWidget);
    expect(find.text('Max'), findsNothing);
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets(
    'partial failure in optional endpoints still renders details cleanly',
    (tester) async {
      final tmdb = _PartialFailureTmdbService(
        details: const TvSeries(
          id: 999,
          title: 'Testowy Serial',
          overview: 'Opis testowego serialu.',
          voteAverage: 7.5,
          totalEpisodes: 2,
          status: 'Returning Series',
          seasons: [
            SeasonSummary(seasonNumber: 1, name: 'Sezon 1', episodeCount: 2),
          ],
        ),
        episodes: const [
          Episode(
            seasonNumber: 1,
            episodeNumber: 1,
            name: 'Pilot',
            overview: 'Pierwszy odcinek.',
            airDate: '2026-01-10',
          ),
        ],
        failProviders: true,
        failCredits: true,
        failVideos: true,
        failRecommendations: true,
      );

      await tester.pumpWidget(
        buildApp(seriesId: 999, title: 'Testowy Serial', tmdb: tmdb),
      );
      await tester.pumpAndSettle();

      expect(find.text('Testowy Serial'), findsWidgets);
      expect(find.text('Opis testowego serialu.'), findsOneWidget);
      expect(find.text('Emitowany'), findsOneWidget);
      expect(find.text('Gdzie obejrzeć w Polsce'), findsOneWidget);
      expect(
        find.text('Brak informacji o dostępności w Polsce.'),
        findsOneWidget,
      );
      expect(find.text('Dane: JustWatch'), findsOneWidget);
      expect(find.text('Zobacz na JustWatch'), findsNothing);

      // Optional failed sections hidden cleanly
      expect(find.text('Zobacz zwiastun'), findsNothing);
      expect(find.text('Główna obsada'), findsNothing);
      expect(find.text('Podobne seriale'), findsNothing);

      // Episodes and airDate still render
      expect(find.text('S01E01 • Pilot'), findsOneWidget);
      expect(find.text('2026-01-10'), findsOneWidget);
    },
  );

  testWidgets('syncs metadata when already on list and supports refresh', (
    tester,
  ) async {
    final tmdb = _CountingTmdbService();
    await storage.addToList(
      const TvSeries(
        id: 1396,
        title: 'Breaking Bad (stary)',
        overview: '',
        totalEpisodes: 10,
      ),
    );

    await tester.pumpWidget(
      buildApp(seriesId: 1396, title: 'Breaking Bad', tmdb: tmdb),
    );
    await tester.pumpAndSettle();

    expect(tmdb.detailsCalls, 1);
    expect(tmdb.providersCalls, 1);
    final synced = storage.getSeries(1396);
    expect(synced?.title, 'Breaking Bad');
    expect(synced?.totalEpisodes, 62);
    expect(synced?.watchProvidersPl?.hasProvider(8), isTrue);

    await tester.tap(find.byTooltip('Odśwież dane'));
    await tester.pumpAndSettle();

    expect(tmdb.detailsCalls, 2);
    expect(tmdb.providersCalls, 2);
  });
}
