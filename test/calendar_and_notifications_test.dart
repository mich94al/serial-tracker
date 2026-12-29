import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:serial_tracker/screens/calendar_screen.dart';
import 'package:serial_tracker/services/notification_service.dart';
import 'package:serial_tracker/services/tmdb_service.dart';
import 'package:serial_tracker/services/watch_storage.dart';

String _dateOffset(int daysFromNow) {
  final now = DateTime.now();
  final target = DateTime(now.year, now.month, now.day).add(
    Duration(days: daysFromNow),
  );
  return NotificationService.formatDate(target);
}

Future<WatchStorage> _createLoadedStorage(List<WatchedSeries> series) async {
  SharedPreferences.setMockInitialValues({
    'watched_series_v1': jsonEncode(series.map((s) => s.toJson()).toList()),
  });
  final storage = WatchStorage();
  await storage.load();
  return storage;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NotificationService pure helpers', () {
    test('formatCountdown returns Polish labels for relative dates', () {
      final now = DateTime(2026, 6, 15, 14, 30);

      expect(
        NotificationService.formatCountdown(DateTime(2026, 6, 15), now: now),
        'dzisiaj',
      );
      expect(
        NotificationService.formatCountdown(DateTime(2026, 6, 16), now: now),
        'jutro',
      );
      expect(
        NotificationService.formatCountdown(DateTime(2026, 6, 18), now: now),
        'za 3 dni',
      );
      expect(
        NotificationService.formatCountdown(DateTime(2026, 6, 29), now: now),
        'za 14 dni',
      );
      expect(
        NotificationService.formatCountdown(DateTime(2026, 6, 14), now: now),
        'wczoraj',
      );
      expect(
        NotificationService.formatCountdown(DateTime(2026, 6, 12), now: now),
        '3 dni temu',
      );
    });

    test('daysUntil and isUpcoming handle calendar days cleanly across DST', () {
      final springDstDay = DateTime(2026, 3, 29, 0, 30);
      expect(
        NotificationService.daysUntil(DateTime(2026, 3, 30), now: springDstDay),
        1,
      );
      expect(
        NotificationService.isUpcoming(DateTime(2026, 3, 29), now: springDstDay),
        isTrue,
      );
      expect(
        NotificationService.isUpcoming(DateTime(2026, 3, 28), now: springDstDay),
        isFalse,
      );
    });

    test('computeNotificationTime schedules 09:00 only if strictly in future', () {
      final futureDate = DateTime(2026, 6, 20);
      final morning = DateTime(2026, 6, 15, 7, 30);
      final exactNine = DateTime(2026, 6, 15, 9, 0);
      final afterNine = DateTime(2026, 6, 15, 9, 1);

      expect(
        NotificationService.computeNotificationTime(futureDate, now: morning),
        DateTime(2026, 6, 20, 9, 0),
      );
      expect(
        NotificationService.computeNotificationTime(
          DateTime(2026, 6, 15),
          now: morning,
        ),
        DateTime(2026, 6, 15, 9, 0),
      );
      expect(
        NotificationService.computeNotificationTime(
          DateTime(2026, 6, 15),
          now: exactNine,
        ),
        isNull,
      );
      expect(
        NotificationService.computeNotificationTime(
          DateTime(2026, 6, 15),
          now: afterNine,
        ),
        isNull,
      );
      expect(
        NotificationService.computeNotificationTime(
          DateTime(2026, 6, 14),
          now: morning,
        ),
        isNull,
      );
    });
  });

  group('NotificationService lifecycle in test environment', () {
    test('init, toggle, and sync do not throw and persist globalEnabled', () async {
      SharedPreferences.setMockInitialValues({});
      final service = NotificationService();
      addTearDown(service.dispose);

      await service.init();
      expect(service.globalEnabled, isFalse);

      final result = await service.setGlobalEnabled(true, [
        WatchedSeries(
          seriesId: 101,
          title: 'Test Show',
          totalEpisodes: 10,
          watchedKeys: const {},
          nextEpisodeToAir: NextEpisodeInfo(
            seasonNumber: 2,
            episodeNumber: 1,
            name: 'Powrót',
            airDate: _dateOffset(3),
          ),
        ),
      ]);
      expect(result, isTrue);
      expect(service.globalEnabled, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(NotificationService.globalEnabledKey), isTrue);

      await service.syncNotifications(const []);
      final disabledResult = await service.setGlobalEnabled(false, const []);
      expect(disabledResult, isFalse);
      expect(prefs.getBool(NotificationService.globalEnabledKey), isFalse);
    });
  });

  group('CalendarScreen widget', () {
    testWidgets(
      'renders chronological upcoming episodes, badges, TBA section, and excludes dropped series',
      (tester) async {
        final storage = await _createLoadedStorage([
          WatchedSeries(
            seriesId: 1,
            title: 'Wiedźmin',
            totalEpisodes: 24,
            watchedKeys: const {'1_1'},
            nextEpisodeToAir: NextEpisodeInfo(
              seasonNumber: 4,
              episodeNumber: 1,
              name: 'Nowy rozdział',
              airDate: _dateOffset(3),
            ),
          ),
          WatchedSeries(
            seriesId: 2,
            title: 'The Last of Us',
            totalEpisodes: 16,
            watchedKeys: const {'1_1'},
            nextEpisodeToAir: NextEpisodeInfo(
              seasonNumber: 2,
              episodeNumber: 4,
              name: 'Droga przez ruiny',
              airDate: _dateOffset(0),
            ),
          ),
          WatchedSeries(
            seriesId: 3,
            title: 'Porzucony Serial',
            totalEpisodes: 10,
            watchedKeys: const {'1_1'},
            manualStatus: SeriesStatus.dropped,
            nextEpisodeToAir: NextEpisodeInfo(
              seasonNumber: 1,
              episodeNumber: 2,
              name: 'Nie powinien być widoczny',
              airDate: _dateOffset(1),
            ),
          ),
          WatchedSeries(
            seriesId: 4,
            title: 'Czekający Serial',
            totalEpisodes: 10,
            watchedKeys: const {
              '1_1', '1_2', '1_3', '1_4', '1_5',
              '1_6', '1_7', '1_8', '1_9', '1_10',
            },
            tmdbStatus: 'Returning Series',
          ),
        ]);
        addTearDown(storage.dispose);

        final notifications = NotificationService();
        addTearDown(notifications.dispose);
        await notifications.init();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CalendarScreen(
                tmdb: TmdbService(),
                storage: storage,
                notifications: notifications,
                onGoToSearch: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Powiadomienia o premierach'), findsOneWidget);
        expect(find.text('The Last of Us'), findsOneWidget);
        expect(find.text('dzisiaj'), findsOneWidget);
        expect(find.text('S02E04'), findsOneWidget);

        expect(find.text('Wiedźmin'), findsOneWidget);
        expect(find.text('za 3 dni'), findsOneWidget);
        expect(find.text('S04E01'), findsOneWidget);
        expect(find.text('Nowy sezon'), findsOneWidget);

        // Chronological order: The Last of Us (today) before Wiedźmin (+3 days)
        final lastOfUsY = tester.getTopLeft(find.text('The Last of Us')).dy;
        final witcherY = tester.getTopLeft(find.text('Wiedźmin')).dy;
        expect(lastOfUsY, lessThan(witcherY));

        // Dropped series excluded
        expect(find.text('Porzucony Serial'), findsNothing);

        // TBA section shown
        expect(find.text('Oczekują na datę premiery'), findsOneWidget);
        expect(find.text('Czekający Serial'), findsOneWidget);
        expect(find.text('Data premiery nieznana'), findsOneWidget);
      },
    );

    testWidgets(
      'global switch and per-series notification bell toggle state cleanly',
      (tester) async {
        final storage = await _createLoadedStorage([
          WatchedSeries(
            seriesId: 10,
            title: 'The Bear',
            totalEpisodes: 20,
            watchedKeys: const {'1_1'},
            notificationsEnabled: true,
            nextEpisodeToAir: NextEpisodeInfo(
              seasonNumber: 4,
              episodeNumber: 2,
              name: 'Serwis',
              airDate: _dateOffset(1),
            ),
          ),
        ]);
        addTearDown(storage.dispose);

        final notifications = NotificationService();
        addTearDown(notifications.dispose);
        await notifications.init();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CalendarScreen(
                tmdb: TmdbService(),
                storage: storage,
                notifications: notifications,
                onGoToSearch: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(notifications.globalEnabled, isFalse);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(notifications.globalEnabled, isTrue);

        expect(storage.getSeries(10)?.notificationsEnabled, isTrue);
        await tester.tap(
          find.byTooltip('Wyłącz powiadomienia dla tego serialu'),
        );
        await tester.pumpAndSettle();
        expect(storage.getSeries(10)?.notificationsEnabled, isFalse);
        expect(
          find.byTooltip('Włącz powiadomienia dla tego serialu'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'renders empty state with refresh and discover buttons when no upcoming episodes exist',
      (tester) async {
        final storage = await _createLoadedStorage(const []);
        addTearDown(storage.dispose);

        final notifications = NotificationService();
        addTearDown(notifications.dispose);
        await notifications.init();

        var searchTapped = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CalendarScreen(
                tmdb: TmdbService(),
                storage: storage,
                notifications: notifications,
                onGoToSearch: () => searchTapped = true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Brak nadchodzących premier'), findsOneWidget);
        expect(find.text('Odśwież z TMDB'), findsOneWidget);
        expect(find.text('Odkrywaj seriale'), findsOneWidget);

        await tester.tap(find.text('Odkrywaj seriale'));
        await tester.pump();
        expect(searchTapped, isTrue);
      },
    );
  });
}
