import 'package:flutter_test/flutter_test.dart';
import 'package:offline_communication/main.dart';

void main() {
  testWidgets('App builds without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const ConnectedReliefApp());
    await tester.pumpAndSettle();

    // Verify the app root is present.
    expect(find.byType(ConnectedReliefApp), findsOneWidget);
  });
}