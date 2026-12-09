import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/api.dart';
import '../fitness/fitness_screen.dart';

const _overviewBlue = Color(0xFF062D63);
const _overviewCard = Color(0xFFE5F4FF);
const _overviewInk = Color(0xFF062D63);
const _overviewGraph = Color(0xFF062D63);

class OverviewScreen extends StatefulWidget {
  const OverviewScreen({super.key, required this.userProfile, this.apiClient});

  final Map<String, dynamic> userProfile;
  final ApiClient? apiClient;

  @override
  State<OverviewScreen> createState() => _OverviewScreenState();
}

class _OverviewScreenState extends State<OverviewScreen> {
  late final _api = widget.apiClient ?? ApiClient();
  Map<String, dynamic>? _nutrition;
  List<Map<String, dynamic>> _sleepHistory = [];
  Map<String, dynamic>? _program;
  Set<String> _workoutDays = {};
  String? _fitnessError;
  String? _nutritionError;
  String? _sleepError;
  String? _programError;
  bool _loadingFitness = true;
  bool _loadingNutrition = true;
  bool _loadingSleep = true;

  DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  DateTime get _heatmapMonth {
    final today = _today;
    return DateTime(today.year, today.month);
  }

  String get _heatmapMonthLabel {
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
    final month = _heatmapMonth;
    return '${months[month.month - 1]} ${month.year}';
  }

  @override
  void initState() {
    super.initState();
    _loadOverview();
  }

  Future<void> _loadOverview() async {
    await Future.wait([
      _loadFitness(),
      _loadNutrition(),
      _loadSleep(),
      _loadProgram(),
    ]);
  }

  Future<void> _loadFitness() async {
    setState(() {
      _loadingFitness = true;
      _fitnessError = null;
    });
    try {
      final workouts = await _api.getWorkoutHistory();
      final completedDays = <String>{};
      for (final workout in workouts) {
        final value = workout['completed_at'];
        if (value is! String) continue;
        final completedAt = DateTime.tryParse(value)?.toLocal();
        if (completedAt == null) continue;
        completedDays.add(_dateKey(completedAt));
      }
      if (!mounted) return;
      setState(() {
        _workoutDays = completedDays;
        _loadingFitness = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _fitnessError = error.message;
        _loadingFitness = false;
      });
    }
  }

  Future<void> _loadNutrition() async {
    setState(() {
      _loadingNutrition = true;
      _nutritionError = null;
    });
    try {
      final summary = await _api.getNutritionSummary(_today);
      if (!mounted) return;
      setState(() {
        _nutrition = summary;
        _loadingNutrition = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _nutritionError = error.message;
        _loadingNutrition = false;
      });
    }
  }

  Future<void> _loadSleep() async {
    setState(() {
      _loadingSleep = true;
      _sleepError = null;
    });
    try {
      final history = await _api.getWelcomeSleep(_today);
      if (!mounted) return;
      setState(() {
        _sleepHistory = history;
        _loadingSleep = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _sleepError = error.message;
        _loadingSleep = false;
      });
    }
  }

  Future<void> _loadProgram() async {
    setState(() => _programError = null);
    try {
      final program = await _api.getMyProgram();
      if (!mounted) return;
      setState(() => _program = program);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _programError = error.message);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _loadOverview();
  }

