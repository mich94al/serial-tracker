import 'package:flutter_test/flutter_test.dart';
import 'package:serial_tracker/main.dart';
import 'package:serial_tracker/models/series.dart';

void main() {
  testWidgets('SerialTrackerApp renders bottom navigation and sign-in button',
      (tester) async {
    await tester.pumpWidget(const SerialTrackerApp());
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
