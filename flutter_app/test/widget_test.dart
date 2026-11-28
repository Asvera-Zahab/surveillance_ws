import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/main.dart';

void main() {
  testWidgets('console shows title, sidebar and connect button', (tester) async {
    await tester.pumpWidget(const SurveillanceApp());
    expect(find.text('Surveillance Console'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Launcher'), findsOneWidget);
  });
}
