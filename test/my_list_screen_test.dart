import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/screens/my_list_screen.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _netflix = WatchProviderInfo(
  providerId: 8,
  providerName: 'Netflix',
  logoPath: '/netflix.png',
  displayPriority: 1,
);
const _max = WatchProviderInfo(
  providerId: 1899,
  providerName: 'Max',
  logoPath: '/max.png',
  displayPriority: 2,
);
const _disney = WatchProviderInfo(
  providerId: 337,
  providerName: 'Disney+',
  logoPath: '/disney.png',
  displayPriority: 3,
);
const _prime = WatchProviderInfo(
  providerId: 119,
  providerName: 'Prime Video',
  logoPath: '/prime.png',
  displayPriority: 4,
);

Widget _buildTestApp({
  required WatchStorage storage,
  required TmdbService tmdb,
  VoidCallback? onGoToSearch,
}) {
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.indigo,
        brightness: Brightness.dark,
      ),
    ),
    home: Scaffold(
      body: MyListScreen(
        tmdb: tmdb,
        storage: storage,
        onGoToSearch: onGoToSearch ?? () {},
      ),
    ),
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

List<WatchedSeries> _buildAllStatusSeries() => const [
      // 1. watching (auto: 1/4 watched)
      WatchedSeries(
        seriesId: 1,
        title: 'Alfa Watch',
        totalEpisodes: 4,
        watchedKeys: {'1_1'},
        seasonEpisodeCounts: {1: 4},
        watchProvidersPl: WatchProvidersPl(
          flatrate: [_netflix, _max, _disney],
          buy: [_prime],
        ),
      ),
      // 2. planToWatch (auto: 0/4 watched)
      WatchedSeries(
        seriesId: 2,
        title: 'Beta Plan',
        totalEpisodes: 4,
        watchedKeys: {},
        seasonEpisodeCounts: {1: 4},
        watchProvidersPl: WatchProvidersPl(
          flatrate: [_max],
        ),
      ),
      // 3. waitingForNewSeason (auto: all watched + Returning Series)
      WatchedSeries(
        seriesId: 3,
        title: 'Gamma Waiting',
        totalEpisodes: 2,
        watchedKeys: {'1_1', '1_2'},
        seasonEpisodeCounts: {1: 2},
        tmdbStatus: 'Returning Series',
        watchProvidersPl: WatchProvidersPl(
          flatrate: [_disney],
        ),
      ),
      // 4. completed (auto: all watched + Ended)
      WatchedSeries(
        seriesId: 4,
        title: 'Delta Done',
        totalEpisodes: 2,
        watchedKeys: {'1_1', '1_2'},
        seasonEpisodeCounts: {1: 2},
        tmdbStatus: 'Ended',
        watchProvidersPl: WatchProvidersPl(
          flatrate: [_netflix],
        ),
      ),
      // 5. dropped (manual)
      WatchedSeries(
        seriesId: 5,
        title: 'Epsilon Drop',
        totalEpisodes: 6,
        watchedKeys: {'1_1'},
        seasonEpisodeCounts: {1: 6},
        manualStatus: SeriesStatus.dropped,
      ),
    ];

