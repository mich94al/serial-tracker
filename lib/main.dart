import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'firebase_options.dart';
import 'screens/calendar_screen.dart';
import 'screens/my_list_screen.dart';
import 'screens/search_screen.dart';
import 'screens/stats_screen.dart';
import 'services/auth_service.dart';
import 'services/episode_comments_service.dart';
import 'services/notification_service.dart';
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
  final AuthService _auth = AuthService();
  final NotificationService _notifications = NotificationService();
  final EpisodeCommentsService _comments = EpisodeCommentsService();

  @override
  void initState() {
    super.initState();
    _storage.addListener(_onStorageChanged);
    _storage.load();
    _notifications.init().then((_) {
      if (_storage.isLoaded) {
        _notifications.syncNotifications(_storage.allSeries);
      }
    });
  }

  void _onStorageChanged() {
    if (_storage.isLoaded) {
      _notifications.syncNotifications(_storage.allSeries);
    }
  }

  @override
  void dispose() {
    _storage.removeListener(_onStorageChanged);
    _comments.dispose();
    _notifications.dispose();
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
      home: HomeShell(
        tmdb: _tmdb,
        storage: _storage,
        auth: _auth,
        notifications: _notifications,
        commentsService: _comments,
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final AuthService auth;
  final NotificationService notifications;
  final EpisodeCommentsService commentsService;

  const HomeShell({
    super.key,
    required this.tmdb,
    required this.storage,
    required this.auth,
    required this.notifications,
    required this.commentsService,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;
  bool _signingIn = false;

  Future<void> _handleSignIn() async {
    setState(() => _signingIn = true);
    try {
      final user = await widget.auth.signInWithGoogle();
      if (!mounted) return;
      if (user != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Zalogowano jako ${user.email ?? user.displayName ?? "użytkownik"} • synchronizacja aktywna',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nie udało się zalogować: $e')),
      );
    } finally {
      if (mounted) {
        setState(() => _signingIn = false);
      }
    }
  }

  Future<void> _handleSignOut() async {
    await widget.auth.signOut();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Wylogowano. Dane pozostają zapisane lokalnie.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['Moja lista', 'Odkrywaj', 'Kalendarz', 'Statystyki'];
    return AnimatedBuilder(
      animation: widget.storage,
      builder: (context, _) {
        final user = widget.storage.currentUser;
        return Scaffold(
          appBar: AppBar(
            title: Text(titles[_currentIndex]),
            actions: [
              if (_signingIn)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                )
              else if (user == null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton.icon(
                    onPressed: _handleSignIn,
                    icon: const Icon(Icons.login, size: 18),
                    label: const Text('Zaloguj'),
                  ),
                )
              else
                PopupMenuButton<String>(
                  tooltip: user.email ?? 'Konto Google',
                  onSelected: (value) {
                    if (value == 'logout') _handleSignOut();
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem<String>(
                      enabled: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.displayName ?? 'Konto Google',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (user.email != null)
                            Text(
                              user.email!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          const SizedBox(height: 4),
                          const Text(
                            'Synchronizacja Firebase aktywna',
                            style: TextStyle(fontSize: 11, color: Colors.greenAccent),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    const PopupMenuItem<String>(
                      value: 'logout',
                      child: Row(
                        children: [
                          Icon(Icons.logout, size: 18),
                          SizedBox(width: 8),
                          Text('Wyloguj się'),
                        ],
                      ),
                    ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundImage: user.photoURL != null
                          ? NetworkImage(user.photoURL!)
                          : null,
                      child: user.photoURL == null
                          ? Text(
                              (user.displayName ?? user.email ?? 'U')
                                  .substring(0, 1)
                                  .toUpperCase(),
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          body: IndexedStack(
            index: _currentIndex,
            children: [
              MyListScreen(
                tmdb: widget.tmdb,
                storage: widget.storage,
                commentsService: widget.commentsService,
                onGoToSearch: () => setState(() => _currentIndex = 1),
              ),
              SearchScreen(
                tmdb: widget.tmdb,
                storage: widget.storage,
                commentsService: widget.commentsService,
              ),
              CalendarScreen(
                tmdb: widget.tmdb,
                storage: widget.storage,
                notifications: widget.notifications,
                onGoToSearch: () => setState(() => _currentIndex = 1),
              ),
              StatsScreen(
                tmdb: widget.tmdb,
                storage: widget.storage,
                commentsService: widget.commentsService,
                onGoToSearch: () => setState(() => _currentIndex = 1),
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
                label: 'Odkrywaj',
              ),
              NavigationDestination(
                icon: Icon(Icons.calendar_month_outlined),
                selectedIcon: Icon(Icons.calendar_month),
                label: 'Kalendarz',
              ),
              NavigationDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart),
                label: 'Statystyki',
              ),
            ],
          ),
        );
      },
    );
  }
}
