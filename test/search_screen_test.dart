import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/screens/search_screen.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapScreen(TmdbService tmdb, WatchStorage storage) {
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.indigo,
        brightness: Brightness.dark,
      ),
    ),
    home: Scaffold(
      body: SearchScreen(
        tmdb: tmdb,
        storage: storage,
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'renders demo banner, search bar, sections, PL providers, and demo genres',
      (tester) async {
    final tmdb = TmdbService(apiKeyOverride: '');
    final storage = WatchStorage();
    addTearDown(storage.dispose);

    await tester.pumpWidget(_wrapScreen(tmdb, storage));
    await tester.pumpAndSettle();

    expect(find.textContaining('Tryb demo: brak TMDB_API_KEY'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    expect(find.text('Na czasie'), findsOneWidget);
    expect(find.text('Popularne'), findsOneWidget);
    expect(find.text('Najwyżej oceniane'), findsOneWidget);
    expect(find.text('Na czasie w tym tygodniu'), findsOneWidget);

    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Max'), findsOneWidget);
    expect(find.text('Disney+'), findsOneWidget);

    expect(find.text('Dramat'), findsOneWidget);
    expect(find.text('Kryminał'), findsOneWidget);
    expect(find.text('Sci-Fi i Fantasy'), findsOneWidget);
  });

  testWidgets('switching sections loads corresponding series', (tester) async {
    final tmdb = TmdbService(apiKeyOverride: '');
    final storage = WatchStorage();
    addTearDown(storage.dispose);

    await tester.pumpWidget(_wrapScreen(tmdb, storage));
    await tester.pumpAndSettle();

    // Default section: Na czasie (The Last of Us is first in demo trending list).
    expect(find.text('Na czasie w tym tygodniu'), findsOneWidget);
    expect(find.text('The Last of Us'), findsOneWidget);

    // Switch to Popularne (Breaking Bad is first in demo popular list).
    await tester.tap(find.text('Popularne'));
    await tester.pumpAndSettle();
    expect(find.text('Breaking Bad'), findsOneWidget);

    // Switch to Najwyżej oceniane (Breaking Bad 8.9 is first).
    await tester.tap(find.text('Najwyżej oceniane'));
    await tester.pumpAndSettle();
    expect(find.text('Breaking Bad'), findsOneWidget);
    expect(find.text('8.9'), findsOneWidget);
  });

  testWidgets(
      'filters by Polish platform and genre and resets with Wyczyść filtry',
      (tester) async {
    final tmdb = TmdbService(apiKeyOverride: '');
    final storage = WatchStorage();
    addTearDown(storage.dispose);

    await tester.pumpWidget(_wrapScreen(tmdb, storage));
    await tester.pumpAndSettle();

    // Filter by Max -> only The Last of Us in demo data.
    await tester.tap(find.text('Max'));
    await tester.pumpAndSettle();

    expect(find.text('Wyniki filtrowania'), findsOneWidget);
    expect(find.text('Wyczyść filtry'), findsOneWidget);
    expect(find.text('The Last of Us'), findsOneWidget);
    expect(find.text('Breaking Bad'), findsNothing);
    expect(find.text('The Bear'), findsNothing);

    // Combine with genre Dramat -> still shows The Last of Us.
    await tester.tap(find.text('Dramat'));
    await tester.pumpAndSettle();
    expect(find.text('The Last of Us'), findsOneWidget);

    // Switch genre to Kryminał (Scroll into view if needed) -> empty for Max.
    await tester.ensureVisible(find.text('Kryminał'));
    await tester.tap(find.text('Dramat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kryminał'));
    await tester.pumpAndSettle();
    expect(find.text('Nie znaleziono seriali.'), findsOneWidget);

    // Clear filters -> returns to Na czasie section with demo series.
    await tester.tap(find.text('Wyczyść filtry'));
    await tester.pumpAndSettle();
    expect(find.text('Wyczyść filtry'), findsNothing);
    expect(find.text('Na czasie w tym tygodniu'), findsOneWidget);
    expect(find.text('The Last of Us'), findsOneWidget);
  });

  testWidgets('searches by text and clearing restores active section',
      (tester) async {
    final tmdb = TmdbService(apiKeyOverride: '');
    final storage = WatchStorage();
    addTearDown(storage.dispose);

    await tester.pumpWidget(_wrapScreen(tmdb, storage));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Breaking');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    expect(find.text('Breaking Bad'), findsOneWidget);
    expect(find.text('The Last of Us'), findsNothing);
    expect(find.text('Na czasie'), findsNothing);

    // Clear search -> returns to Na czasie section.
    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();

    expect(find.text('Na czasie w tym tygodniu'), findsOneWidget);
    expect(find.text('The Last of Us'), findsOneWidget);
  });

  testWidgets('tapping platform filter while searching switches to discover',
      (tester) async {
    final tmdb = TmdbService(apiKeyOverride: '');
    final storage = WatchStorage();
    addTearDown(storage.dispose);

    await tester.pumpWidget(_wrapScreen(tmdb, storage));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Breaking');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Breaking Bad'), findsOneWidget);

    await tester.tap(find.text('Max'));
    await tester.pumpAndSettle();

    expect(find.text('Wyniki filtrowania'), findsOneWidget);
    expect(find.text('The Last of Us'), findsOneWidget);
    expect(find.text('Breaking Bad'), findsNothing);
  });

  testWidgets('shows Na liście badge for series saved in WatchStorage',
      (tester) async {
    final tmdb = TmdbService(apiKeyOverride: '');
    final storage = WatchStorage();
    addTearDown(storage.dispose);

    await storage.addToList(
      const TvSeries(
        id: 100088,
        title: 'The Last of Us',
        overview: 'Demo',
        totalEpisodes: 16,
      ),
    );

    await tester.pumpWidget(_wrapScreen(tmdb, storage));
    await tester.pumpAndSettle();

    expect(find.text('The Last of Us'), findsOneWidget);
    expect(find.text('Na liście'), findsOneWidget);
  });
}
