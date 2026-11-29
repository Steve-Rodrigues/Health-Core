import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthcore/screens/fitness/workout_flow_screens.dart';
import 'package:healthcore/screens/fitness/workout_history_screen.dart';
import 'package:healthcore/services/api.dart';

void main() {
  testWidgets('a workout-log entry opens its saved details and notes', (
    tester,
  ) async {
    final api = _WorkoutHistoryTestApiClient();
    await tester.pumpWidget(
      MaterialApp(home: WorkoutHistoryScreen(apiClient: api)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Strength session'));
    await tester.pumpAndSettle();

    expect(find.byType(WorkoutHistoryDetailScreen), findsOneWidget);
    expect(find.text('Workout notes'), findsOneWidget);
    expect(find.text('Felt strong today.'), findsOneWidget);
    expect(find.text('Best lift'), findsOneWidget);
    expect(find.textContaining('Squat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('workout completion no longer shows the consistency button', (
    tester,
  ) async {
    const summary = WorkoutSummary(
      workoutTitle: 'Strength session',
      durationMinutes: 30,
      completedExercises: [],
      notes: '',
      dayNumber: 1,
      totalDays: 3,
    );
    await tester.pumpWidget(
      const MaterialApp(home: WorkoutCompleteScreen(summary: summary)),
    );
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();

    expect(find.text('Keep building your consistency.'), findsNothing);
    expect(find.text('UP NEXT'), findsNothing);
    expect(find.text('Finish & Return to Dashboard'), findsOneWidget);
  });
}

class _WorkoutHistoryTestApiClient extends ApiClient {
  @override
  Future<List<Map<String, dynamic>>> getWorkoutHistory() async => [
    {
      'workout_id': 'workout-1',
      'workout_name': 'Strength session',
      'completed_at': DateTime(2026, 11, 28).toIso8601String(),
      'duration': 42,
      'total_sets': 10,
      'total_volume': 1200,
      'notes': 'Felt strong today.',
    },
  ];

  @override
  Future<Map<String, dynamic>> getWorkout(String workoutId) async => {
    'workout_name': 'Strength session',
    'number_exercises': 3,
    'number_sets': 10,
    'total_volume': 1200,
    'best_exercise': {'exercise_name': 'Squat', 'reps': 8, 'weight': 100},
  };
}
