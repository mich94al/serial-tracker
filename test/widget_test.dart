import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:serial_tracker/main.dart';
import 'package:serial_tracker/models/series.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'SerialTrackerApp shows WelcomeScreen and requires offline checkbox before entering app',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const SerialTrackerApp(initialOfflineAccepted: false),
      );
      await tester.pumpAndSettle();

      expect(find.text('ŚledźSerial'), findsOneWidget);
      expect(find.text('Zaloguj się przez Google'), findsOneWidget);
      expect(find.text('Korzystam w trybie offline'), findsOneWidget);

      // Przycisk kontynuacji offline jest nieaktywny przed zaznaczeniem checkboxa.
      final offlineButtonFinder = find.widgetWithText(
        OutlinedButton,
        'Kontynuuj w trybie offline',
      );
      expect(tester.widget<OutlinedButton>(offlineButtonFinder).onPressed, isNull);

      // Zaznaczamy tryb offline i wchodzimy do aplikacji.
      await tester.tap(find.text('Korzystam w trybie offline'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<OutlinedButton>(offlineButtonFinder).onPressed,
        isNotNull,
      );

      await tester.ensureVisible(offlineButtonFinder);
      await tester.pumpAndSettle();
      await tester.tap(offlineButtonFinder);
      await tester.pumpAndSettle();

      expect(find.text('Moja lista'), findsWidgets);
      expect(find.text('Odkrywaj'), findsOneWidget);
      expect(find.text('Kalendarz'), findsOneWidget);
    },
  );

  testWidgets(
    'WelcomeScreen opens InstallShortcutScreen with iOS and Android tabs',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const SerialTrackerApp(initialOfflineAccepted: false),
      );
      await tester.pumpAndSettle();

      final installButton = find.text(
        'Dodaj skrót na ekran główny (iOS / Android)',
      );
      await tester.ensureVisible(installButton);
      await tester.pumpAndSettle();
      await tester.tap(installButton);
      await tester.pumpAndSettle();

      expect(find.text('Dodaj skrót na telefon'), findsOneWidget);
      expect(find.text('iOS (iPhone)'), findsOneWidget);
      expect(find.text('Android'), findsOneWidget);

      await tester.tap(find.text('Android'));
      await tester.pumpAndSettle();
      expect(find.text('Dodaj skrót na Androida'), findsOneWidget);
      expect(find.text('Pobierz najnowszy plik APK'), findsOneWidget);
    },
  );

  testWidgets('SerialTrackerApp renders bottom navigation and sign-in button',
      (tester) async {
    await tester.pumpWidget(
      const SerialTrackerApp(initialOfflineAccepted: true),
    );
    expect(find.text('Moja lista'), findsWidgets);
    expect(find.text('Odkrywaj'), findsOneWidget);
    expect(find.text('Kalendarz'), findsOneWidget);
    expect(find.text('Zaloguj'), findsOneWidget);
  });

  test('WatchedSeries.nextUnwatched advances across seasons', () {
    const series = WatchedSeries(
      seriesId: 1,
      title: 'Test',
      totalEpisodes: 4,
      watchedKeys: {'1_1', '1_2'},
      seasonEpisodeCounts: {1: 2, 2: 2},
    );
    expect(series.nextUnwatchedLabel, 'S02E01');
    expect(series.isCompleted, isFalse);

    final completed = series.copyWith(
      watchedKeys: {'1_1', '1_2', '2_1', '2_2'},
    );
    expect(completed.nextUnwatchedLabel, isNull);
    expect(completed.isCompleted, isTrue);
  });
}
