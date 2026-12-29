import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'models/series.dart';
import 'screens/calendar_screen.dart';
import 'screens/install_shortcut_screen.dart';
import 'screens/my_list_screen.dart';
import 'screens/search_screen.dart';
import 'screens/settings_sheet.dart';
import 'screens/stats_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/auth_service.dart';
import 'services/episode_comments_service.dart';
import 'services/home_widget_service.dart';
import 'services/notification_service.dart';
import 'services/theme_settings.dart';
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
  final bool? initialOfflineAccepted;

  const SerialTrackerApp({super.key, this.initialOfflineAccepted});

  @override
  State<SerialTrackerApp> createState() => _SerialTrackerAppState();
}

class _SerialTrackerAppState extends State<SerialTrackerApp> {
  static const String _offlineAcceptedKey = 'onboarding_offline_accepted';

  final TmdbService _tmdb = TmdbService();
  final WatchStorage _storage = WatchStorage();
  final AuthService _auth = AuthService();
  final NotificationService _notifications = NotificationService();
  final EpisodeCommentsService _comments = EpisodeCommentsService();
  final ThemeSettings _themeSettings = ThemeSettings();
  final HomeWidgetService _homeWidget = HomeWidgetService();

  bool _offlineAccepted = false;
  bool _onboardingLoaded = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialOfflineAccepted != null) {
      _offlineAccepted = widget.initialOfflineAccepted!;
      _onboardingLoaded = true;
    } else {
      _loadOnboardingState();
    }
    _themeSettings.load();
    _storage.addListener(_onStorageChanged);
    _storage.load();
    _homeWidget.init();
    _notifications.init().then((_) {
      if (_storage.isLoaded) {
        _notifications.syncNotifications(_storage.allSeries);
      }
    });
  }

  Future<void> _loadOnboardingState() async {
    bool accepted = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      accepted = prefs.getBool(_offlineAcceptedKey) ?? false;
    } catch (_) {
      accepted = false;
    }
    if (!mounted) return;
    setState(() {
      _offlineAccepted = accepted;
      _onboardingLoaded = true;
    });
  }

  Future<void> _acceptOfflineMode() async {
    setState(() {
      _offlineAccepted = true;
      _onboardingLoaded = true;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_offlineAcceptedKey, true);
    } catch (_) {}
  }

  Future<void> _resetOnboardingOnSignOut() async {
    setState(() {
      _offlineAccepted = false;
      _onboardingLoaded = true;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_offlineAcceptedKey);
    } catch (_) {}
  }

  void _onStorageChanged() {
    if (_storage.isLoaded) {
      _notifications.syncNotifications(_storage.allSeries);
      HomeWidgetService.syncWidget(_storage.allSeries);
    }
  }

  @override
  void dispose() {
    _storage.removeListener(_onStorageChanged);
    _themeSettings.dispose();
    _comments.dispose();
    _notifications.dispose();
    _storage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_themeSettings, _storage]),
      builder: (context, _) {
        final isSignedIn = _storage.currentUser != null;
        final Widget homeWidget;
        if (isSignedIn || _offlineAccepted) {
          homeWidget = HomeShell(
            tmdb: _tmdb,
            storage: _storage,
            auth: _auth,
            notifications: _notifications,
            commentsService: _comments,
            themeSettings: _themeSettings,
            onSignedOut: _resetOnboardingOnSignOut,
          );
        } else if (!_onboardingLoaded) {
          homeWidget = const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        } else {
          homeWidget = WelcomeScreen(
            auth: _auth,
            onContinueOffline: _acceptOfflineMode,
            onSignedIn: () {
              if (mounted) setState(() {});
            },
          );
        }

        return MaterialApp(
          title: 'ŚledźSerial',
          debugShowCheckedModeBanner: false,
          themeMode: _themeSettings.themeMode,
          theme: _themeSettings.buildLightTheme(),
          darkTheme: _themeSettings.buildDarkTheme(),
          routes: {
            '/install': (_) => const InstallShortcutScreen(),
          },
          home: homeWidget,
        );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  final TmdbService tmdb;
  final WatchStorage storage;
  final AuthService auth;
  final NotificationService notifications;
  final EpisodeCommentsService commentsService;
  final ThemeSettings? themeSettings;
  final VoidCallback? onSignedOut;

  const HomeShell({
    super.key,
    required this.tmdb,
    required this.storage,
    required this.auth,
    required this.notifications,
    required this.commentsService,
    this.themeSettings,
    this.onSignedOut,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final ValueNotifier<MediaType> _searchMediaTypeNotifier =
      ValueNotifier<MediaType>(MediaType.tv);
  int _currentIndex = 0;
  bool _signingIn = false;

  @override
  void dispose() {
    _searchMediaTypeNotifier.dispose();
    super.dispose();
  }

  void _openSearchFor(MediaType mediaType) {
    _searchMediaTypeNotifier.value = mediaType;
    setState(() => _currentIndex = 1);
  }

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
    widget.onSignedOut?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Wylogowano. Dane pozostają zapisane lokalnie.'),
      ),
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
            leadingWidth: 48,
            leading: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    'assets/icon/sledzserial.png',
                    width: 34,
                    height: 34,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
            titleSpacing: 10,
            title: Text(titles[_currentIndex]),
            actions: [
              if (widget.themeSettings != null)
                IconButton(
                  tooltip: 'Ustawienia wyglądu i cache',
                  icon: const Icon(Icons.settings_outlined),
                  onPressed: () {
                    showAppSettingsSheet(
                      context,
                      themeSettings: widget.themeSettings!,
                      tmdb: widget.tmdb,
                    );
                  },
                ),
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
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.greenAccent,
                            ),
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
          body: Column(
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: widget.tmdb.cache.isUsingOfflineCache,
                builder: (context, isOffline, _) {
                  if (!isOffline) return const SizedBox.shrink();
                  final scheme = Theme.of(context).colorScheme;
                  return Material(
                    color: scheme.tertiaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.cloud_off,
                            size: 16,
                            color: scheme.onTertiaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Tryb offline — wyświetlane dane pochodzą z pamięci podręcznej.',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: scheme.onTertiaryContainer,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              Expanded(
                child: IndexedStack(
                  index: _currentIndex,
                  children: [
                    MyListScreen(
                      tmdb: widget.tmdb,
                      storage: widget.storage,
                      commentsService: widget.commentsService,
                      themeSettings: widget.themeSettings,
                      onGoToSearch: () => _openSearchFor(MediaType.tv),
                      onGoToSearchWithType: _openSearchFor,
                    ),
                    SearchScreen(
                      tmdb: widget.tmdb,
                      storage: widget.storage,
                      commentsService: widget.commentsService,
                      themeSettings: widget.themeSettings,
                      mediaTypeNotifier: _searchMediaTypeNotifier,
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
                      themeSettings: widget.themeSettings,
                      onGoToSearch: () => setState(() => _currentIndex = 1),
                    ),
                  ],
                ),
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
