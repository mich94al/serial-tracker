import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import '../models/series.dart';

class NotificationService extends ChangeNotifier {
  static const String globalEnabledKey = 'notifications_global_enabled';
  static const String scheduledIdsKey = 'notifications_scheduled_ids';
  static const String _channelId = 'premieres_channel';
  static const String _channelName = 'Premiery seriali';
  static const String _channelDescription =
      'Przypomnienia o premierach nowych odcinków i sezonów.';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _globalEnabled = false;
  bool _initialized = false;
  bool _disposed = false;
  List<int> _scheduledIds = [];

  NotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  bool get globalEnabled => _globalEnabled;
  bool get isInitialized => _initialized;

  bool get isPlatformSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  List<int> get scheduledIds => List.unmodifiable(_scheduledIds);

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _globalEnabled = prefs.getBool(globalEnabledKey) ?? false;
      final savedIds = prefs.getStringList(scheduledIdsKey) ?? const [];
      _scheduledIds = savedIds
          .map(int.tryParse)
          .whereType<int>()
          .toList();
    } catch (e) {
      debugPrint('Błąd odczytu ustawień powiadomień: $e');
    }

    if (isPlatformSupported) {
      try {
        tz_data.initializeTimeZones();
        try {
          tz.setLocalLocation(tz.getLocation('Europe/Warsaw'));
        } catch (_) {
          tz.setLocalLocation(tz.UTC);
        }

        const settings = InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        );
        final ok = await _plugin.initialize(settings: settings);
        _initialized = ok ?? true;
      } catch (e) {
        _initialized = false;
        debugPrint('Błąd inicjalizacji powiadomień lokalnych: $e');
      }
    }

    _safeNotifyListeners();
  }

  Future<bool> requestPermissions() async {
    if (!isPlatformSupported || !_initialized) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final android = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        final granted = await android?.requestNotificationsPermission();
        return granted ?? false;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = _plugin.resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();
        final granted = await ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        return granted ?? false;
      }
    } catch (e) {
      debugPrint('Błąd podczas proszenia o uprawnienia powiadomień: $e');
    }
    return false;
  }

  Future<bool> setGlobalEnabled(
    bool enabled,
    List<WatchedSeries> currentSeries,
  ) async {
    if (enabled && isPlatformSupported && _initialized) {
      final granted = await requestPermissions();
      if (!granted) {
        _globalEnabled = false;
        await _persistGlobalEnabled(false);
        _safeNotifyListeners();
        await syncNotifications(currentSeries);
        return false;
      }
    }

    _globalEnabled = enabled;
    await _persistGlobalEnabled(enabled);
    _safeNotifyListeners();
    await syncNotifications(currentSeries);
    return _globalEnabled;
  }

  Future<void> _persistGlobalEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(globalEnabledKey, enabled);
    } catch (e) {
      debugPrint('Błąd zapisu stanu powiadomień: $e');
    }
  }

  Future<void> _persistScheduledIds(List<int> ids) async {
    _scheduledIds = List<int>.from(ids);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        scheduledIdsKey,
        ids.map((id) => '$id').toList(),
      );
    } catch (e) {
      debugPrint('Błąd zapisu zaplanowanych ID powiadomień: $e');
    }
  }

  Future<void> syncNotifications(List<WatchedSeries> seriesList) async {
    if (!isPlatformSupported || !_initialized) return;

    try {
      for (final id in _scheduledIds) {
        try {
          await _plugin.cancel(id: id);
        } catch (e) {
          debugPrint('Błąd anulowania powiadomienia $id: $e');
        }
      }
      await _plugin.cancelAll();
    } catch (e) {
      debugPrint('Błąd czyszczenia powiadomień: $e');
    }

    if (!_globalEnabled) {
      await _persistScheduledIds(const []);
      return;
    }

    final newIds = <int>[];
    final seenIds = <int>{};
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );

    for (final series in seriesList) {
      if (!series.notificationsEnabled ||
          series.effectiveStatus == SeriesStatus.dropped) {
        continue;
      }

      final ep = series.nextEpisodeToAir;
      final airDate = ep?.parsedAirDate;
      if (ep == null || airDate == null) continue;

      final scheduledLocal = computeNotificationTime(airDate);
      if (scheduledLocal == null) continue;

      final id = series.seriesId.abs() % 2147483647;
      if (!seenIds.add(id)) continue;

      final isNewSeason = ep.episodeNumber == 1;
      final title = isNewSeason
          ? 'Nowy sezon: ${series.title}'
          : 'Nowy odcinek: ${series.title}';
      final epName = ep.name.trim();
      final body = epName.isNotEmpty
          ? 'Dziś premiera ${ep.code}: $epName'
          : 'Dziś premiera ${ep.code}';

      try {
        final tzScheduled = tz.TZDateTime(
          tz.local,
          scheduledLocal.year,
          scheduledLocal.month,
          scheduledLocal.day,
          scheduledLocal.hour,
          scheduledLocal.minute,
        );
        if (!tzScheduled.isAfter(tz.TZDateTime.now(tz.local))) continue;

        await _plugin.zonedSchedule(
          id: id,
          scheduledDate: tzScheduled,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: title,
          body: body,
          payload: '${series.seriesId}',
        );
        newIds.add(id);
      } catch (e) {
        debugPrint('Błąd planowania powiadomienia dla ${series.title}: $e');
      }
    }

    await _persistScheduledIds(newIds);
  }

  /// Calendar-day difference (airDate - now) independent of DST/time-of-day.
  static int daysUntil(DateTime airDate, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final todayUtc = DateTime.utc(
      reference.year,
      reference.month,
      reference.day,
    );
    final targetUtc = DateTime.utc(
      airDate.year,
      airDate.month,
      airDate.day,
    );
    return targetUtc.difference(todayUtc).inDays;
  }

  static bool isUpcoming(DateTime airDate, {DateTime? now}) {
    return daysUntil(airDate, now: now) >= 0;
  }

  static String formatCountdown(DateTime airDate, {DateTime? now}) {
    final diff = daysUntil(airDate, now: now);
    if (diff == 0) return 'dzisiaj';
    if (diff == 1) return 'jutro';
    if (diff > 1) return 'za $diff dni';
    if (diff == -1) return 'wczoraj';
    return '${-diff} dni temu';
  }

  static DateTime? computeNotificationTime(DateTime airDate, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final target = DateTime(airDate.year, airDate.month, airDate.day, 9, 0);
    return target.isAfter(reference) ? target : null;
  }

  static String formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
