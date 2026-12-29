import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppThemeChoice {
  system,
  light,
  dark,
  amoled;

  String get labelPl => switch (this) {
        AppThemeChoice.system => 'Systemowy',
        AppThemeChoice.light => 'Jasny',
        AppThemeChoice.dark => 'Ciemny',
        AppThemeChoice.amoled => 'AMOLED (czarny)',
      };

  String get storageKey => switch (this) {
        AppThemeChoice.system => 'system',
        AppThemeChoice.light => 'light',
        AppThemeChoice.dark => 'dark',
        AppThemeChoice.amoled => 'amoled',
      };

  static AppThemeChoice fromStorageKey(String? value) {
    for (final choice in AppThemeChoice.values) {
      if (choice.storageKey == value) return choice;
    }
    return AppThemeChoice.dark;
  }
}

/// Zarządza motywem aplikacji (Systemowy / Jasny / Ciemny / AMOLED)
/// oraz ustawieniem dynamicznych kolorów z plakatu.
class ThemeSettings extends ChangeNotifier {
  static const String _themeKey = 'app_theme_choice_v1';
  static const String _dynamicPosterKey = 'dynamic_poster_colors_v1';

  AppThemeChoice _themeChoice = AppThemeChoice.dark;
  bool _dynamicPosterColors = true;
  bool _loaded = false;

  AppThemeChoice get themeChoice => _themeChoice;
  bool get dynamicPosterColors => _dynamicPosterColors;
  bool get isLoaded => _loaded;
  bool get isAmoled => _themeChoice == AppThemeChoice.amoled;

  ThemeMode get themeMode => switch (_themeChoice) {
        AppThemeChoice.system => ThemeMode.system,
        AppThemeChoice.light => ThemeMode.light,
        AppThemeChoice.dark => ThemeMode.dark,
        AppThemeChoice.amoled => ThemeMode.dark,
      };

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedTheme = prefs.getString(_themeKey);
    if (savedTheme != null) {
      _themeChoice = AppThemeChoice.fromStorageKey(savedTheme);
    }
    _dynamicPosterColors = prefs.getBool(_dynamicPosterKey) ?? true;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setThemeChoice(AppThemeChoice choice) async {
    if (_themeChoice == choice) return;
    _themeChoice = choice;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeKey, choice.storageKey);
  }

  Future<void> setDynamicPosterColors(bool enabled) async {
    if (_dynamicPosterColors == enabled) return;
    _dynamicPosterColors = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_dynamicPosterKey, enabled);
  }

  ThemeData buildLightTheme({ColorScheme? overrideScheme}) {
    final scheme = overrideScheme ??
        ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.light,
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
    );
  }

  ThemeData buildDarkTheme({ColorScheme? overrideScheme}) {
    final baseScheme = overrideScheme ??
        ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        );

    if (!isAmoled) {
      return ThemeData(
        useMaterial3: true,
        colorScheme: baseScheme,
      );
    }

    final amoledScheme = baseScheme.copyWith(
      surface: const Color(0xFF000000),
      surfaceContainerLowest: const Color(0xFF000000),
      surfaceContainerLow: const Color(0xFF0B0B0D),
      surfaceContainer: const Color(0xFF121216),
      surfaceContainerHigh: const Color(0xFF18181D),
      surfaceContainerHighest: const Color(0xFF202027),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: amoledScheme,
      scaffoldBackgroundColor: const Color(0xFF000000),
      canvasColor: const Color(0xFF000000),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF000000),
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Color(0xFF000000),
      ),
    );
  }

  /// Tworzy lokalny [ThemeData] dla ekranu szczegółów na podstawie palety wyekstrahowanej z plakatu,
  /// zachowując pełny kontrast i tryb AMOLED.
  ThemeData applyDynamicScheme(ThemeData baseTheme, ColorScheme extracted) {
    if (baseTheme.brightness == Brightness.light) {
      return buildLightTheme(overrideScheme: extracted);
    }
    return buildDarkTheme(overrideScheme: extracted);
  }
}
