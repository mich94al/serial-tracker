import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'firebase_options.dart';
import 'screens/my_list_screen.dart';
import 'screens/search_screen.dart';
import 'services/tmdb_service.dart';
import 'services/watch_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (_) {
    // Lokalny fallback (SharedPreferences), jeśli Firebase nie jest zainicjalizowany.
  }
  runApp(const SerialTrackerApp());
}

class SerialTrackerApp extends StatefulWidget {
  const SerialTrackerApp({super.key});

  @override
  State<SerialTrackerApp> createState() => _SerialTrackerAppState();
}

class _SerialTrackerAppState extends State<SerialTrackerApp> {
  final TmdbService _tmdb = TmdbService();
  final WatchStorage _storage = WatchStorage();

  @override
  void initState() {
    super.initState();
    _storage.load();
  }

  @override
  void dispose() {
    _storage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Serial Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
      ),
      home: HomeShell(tmdb: _tmdb, storage: _storage),
    );
  }
}

class HomeShell extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;

  const HomeShell({
    super.key,
    required this.tmdb,
    required this.storage,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final titles = ['Moja lista', 'Szukaj seriali'];
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_currentIndex]),
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          MyListScreen(
            tmdb: widget.tmdb,
            storage: widget.storage,
            onGoToSearch: () => setState(() => _currentIndex = 1),
          ),
          SearchScreen(
            tmdb: widget.tmdb,
            storage: widget.storage,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.bookmarks_outlined),
            selectedIcon: Icon(Icons.bookmarks),
            label: 'Moja lista',
          ),
          NavigationDestination(
            icon: Icon(Icons.search_outlined),
            selectedIcon: Icon(Icons.search),
            label: 'Szukaj',
          ),
        ],
      ),
    );
  }
}