void main() {
  testWidgets('Empty state renders and button invokes onGoToSearch',
      (tester) async {
    var tapped = false;
    final storage = await _createStorage(const []);
    final tmdb = TmdbService(apiKeyOverride: '');

    await tester.pumpWidget(
      _buildTestApp(
        storage: storage,
        tmdb: tmdb,
        onGoToSearch: () => tapped = true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Twoja lista jest pusta'), findsOneWidget);
    await tester.tap(find.text('Szukaj seriali'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
  });

  testWidgets(
      'Renders status chips, platform badges, and status filter chips filter all 5 statuses',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = await _createStorage(_buildAllStatusSeries());
    final tmdb = TmdbService(apiKeyOverride: '');

    await tester.pumpWidget(_buildTestApp(storage: storage, tmdb: tmdb));
    await tester.pumpAndSettle();

    // All 5 series visible initially
    expect(find.text('Alfa Watch'), findsOneWidget);
    expect(find.text('Beta Plan'), findsOneWidget);
    expect(find.text('Gamma Waiting'), findsOneWidget);
    expect(find.text('Delta Done'), findsOneWidget);
    expect(find.text('Epsilon Drop'), findsOneWidget);

    // Overflow indicator for Alfa Watch (4 providers -> 3 shown + "+1")
    expect(find.text('+1'), findsOneWidget);
    expect(find.text('+1\nS01E02'), findsOneWidget);
    expect(find.text('Obejrzane: 1 / 4 (25%)'), findsOneWidget);

    // Check status filter chip counts
    expect(find.widgetWithText(ChoiceChip, 'Wszystkie (5)'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'W trakcie (1)'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Do obejrzenia (1)'), findsOneWidget);
    expect(
      find.widgetWithText(ChoiceChip, 'Czekam na nowy sezon (1)'),
      findsOneWidget,
    );
    expect(find.widgetWithText(ChoiceChip, 'Ukończone (1)'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Porzucone (1)'), findsOneWidget);

    // Completed icon shown for both Gamma Waiting (isCompleted) and Delta Done
    expect(find.byIcon(Icons.check_circle), findsNWidgets(2));

    // Helper to tap a status chip (scrolling horizontally if needed)
    Future<void> selectStatusChip(String label) async {
      final chip = find.widgetWithText(ChoiceChip, label);
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    await selectStatusChip('W trakcie (1)');
    expect(find.text('Alfa Watch'), findsOneWidget);
    expect(find.text('Beta Plan'), findsNothing);
    expect(find.text('Epsilon Drop'), findsNothing);

    await selectStatusChip('Do obejrzenia (1)');
    expect(find.text('Beta Plan'), findsOneWidget);
    expect(find.text('Alfa Watch'), findsNothing);

    await selectStatusChip('Czekam na nowy sezon (1)');
    expect(find.text('Gamma Waiting'), findsOneWidget);
    expect(find.text('Delta Done'), findsNothing);

    await selectStatusChip('Ukończone (1)');
    expect(find.text('Delta Done'), findsOneWidget);
    expect(find.text('Gamma Waiting'), findsNothing);

    await selectStatusChip('Porzucone (1)');
    expect(find.text('Epsilon Drop'), findsOneWidget);
    expect(find.text('Alfa Watch'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);

    // Back to all
    await selectStatusChip('Wszystkie (5)');
    expect(find.text('Alfa Watch'), findsOneWidget);
    expect(find.text('Epsilon Drop'), findsOneWidget);
  });

  testWidgets('Platform filter chip filters accurately and clears filters',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final storage = await _createStorage(_buildAllStatusSeries());
    final tmdb = TmdbService(apiKeyOverride: '');

    await tester.pumpWidget(_buildTestApp(storage: storage, tmdb: tmdb));
    await tester.pumpAndSettle();

    // Filter by Max -> Alfa Watch (has Max) and Beta Plan (has Max)
    final maxChip = find.widgetWithText(ChoiceChip, 'Max');
    await tester.ensureVisible(maxChip);
    await tester.tap(maxChip);
    await tester.pumpAndSettle();

    expect(find.text('Alfa Watch'), findsOneWidget);
    expect(find.text('Beta Plan'), findsOneWidget);
    expect(find.text('Gamma Waiting'), findsNothing);
    expect(find.text('Delta Done'), findsNothing);
    expect(find.text('Epsilon Drop'), findsNothing);

    // Combine with Porzucone -> 0 matches -> filtered empty state + clear button
    final droppedChip = find.widgetWithText(ChoiceChip, 'Porzucone (1)');
    await tester.ensureVisible(droppedChip);
    await tester.tap(droppedChip);
    await tester.pumpAndSettle();

    expect(find.text('Brak seriali dla wybranych filtrów'), findsOneWidget);
    await tester.tap(find.text('Wyczyść filtry'));
    await tester.pumpAndSettle();

    expect(find.text('Alfa Watch'), findsOneWidget);
    expect(find.text('Epsilon Drop'), findsOneWidget);
  });

  testWidgets('Gracefully resets selected provider when provider disappears',
      (tester) async {
    final storage = await _createStorage([
      const WatchedSeries(
        seriesId: 10,
        title: 'Only Disney',
        totalEpisodes: 4,
        watchedKeys: {},
        watchProvidersPl: WatchProvidersPl(flatrate: [_disney]),
      ),
      const WatchedSeries(
        seriesId: 20,
        title: 'Only Netflix',
        totalEpisodes: 4,
        watchedKeys: {},
        watchProvidersPl: WatchProvidersPl(flatrate: [_netflix]),
      ),
    ]);
    final tmdb = TmdbService(apiKeyOverride: '');

    await tester.pumpWidget(_buildTestApp(storage: storage, tmdb: tmdb));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Disney+'));
    await tester.pumpAndSettle();

    expect(find.text('Only Disney'), findsOneWidget);
    expect(find.text('Only Netflix'), findsNothing);

    // Remove the only Disney+ series; filter should reset so Netflix is visible
    await storage.removeFromList(10);
    await tester.pumpAndSettle();

    expect(find.text('Only Netflix'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Disney+'), findsNothing);
  });

  testWidgets(
      'Grouping toggle renders platform section headers including Inne / brak danych',
      (tester) async {
    final storage = await _createStorage([
      const WatchedSeries(
        seriesId: 1,
        title: 'Show Netflix',
        totalEpisodes: 4,
        watchedKeys: {'1_1'},
        watchProvidersPl: WatchProvidersPl(flatrate: [_netflix]),
      ),
      const WatchedSeries(
        seriesId: 2,
        title: 'Show Max',
        totalEpisodes: 4,
        watchedKeys: {},
        watchProvidersPl: WatchProvidersPl(flatrate: [_max]),
      ),
      const WatchedSeries(
        seriesId: 3,
        title: 'Show Unknown',
        totalEpisodes: 4,
        watchedKeys: {},
      ),
    ]);
    final tmdb = TmdbService(apiKeyOverride: '');

    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_buildTestApp(storage: storage, tmdb: tmdb));
    await tester.pumpAndSettle();

    expect(find.text('Inne / brak danych'), findsNothing);

    await tester.tap(find.widgetWithText(FilterChip, 'Grupuj wg platformy'));
    await tester.pumpAndSettle();

    expect(find.text('Inne / brak danych'), findsOneWidget);

    final netflixHeaderY =
        tester.getTopLeft(find.text('Netflix').last).dy;
    final maxHeaderY =
        tester.getTopLeft(find.text('Max').last).dy;
    final otherHeaderY =
        tester.getTopLeft(find.text('Inne / brak danych')).dy;

    expect(netflixHeaderY, lessThan(maxHeaderY));
    expect(maxHeaderY, lessThan(otherHeaderY));
  });

  testWidgets('Overflow menu changes status, resets to auto, and removes series',
      (tester) async {
    final storage = await _createStorage([
      const WatchedSeries(
        seriesId: 1,
        title: 'Breaking Bad',
        totalEpisodes: 10,
        watchedKeys: {'1_1'},
        seasonEpisodeCounts: {1: 10},
        watchProvidersPl: WatchProvidersPl(flatrate: [_netflix]),
      ),
      const WatchedSeries(
        seriesId: 2,
        title: 'Severance',
        totalEpisodes: 10,
        watchedKeys: {},
        seasonEpisodeCounts: {1: 10},
      ),
    ]);
    final tmdb = TmdbService(apiKeyOverride: '');

    await tester.pumpWidget(_buildTestApp(storage: storage, tmdb: tmdb));
    await tester.pumpAndSettle();

    // Open overflow menu for first card (Breaking Bad)
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Porzucone').last);
    await tester.pumpAndSettle();

    expect(storage.getSeries(1)?.manualStatus, SeriesStatus.dropped);
    expect(storage.getSeries(1)?.effectiveStatus, SeriesStatus.dropped);
    expect(find.widgetWithText(ChoiceChip, 'Porzucone (1)'), findsOneWidget);

    // Open menu again for Breaking Bad (now in Porzucone section below Do obejrzenia)
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    final breakingBadCard = find.ancestor(
      of: find.text('Breaking Bad'),
      matching: find.byType(Card),
    );
    final breakingBadMenu = find.descendant(
      of: breakingBadCard,
      matching: find.byIcon(Icons.more_vert),
    );
    await tester.ensureVisible(breakingBadMenu);
    await tester.pumpAndSettle();
    await tester.tap(breakingBadMenu);
    await tester.pumpAndSettle();

    expect(find.text('Automatyczny'), findsOneWidget);
    await tester.tap(find.text('Automatyczny'));
    await tester.pumpAndSettle();

    expect(storage.getSeries(1)?.manualStatus, isNull);
    expect(storage.getSeries(1)?.effectiveStatus, SeriesStatus.watching);

    // Remove series via overflow menu
    final firstMenu = find.byIcon(Icons.more_vert).first;
    await tester.ensureVisible(firstMenu);
    await tester.pumpAndSettle();
    await tester.tap(firstMenu);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Usuń z listy'));
    await tester.pumpAndSettle();

    expect(storage.getSeries(1), isNull);
    expect(find.text('Breaking Bad'), findsNothing);
    expect(find.text('Severance'), findsOneWidget);
  });

  testWidgets('Refresh icon button calls TMDB metadata refresh',
      (tester) async {
    final requestedPaths = <String>[];
    final mockClient = MockClient((request) async {
      requestedPaths.add(request.url.path);
      if (request.url.path.endsWith('/watch/providers')) {
        return http.Response(
          jsonEncode({
            'results': {
              'PL': {
                'flatrate': [
                  {
                    'provider_id': 8,
                    'provider_name': 'Netflix',
                    'logo_path': '/n.png',
                    'display_priority': 1,
                  }
                ],
              }
            }
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'id': 42,
          'name': 'Refreshed Show',
          'overview': 'desc',
          'number_of_episodes': 8,
          'status': 'Returning Series',
          'seasons': [
            {'season_number': 1, 'name': 'S1', 'episode_count': 8}
          ],
        }),
        200,
      );
    });

    final storage = await _createStorage([
      const WatchedSeries(
        seriesId: 42,
        title: 'Old Title',
        totalEpisodes: 8,
        watchedKeys: {},
      ),
    ]);
    final tmdb = TmdbService(client: mockClient, apiKeyOverride: 'test-key');

    await tester.pumpWidget(_buildTestApp(storage: storage, tmdb: tmdb));
    await tester.pumpAndSettle();

    expect(find.text('Old Title'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();

    expect(requestedPaths, contains('/3/tv/42'));
    expect(requestedPaths, contains('/3/tv/42/watch/providers'));
    expect(find.text('Refreshed Show'), findsOneWidget);
    expect(find.text('Netflix'), findsWidgets);
    expect(find.text('Odświeżono metadane z TMDB'), findsOneWidget);
  });
}
