import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthcore/main.dart';
import 'package:healthcore/screens/auth/authenticated_home.dart';
import 'package:healthcore/screens/auth/login_screen.dart';
import 'package:healthcore/screens/auth/registration_screen.dart';
import 'package:healthcore/screens/auth/welcome_screen.dart';
import 'package:healthcore/screens/fitness/fitness_screen.dart';
import 'package:healthcore/screens/health/health_screen.dart';
import 'package:healthcore/screens/nutrition/nutrition_screen.dart';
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
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final todayKey = _dateKey(now);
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
    expect(find.text(_monthTitle(now)), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('$daysInMonth'), findsOneWidget);
    final cells = tester.widgetList<Tooltip>(find.byType(Tooltip)).toList();
    expect(cells, hasLength(daysInMonth));
    expect(
      cells.every(
        (cell) => cell.message?.startsWith('No completed workout') ?? false,
      ),
      isTrue,
    );
    final firstMessage = cells.first.message;
    expect(firstMessage, isNotNull);
    final firstCell = find.descendant(
      of: find.byTooltip(firstMessage!),
      matching: find.byType(DecoratedBox),
    );
    expect(
      (tester.widget<DecoratedBox>(firstCell).decoration as BoxDecoration)
          .color,
      now.day == 1 ? const Color(0xFFADD8E6) : const Color(0xFF8794A3),
    );
    final todayCell = find.descendant(
      of: find.byTooltip('No completed workout on $todayKey'),
      matching: find.byType(DecoratedBox),
    );
    expect(
      (tester.widget<DecoratedBox>(todayCell).decoration as BoxDecoration)
          .color,
      const Color(0xFFADD8E6),
    );
    expect(tester.getSize(firstCell).width, greaterThan(0));
    expect(tester.getSize(firstCell).height, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview heatmap includes workouts from user history', (
    tester,
  ) async {
    final now = DateTime.now();
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final todayKey = _dateKey(now);
    final emptyDate = DateTime(
      now.year,
      now.month,
      now.day < daysInMonth ? now.day + 1 : now.day - 1,
    );
    final emptyKey = _dateKey(emptyDate);
    await tester.pumpWidget(
      MaterialApp(
        home: OverviewScreen(
          userProfile: const {},
          apiClient: _OverviewTestApiClient(
            workouts: [
              {'completed_at': now.toIso8601String()},
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Tooltip), findsNWidgets(daysInMonth));
    final completedTooltip = find.byTooltip('Workout completed on $todayKey');
    final emptyTooltip = find.byTooltip('No completed workout on $emptyKey');
    expect(completedTooltip, findsOneWidget);
    expect(emptyTooltip, findsOneWidget);
    expect(
      (tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: completedTooltip,
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as BoxDecoration)
          .color,
      const Color(0xFFADD8E6),
    );
    expect(
      (tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: emptyTooltip,
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as BoxDecoration)
          .color,
      const Color(0xFF8794A3),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('overview opens Nutrition inside the shared bottom navigation', (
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

    await tester.tap(find.text('Nutrition').first);
    await tester.pumpAndSettle();

    expect(find.byType(FitnessScreen), findsOneWidget);
    expect(find.byType(NutritionScreen), findsOneWidget);
    expect(find.text('Fitness'), findsOneWidget);
    expect(find.text('Health'), findsOneWidget);

    await tester.tap(find.text('Health'));
    await tester.pumpAndSettle();

    expect(find.byType(HealthScreen), findsOneWidget);
    expect(find.text('Fitness'), findsOneWidget);
    expect(find.text('Nutrition'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('welcome screen opens the login screen', (tester) async {
    await tester.pumpWidget(const HealthCoreApp());

    await tester.tap(find.widgetWithText(ElevatedButton, 'Login'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Welcome back'), findsOneWidget);
  });

  testWidgets('login opens the forgot password screen', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));

    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();

    expect(find.text('Reset password'), findsOneWidget);
    expect(find.text('Send reset link'), findsOneWidget);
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
  _OverviewTestApiClient({this.workouts = const []});

  final List<Map<String, dynamic>> workouts;

  @override
  Future<List<Map<String, dynamic>>> getWorkoutHistory() async => workouts;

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

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String _monthTitle(DateTime date) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  return '${months[date.month - 1]} ${date.year}';
}
