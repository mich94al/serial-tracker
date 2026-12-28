import 'package:flutter_test/flutter_test.dart';
import 'package:serial_tracker/main.dart';

void main() {
  testWidgets('SerialTrackerApp renders bottom navigation', (tester) async {
    await tester.pumpWidget(const SerialTrackerApp());
    expect(find.text('Moja lista'), findsWidgets);
    expect(find.text('Szukaj'), findsOneWidget);
  });
}
