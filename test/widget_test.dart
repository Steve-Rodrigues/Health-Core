import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthcore/main.dart';
import 'package:healthcore/screens/auth/authenticated_home.dart';
import 'package:healthcore/screens/auth/login_screen.dart';
import 'package:healthcore/screens/auth/registration_screen.dart';
import 'package:healthcore/screens/auth/welcome_screen.dart';
import 'package:healthcore/screens/home/overview_screen.dart';
import 'package:healthcore/services/api.dart';

void main() {
  test('survey is complete only when all onboarding fields are saved', () {
    expect(
      AuthenticatedHome.isSurveyComplete({
        'current_weight': 150,
        'goal_weight': 140,
        'workouts_per_week_goal': 3,
        'sleep_goal': 8,
        'height': 170,
      }),
      isTrue,
    );
    expect(
      AuthenticatedHome.isSurveyComplete({
        'current_weight': 150,
        'goal_weight': null,
        'workouts_per_week_goal': 3,
        'sleep_goal': 8,
        'height': 170,
      }),
      isFalse,
    );
  });

  testWidgets('starts at the welcome screen when auth is not configured', (
    tester,
  ) async {
    await tester.pumpWidget(const HealthCoreApp());

    expect(find.byType(AuthGate), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text('Welcome to\nHealthCore'), findsOneWidget);
  });

  testWidgets('overview shows Fitness, Nutrition, and Health summaries', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OverviewScreen(
          userProfile: {
            'current_weight': 150,
            'goal_weight': 140,
            'workouts_per_week_goal': 3,
            'sleep_goal': 8,
            'height': 170,
          },
          apiClient: _OverviewTestApiClient(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fitness'), findsOneWidget);
    expect(find.text('Nutrition'), findsOneWidget);
    expect(find.text('Health'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('welcome screen opens the login screen', (tester) async {
    await tester.pumpWidget(const HealthCoreApp());

    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('welcome screen opens the registration screen', (tester) async {
    await tester.pumpWidget(const HealthCoreApp());

    await tester.tap(
      find.widgetWithText(ElevatedButton, 'Create a new Account'),
    );
    await tester.pumpAndSettle();

    expect(find.byType(RegistrationScreen), findsOneWidget);
    expect(find.text('Start your journey'), findsOneWidget);
  });
}

class _OverviewTestApiClient extends ApiClient {
  @override
  Future<List<Map<String, dynamic>>> getWelcomeWorkouts(
    DateTime startDate,
  ) async => [];

  @override
  Future<Map<String, dynamic>> getNutritionSummary(DateTime day) async => {
    'macros_consumed_counts': {
      'calories': 1000,
      'protein': 50,
      'fat': 30,
      'carbs': 100,
    },
    'macro_goals': {'calories': 2000, 'protein': 100, 'fat': 60, 'carbs': 200},
  };

  @override
  Future<List<Map<String, dynamic>>> getWelcomeSleep(
    DateTime currentDate,
  ) async => [];

  @override
  Future<Map<String, dynamic>?> getMyProgram() async => null;
}
