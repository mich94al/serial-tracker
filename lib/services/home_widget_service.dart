import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import '../firebase_options.dart';
import '../models/series.dart';
import 'tmdb_service.dart';
import 'watch_storage.dart';

/// Maksymalna liczba seriali wyświetlanych na widgecie ekranu głównego.
const int kHomeWidgetMaxItems = 3;

/// Pojedynczy wiersz serialu przesyłany do natywnego widgetu Androida.
class HomeWidgetSeriesItem {
  final int seriesId;
  final String title;
  final String nextEpisodeCode;
  final int watchedCount;
  final int totalEpisodes;

  const HomeWidgetSeriesItem({
    required this.seriesId,
    required this.title,
    required this.nextEpisodeCode,
    required this.watchedCount,
    required this.totalEpisodes,
  });
}

/// Zestaw danych przygotowany do wyświetlenia na widgecie Androida.
class HomeWidgetPayload {
  final List<HomeWidgetSeriesItem> watchingItems;
  final String nextPremiereLabel;

  const HomeWidgetPayload({
    required this.watchingItems,
    required this.nextPremiereLabel,
  });
}

/// Obsługa interaktywnego callbacku z przycisku `+1` na widgecie Androida.
@pragma('vm:entry-point')
Future<void> serialTrackerWidgetCallback(Uri? uri) async {
  if (uri == null) return;
  if (uri.scheme != 'serialtracker' || uri.host != 'increment') return;

  final seriesIdStr = uri.queryParameters['seriesId'];
  final seriesId = int.tryParse(seriesIdStr ?? '');
  if (seriesId == null) return;

  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  } catch (_) {
    // Lokalny fallback działa również offline bez Firebase.
  }

  final storage = WatchStorage();
  try {
    await storage.load();
    await storage.markNextEpisodeWatchedWithKey(seriesId, TmdbService());
    await HomeWidgetService.syncWidget(storage.allSeries);
  } finally {
    storage.dispose();
  }
}

/// Zarządza aktualizacją natywnego widgetu na ekranie głównym Androida.
class HomeWidgetService {
  static const String androidWidgetName = 'SerialTrackerWidgetProvider';

  bool _initialized = false;

  /// Rejestruje callback interaktywności (`+1` z ekranu głównego).
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await HomeWidget.registerInteractivityCallback(
        serialTrackerWidgetCallback,
      );
    } catch (_) {
      // Ignoruj w środowisku testowym lub bez kanału natywnego.
    }
  }

  /// Wylicza zawartość widgetu na podstawie aktualnej listy seriali.
  static HomeWidgetPayload buildPayload(
    List<WatchedSeries> series, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final today = DateTime(current.year, current.month, current.day);

    final watching = series
        .where(
          (s) =>
              s.effectiveStatus == SeriesStatus.watching &&
              !s.isNextUnwatchedUnaired(now: current),
        )
        .toList()
      ..sort((a, b) {
        final aUpdated = a.parsedUpdatedAt;
        final bUpdated = b.parsedUpdatedAt;
        if (aUpdated != null && bUpdated != null) {
          final cmp = bUpdated.compareTo(aUpdated);
          if (cmp != 0) return cmp;
        } else if (aUpdated != null) {
          return -1;
        } else if (bUpdated != null) {
          return 1;
        }
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });

    final topItems = <HomeWidgetSeriesItem>[];
    for (final s in watching.take(kHomeWidgetMaxItems)) {
      topItems.add(
        HomeWidgetSeriesItem(
          seriesId: s.seriesId,
          title: s.title,
          nextEpisodeCode: s.nextUnwatchedLabel ?? 'Następny odc.',
          watchedCount: s.watchedKeys.length,
          totalEpisodes: s.totalEpisodes,
        ),
      );
    }

    // Najbliższa nadchodząca premiera (dzisiaj lub w przyszłości).
    WatchedSeries? nearestSeries;
    DateTime? nearestDate;
    for (final s in series) {
      final airDate = s.nextEpisodeToAir?.parsedAirDate;
      if (airDate == null) continue;
      final normalized = DateTime(airDate.year, airDate.month, airDate.day);
      if (normalized.isBefore(today)) continue;
      if (nearestDate == null || normalized.isBefore(nearestDate)) {
        nearestDate = normalized;
        nearestSeries = s;
      }
    }

    String premiereLabel = '';
    if (nearestSeries != null && nearestDate != null) {
      final diffDays = nearestDate.difference(today).inDays;
      final when = switch (diffDays) {
        0 => 'dzisiaj',
        1 => 'jutro',
        _ => 'za $diffDays dni',
      };
      final epCode = nearestSeries.nextEpisodeToAir?.code ?? '';
      final epPart = epCode.isNotEmpty ? ' ($epCode)' : '';
      premiereLabel =
          'Najbliższa premiera: ${nearestSeries.title}$epPart • $when';
    } else if (series.any((s) => s.nextEpisodeToAir != null)) {
      final firstWithAir = series.firstWhere((s) => s.nextEpisodeToAir != null);
      final formatted = formatNextEpisodeAirLabel(
        firstWithAir.nextEpisodeToAir!,
        now: current,
      );
      if (formatted != null) {
        premiereLabel = 'Premiera: ${firstWithAir.title} • $formatted';
      }
    }

    return HomeWidgetPayload(
      watchingItems: topItems,
      nextPremiereLabel: premiereLabel,
    );
  }

  /// Zapisuje aktualne dane widgetu i odświeża natywny AppWidget na Androidzie.
  static Future<void> syncWidget(List<WatchedSeries> series) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final payload = buildPayload(series);
    try {
      await HomeWidget.saveWidgetData<int>(
        'watching_count',
        payload.watchingItems.length,
      );
      for (var i = 0; i < kHomeWidgetMaxItems; i++) {
        if (i < payload.watchingItems.length) {
          final item = payload.watchingItems[i];
          await HomeWidget.saveWidgetData<int>('item_${i}_id', item.seriesId);
          await HomeWidget.saveWidgetData<String>('item_${i}_title', item.title);
          await HomeWidget.saveWidgetData<String>(
            'item_${i}_next',
            item.nextEpisodeCode,
          );
          await HomeWidget.saveWidgetData<String>(
            'item_${i}_progress',
            item.totalEpisodes > 0
                ? '${item.watchedCount}/${item.totalEpisodes}'
                : '${item.watchedCount}',
          );
        } else {
          await HomeWidget.saveWidgetData<int>('item_${i}_id', -1);
          await HomeWidget.saveWidgetData<String>('item_${i}_title', '');
          await HomeWidget.saveWidgetData<String>('item_${i}_next', '');
          await HomeWidget.saveWidgetData<String>('item_${i}_progress', '');
        }
      }
      await HomeWidget.saveWidgetData<String>(
        'next_premiere',
        payload.nextPremiereLabel,
      );
      await HomeWidget.updateWidget(androidName: androidWidgetName);
    } catch (_) {
      // Bezpieczny fallback — widget nie może powodować błędów w aplikacji.
    }
  }
}