  @override
  Widget build(BuildContext context) {
    final consumed = _nutrition?['macros_consumed_counts'] as Map? ?? {};
    final goals = _nutrition?['macro_goals'] as Map?;
    final proteinRemaining = goals?['protein'] is num
        ? math.max(
            0,
            ((goals!['protein'] as num) - (consumed['protein'] as num? ?? 0))
                .round(),
          )
        : null;
    final sleepGoal = widget.userProfile['sleep_goal'] as num?;

    return Scaffold(
      backgroundColor: _overviewBlue,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadOverview,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 30, 18, 28),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _greeting(),
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'HealthCore',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '“Without health, Nothing else matters.”',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 15,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 236,
                child: _OverviewTile(
                  title: 'Fitness',
                  subtitle: _heatmapMonthLabel,
                  onTap: () => _open(const FitnessScreen()),
                  child: _loadingFitness
                      ? const _TileLoading()
                      : _fitnessError != null
                      ? _TileError(
                          message: _fitnessError!,
                          onRetry: _loadFitness,
                        )
                      : _WorkoutHeatmap(
                          month: _heatmapMonth,
                          today: _today,
                          completedDays: _workoutDays,
                        ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 238,
                      child: _OverviewTile(
                        title: 'Nutrition',
                        subtitle: _nutritionError != null
                            ? 'Unable to load today'
                            : _calorieSummary(_nutrition),
                        onTap: () => _open(const FitnessScreen(initialTab: 1)),
                        child: _loadingNutrition
                            ? const _TileLoading()
                            : _nutritionError != null
                            ? _TileError(
                                message: _nutritionError!,
                                onRetry: _loadNutrition,
                              )
                            : _MacroBars(consumed: consumed, goals: goals),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 238,
                      child: _OverviewTile(
                        title: 'Health',
                        subtitle: _sleepError != null
                            ? 'Unable to load this week'
                            : _sleepSummary(_sleepHistory),
                        onTap: () => _open(const FitnessScreen(initialTab: 2)),
                        child: _loadingSleep
                            ? const _TileLoading()
                            : _sleepError != null
                            ? _TileError(
                                message: _sleepError!,
                                onRetry: _loadSleep,
                              )
                            : _SleepChart(history: _sleepHistory),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _TodaySummary(
                workout: _programError == null
                    ? (_program?['name'] as String? ?? 'Find a workout program')
                    : 'Workout details unavailable',
                protein: proteinRemaining == null
                    ? 'Log today’s nutrition'
                    : '$proteinRemaining g protein to go',
                sleep: sleepGoal == null
                    ? 'Set a nightly sleep goal'
                    : '${_formatHours(sleepGoal.toDouble())} nightly sleep goal',
                onWorkoutTap: () => _open(const FitnessScreen()),
                onNutritionTap: () => _open(const FitnessScreen(initialTab: 1)),
                onHealthTap: () => _open(const FitnessScreen(initialTab: 2)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  String _calorieSummary(Map<String, dynamic>? summary) {
    final consumed = summary?['macros_consumed_counts'] as Map?;
    final calories = consumed?['calories'] as num? ?? 0;
    final goals = summary?['macro_goals'] as Map?;
    final goal = goals?['calories'] as num?;
    return goal == null
        ? '${calories.round()} kcal today'
        : '${calories.round()} / ${goal.round()} kcal';
  }

  String _sleepSummary(List<Map<String, dynamic>> history) {
    if (history.isEmpty) return 'No sleep logged this week';
    final hours = history.fold<double>(
      0,
      (total, entry) =>
          total + ((entry['duration_hours'] as num?)?.toDouble() ?? 0),
    );
    return '${_formatHours(hours)} slept this week';
  }

  String _formatHours(double value) {
    final totalMinutes = (value * 60).round();
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    return '$hours h ${minutes.toString().padLeft(2, '0')} m';
  }
}

class _OverviewTile extends StatelessWidget {
  const _OverviewTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.child,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: _overviewCard,
    borderRadius: BorderRadius.circular(26),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: _overviewInk,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.black54, fontSize: 13),
            ),
            const SizedBox(height: 10),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

class _WorkoutHeatmap extends StatelessWidget {
  const _WorkoutHeatmap({
    required this.month,
    required this.today,
    required this.completedDays,
  });

  final DateTime month;
  final DateTime today;
  final Set<String> completedDays;

  @override
  Widget build(BuildContext context) {
    final firstWeekday = month.weekday % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final weekCount = (firstWeekday + daysInMonth + 6) ~/ 7;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _overviewGraph,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: List.generate(
          weekCount,
          (week) => Expanded(
            child: Row(
              children: List.generate(7, (weekday) {
                final day = week * 7 + weekday - firstWeekday + 1;
                if (day < 1 || day > daysInMonth) {
                  return const Expanded(child: SizedBox.expand());
                }

                final date = DateTime(month.year, month.month, day);
                final key =
                    '${date.year.toString().padLeft(4, '0')}-'
                    '${date.month.toString().padLeft(2, '0')}-'
                    '${date.day.toString().padLeft(2, '0')}';
                final completed = completedDays.contains(key);
                final isToday =
                    date.year == today.year &&
                    date.month == today.month &&
                    date.day == today.day;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Tooltip(
                      message: completed
                          ? 'Workout completed on $key'
                          : 'No completed workout on $key',
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: isToday
                              ? const Color(0xFFADD8E6)
                              : completed
                              ? const Color(0xFF086AC7)
                              : const Color(0xFF8794A3),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Center(
                          child: Text(
                            '$day',
                            style: TextStyle(
                              color: isToday ? _overviewInk : Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _MacroBars extends StatelessWidget {
  const _MacroBars({required this.consumed, required this.goals});

  final Map consumed;
  final Map? goals;

  @override
  Widget build(BuildContext context) {
    const macros = [
      ('Protein', 'protein', Color(0xFFFF9D17)),
      ('Fat', 'fat', Color(0xFFFFE08A)),
      ('Carbs', 'carbs', Color(0xFFADD4A2)),
    ];
    final values = macros
        .map((macro) => (consumed[macro.$2] as num? ?? 0).toDouble())
        .toList();
    final peak = values.reduce((a, b) => a > b ? a : b);

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
      decoration: BoxDecoration(
        color: _overviewGraph,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: List.generate(macros.length, (index) {
          final macro = macros[index];
          final value = values[index];
          final goal = (goals?[macro.$2] as num?)?.toDouble();
          final fraction = goal != null && goal > 0
              ? (value / goal).clamp(0.0, 1.0).toDouble()
              : peak > 0
              ? value / peak
              : 0.0;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: fraction,
                        widthFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: macro.$3,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${value.round()} g',
                    maxLines: 1,
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                  Text(
                    macro.$1,
                    maxLines: 1,
                    style: const TextStyle(color: Colors.white, fontSize: 9),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _SleepChart extends StatelessWidget {
  const _SleepChart({required this.history});

  final List<Map<String, dynamic>> history;

  @override
  Widget build(BuildContext context) {
    final byDate = <String, double>{};
    for (final entry in history) {
      final date = entry['sleep_date'];
      final hours = entry['duration_hours'];
      if (date is String && hours is num) {
        byDate[date] = hours.toDouble();
      }
    }

    final today = DateTime.now();
    final first = DateTime(today.year, today.month, today.day - 6);
    final values = List.generate(7, (index) {
      final date = DateTime(first.year, first.month, first.day + index);
      final key =
          '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';
      return byDate[key] ?? 0;
    });
    const labels = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
    final weekdayOffset = first.weekday % 7;

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      decoration: BoxDecoration(
        color: _overviewGraph,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Expanded(
            child: CustomPaint(
              painter: _SleepLinePainter(values),
              child: const SizedBox.expand(),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: List.generate(
              7,
              (index) => Expanded(
                child: Text(
                  labels[(weekdayOffset + index) % 7],
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 9),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SleepLinePainter extends CustomPainter {
  const _SleepLinePainter(this.values);

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.every((value) => value <= 0)) return;
    final maximum = math
        .max(9.0, values.reduce((a, b) => a > b ? a : b))
        .toDouble();
    final points = List.generate(values.length, (index) {
      return Offset(
        size.width * index / (values.length - 1),
        size.height * (1 - values[index] / maximum),
      );
    });
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var index = 1; index < points.length; index++) {
      final previous = points[index - 1];
      final current = points[index];
      final middleX = (previous.dx + current.dx) / 2;
      path.cubicTo(
        middleX,
        previous.dy,
        middleX,
        current.dy,
        current.dx,
        current.dy,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF73C6F0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SleepLinePainter oldDelegate) =>
      oldDelegate.values != values;
}

class _TileLoading extends StatelessWidget {
  const _TileLoading();

  @override
  Widget build(BuildContext context) => const Center(
    child: SizedBox(
      width: 22,
      height: 22,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );
}

class _TileError extends StatelessWidget {
  const _TileError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          message,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _overviewInk, fontSize: 11),
        ),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

class _TodaySummary extends StatelessWidget {
  const _TodaySummary({
    required this.workout,
    required this.protein,
    required this.sleep,
    required this.onWorkoutTap,
    required this.onNutritionTap,
    required this.onHealthTap,
  });

  final String workout;
  final String protein;
  final String sleep;
  final VoidCallback onWorkoutTap;
  final VoidCallback onNutritionTap;
  final VoidCallback onHealthTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
    decoration: BoxDecoration(
      color: const Color(0xFF052858),
      borderRadius: BorderRadius.circular(28),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Today',
          style: TextStyle(
            color: Color(0xFFB8DDFB),
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
        _SummaryRow(text: workout, label: 'Workout', onTap: onWorkoutTap),
        _SummaryRow(text: protein, label: 'Nutrition', onTap: onNutritionTap),
        _SummaryRow(
          text: sleep,
          label: 'Sleep goal',
          onTap: onHealthTap,
          showDivider: false,
        ),
      ],
    ),
  );
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.text,
    required this.label,
    required this.onTap,
    this.showDivider = true,
  });

  final String text;
  final String label;
  final VoidCallback onTap;
  final bool showDivider;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(bottom: BorderSide(color: Colors.white12))
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ),
    ),
  );
}
