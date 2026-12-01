import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthcore/screens/fitness/body_weight_screen.dart';
import 'package:healthcore/screens/fitness/fitness_screen.dart';
import 'package:healthcore/services/api.dart';

void main() {
  testWidgets('Fitness Weight action opens without a layout exception', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: FitnessScreen()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Weight'));
    await tester.tap(find.text('Weight'));
    await tester.pumpAndSettle();

    expect(find.byType(BodyWeightScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('weight history failures show a retry action', (tester) async {
    final api = _BodyWeightTestApiClient();
    await tester.pumpWidget(
      MaterialApp(home: BodyWeightScreen(apiClient: api)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Weight history unavailable'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(api.loadCount, 2);
    expect(find.text('Weight history unavailable'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField), '70');
    await tester.tap(find.text('Log'));
    await tester.pumpAndSettle();

    expect(api.loggedWeight, 70);
    expect(api.loadCount, 3);
    expect(tester.takeException(), isNull);
  });
}

class _BodyWeightTestApiClient extends ApiClient {
  int loadCount = 0;
  double? loggedWeight;

  @override
  Future<List<Map<String, dynamic>>> getBodyWeights() async {
    loadCount++;
    if (loadCount == 1) {
      throw const ApiException(503, 'Weight history unavailable');
    }
    return [];
  }

  @override
  Future<void> logBodyWeight(double weight) async {
    loggedWeight = weight;
  }
}
