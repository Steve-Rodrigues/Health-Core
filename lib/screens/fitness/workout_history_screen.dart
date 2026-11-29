import 'package:flutter/material.dart';

import '../../services/api.dart';

const _workoutNavy = Color(0xFF062D63);
const _workoutBlue = Color(0xFF086AC7);
const _workoutPaleBlue = Color(0xFFE5F4FF);

class WorkoutHistoryScreen extends StatefulWidget {
  const WorkoutHistoryScreen({super.key, this.apiClient});

  final ApiClient? apiClient;

  @override
  State<WorkoutHistoryScreen> createState() => _WorkoutHistoryScreenState();
}

class _WorkoutHistoryScreenState extends State<WorkoutHistoryScreen> {
  late final ApiClient _api;
  late Future<List<Map<String, dynamic>>> _history;

  @override
  void initState() {
    super.initState();
    _api = widget.apiClient ?? ApiClient();
    _history = _api.getWorkoutHistory();
  }

  void _reload() {
    setState(() {
      _history = _api.getWorkoutHistory();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _workoutNavy,
      appBar: AppBar(
        title: const Text('Workout log'),
        backgroundColor: _workoutNavy,
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _history,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.white),
            );
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final message = error is ApiException
                ? error.message
                : 'Could not load your workout log.';
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      message,
                      style: const TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _reload,
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          final workouts = snapshot.data ?? [];
          if (workouts.isEmpty) {
            return const Center(
              child: Text(
                'Completed workouts will appear here.',
                style: TextStyle(color: Colors.white),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(18),
            itemCount: workouts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final workout = workouts[index];
              final workoutId = _workoutId(workout);
              final completedAt = workout['completed_at'];
              final completed = completedAt is String
                  ? DateTime.tryParse(completedAt)?.toLocal()
                  : null;
              final date = completed == null
                  ? 'Date unavailable'
                  : '${completed.month}/${completed.day}/${completed.year}';
              final volume = _number(workout['total_volume']).round();
              final duration = _number(workout['duration']).round();
              final sets = _number(
                workout['total_sets'] ?? workout['number_sets'],
              ).round();
              return Card(
                color: _workoutPaleBlue,
                child: ListTile(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => WorkoutHistoryDetailScreen(
                        workout: workout,
                        apiClient: _api,
                      ),
                    ),
                  ),
                  title: Text(
                    workout['workout_name'] as String? ?? 'Workout',
                    style: const TextStyle(
                      color: _workoutNavy,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text('$date · $duration min · $sets sets'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$volume lb\nvolume',
                        textAlign: TextAlign.end,
                        style: const TextStyle(color: _workoutNavy),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        workoutId == null ? Icons.info_outline : Icons.chevron_right,
                        color: _workoutBlue,
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class WorkoutHistoryDetailScreen extends StatefulWidget {
  const WorkoutHistoryDetailScreen({
    super.key,
    required this.workout,
    this.apiClient,
  });

  final Map<String, dynamic> workout;
  final ApiClient? apiClient;

  @override
  State<WorkoutHistoryDetailScreen> createState() =>
      _WorkoutHistoryDetailScreenState();
}

class _WorkoutHistoryDetailScreenState
    extends State<WorkoutHistoryDetailScreen> {
  late final Future<Map<String, dynamic>> _details;

  @override
  void initState() {
    super.initState();
    final api = widget.apiClient ?? ApiClient();
    final id = _workoutId(widget.workout);
    _details = id == null ? Future.value(widget.workout) : api.getWorkout(id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _workoutPaleBlue,
      appBar: AppBar(
        title: const Text('Workout details'),
        backgroundColor: _workoutNavy,
        foregroundColor: Colors.white,
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _details,
        builder: (context, snapshot) {
          final workout = {...widget.workout, ...?snapshot.data};
          final error = snapshot.error;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (snapshot.connectionState != ConnectionState.done)
                const LinearProgressIndicator(color: _workoutBlue),
              if (error != null) ...[
                Text(
                  error is ApiException
                      ? error.message
                      : 'Could not load more workout details.',
                  style: const TextStyle(color: Colors.redAccent),
                ),
                const SizedBox(height: 12),
              ],
              _buildSummary(workout),
              const SizedBox(height: 16),
              _buildNotes(workout),
              if (_exerciseList(workout).isNotEmpty) ...[
                const SizedBox(height: 16),
                _buildExercises(_exerciseList(workout)),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildSummary(Map<String, dynamic> workout) {
    final completedAt = workout['completed_at'];
    final completed = completedAt is String
        ? DateTime.tryParse(completedAt)?.toLocal()
        : null;
    final date = completed == null
        ? 'Date unavailable'
        : '${completed.month}/${completed.day}/${completed.year}';
    final duration = _number(workout['duration']).round();
    final sets = _number(
      workout['total_sets'] ?? workout['number_sets'],
    ).round();
    final exercises = _number(
      workout['number_exercises'] ?? workout['total_exercises'],
    ).round();
    final volume = _number(workout['total_volume']).round();
    final best = workout['best_exercise'];

    return _DetailCard(
      title: workout['workout_name'] as String? ?? 'Workout',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(date, style: const TextStyle(color: Colors.black54)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 18,
            runSpacing: 12,
            children: [
              _Stat(label: 'Duration', value: '$duration min'),
              _Stat(label: 'Exercises', value: '$exercises'),
              _Stat(label: 'Sets', value: '$sets'),
              _Stat(label: 'Volume', value: '$volume lb'),
            ],
          ),
          if (best is Map<String, dynamic>) ...[
            const Divider(height: 28),
            const Text(
              'Best lift',
              style: TextStyle(
                color: _workoutNavy,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${best['exercise_name'] ?? best['name'] ?? 'Exercise'} · '
              '${_number(best['reps']).round()} reps @ '
              '${_number(best['weight']).round()} lb',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNotes(Map<String, dynamic> workout) {
    final notes = _text(workout['notes']).trim().isNotEmpty
        ? _text(workout['notes']).trim()
        : _text(workout['workout_notes']).trim();
    return _DetailCard(
      title: 'Workout notes',
      child: Text(
        notes.isEmpty ? 'No notes were added.' : notes,
        style: const TextStyle(height: 1.4),
      ),
    );
  }

  Widget _buildExercises(List<Map<String, dynamic>> exercises) {
    return _DetailCard(
      title: 'Exercises',
      child: Column(
        children: [
          for (final exercise in exercises)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                _text(
                  exercise['exercise_name'] ??
                      exercise['name'] ??
                      exercise['exercise'],
                ).ifEmpty('Exercise'),
                style: const TextStyle(
                  color: _workoutNavy,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(_exerciseSummary(exercise)),
            ),
        ],
      ),
    );
  }
}

class _DetailCard extends StatelessWidget {
  const _DetailCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: _workoutNavy,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: const TextStyle(
          color: _workoutNavy,
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
      ),
      Text(label, style: const TextStyle(color: Colors.black54, fontSize: 12)),
    ],
  );
}

String? _workoutId(Map<String, dynamic> workout) {
  final id = workout['workout_id'] ?? workout['id'];
  return id is String && id.trim().isNotEmpty ? id : null;
}

double _number(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}

String _text(Object? value) => value is String ? value : '';

List<Map<String, dynamic>> _exerciseList(Map<String, dynamic> workout) {
  final raw = workout['exercises'] ?? workout['lift_data'];
  return raw is List ? raw.whereType<Map<String, dynamic>>().toList() : [];
}

String _exerciseSummary(Map<String, dynamic> exercise) {
  final sets = exercise['sets'];
  final reps = exercise['reps'];
  final weight = exercise['weight'];
  final values = <String>[];
  if (sets is num) values.add('${sets.toInt()} sets');
  if (reps is num) values.add('${reps.toInt()} reps');
  if (weight is num) values.add('${weight.toString()} lb');
  return values.isEmpty ? 'Exercise details unavailable' : values.join(' · ');
}

extension on String {
  String ifEmpty(String value) => isEmpty ? value : this;
}
