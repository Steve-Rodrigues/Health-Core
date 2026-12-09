import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'fitness_goals_screen.dart';
import '../health/health_screen.dart';
import '../nutrition/nutrition_screen.dart';
import 'program_overview_screen.dart';
import 'program_survey_screen.dart';
import '../settings/settings_screen.dart';
import 'workout_flow_screens.dart';
import 'workout_history_screen.dart';
import 'log_pr_screen.dart';
import '../../services/api.dart';

class FitnessScreen extends StatefulWidget {
  const FitnessScreen({super.key, this.onTabSelected, this.initialTab = 0});

  final ValueChanged<int>? onTabSelected;
  final int initialTab;

  @override
  State<FitnessScreen> createState() => _FitnessScreenState();
}

class _FitnessScreenState extends State<FitnessScreen> {
  static const Color navy = Color(0xFF062D63);
  static const Color blue = Color(0xFF086AC7);
  static const Color lightBlue = Color(0xFFC2DFF2);
  static const Color paleBlue = Color(0xFFE5F4FF);
  static const Color white = Colors.white;
  // Card surface and accent used by the dashboard cards and tiles.
  static const Color cardColor = Color(0xFFE8F1FC);
  static const Color accent = Color(0xFF2F62C4);
  static const TextStyle _prHeaderStyle = TextStyle(
    color: navy,
    fontSize: 12,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.4,
  );

  late int _selectedTab;
  Map<String, dynamic>? _program;
  bool _isLoadingProgram = true;

  // This week's progress from /lifting/current-workouts.
  bool _isLoadingWeek = true;
  int _weekCompleted = 0;
  int _weekTotal = 0;
  // Day of week (0 = Sunday ... 6 = Saturday) -> id of the workout done that day.
  Map<int, String> _completedDays = {};

  // Newest personal records from /lifting/newest-records.
  bool _isLoadingRecords = true;
  List<Map<String, dynamic>> _records = [];

  void _selectTab(int index) {
    setState(() => _selectedTab = index);
    widget.onTabSelected?.call(index);
  }

  Future<void> _openPage(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) setState(() => _selectedTab = 0);
  }

  Future<void> _openGoals() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FitnessGoalsScreen()),
    );
  }

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab.clamp(0, 3).toInt();
    _loadProgram();
    _loadWeek();
    _loadRecords();
  }

  Future<void> _loadRecords() async {
    setState(() => _isLoadingRecords = true);
    var records = <Map<String, dynamic>>[];
    try {
      records = await ApiClient().getNewestRecords();
    } on ApiException {
      // Show the empty state if the backend is unreachable.
    }
    if (!mounted) return;
    setState(() {
      _records = records;
      _isLoadingRecords = false;
    });
  }

  /// Local midnight on the most recent Sunday (today if today is Sunday).
  DateTime _startOfWeek() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - now.weekday % 7);
  }

  Future<void> _loadWeek() async {
    setState(() => _isLoadingWeek = true);
    var completed = 0;
    var total = 0;
    final days = <int, String>{};
    try {
      final week = await ApiClient().getWeeklyWorkouts(_startOfWeek());
      completed = (week['completed_lifts'] as num?)?.toInt() ?? 0;
      total = (week['total_lifts'] as num?)?.toInt() ?? 0;
      for (final lift in (week['completed_lift_array'] as List? ?? [])) {
        if (lift is! Map) continue;
        final raw = lift['day_completed'];
        final id = lift['workout_id'];
        final parsed = raw is String ? DateTime.tryParse(raw) : null;
        // Backend sends UTC; convert so the dot lands on the user's local day.
        if (parsed != null && id is String) {
          days[parsed.toLocal().weekday % 7] = id;
        }
      }
    } on ApiException {
      // Show an empty week if the backend is unreachable.
    }
    if (!mounted) return;
    setState(() {
      _weekCompleted = completed;
      _weekTotal = total;
      _completedDays = days;
      _isLoadingWeek = false;
    });
  }

  Future<void> _loadProgram() async {
    setState(() => _isLoadingProgram = true);
    Map<String, dynamic>? program;
    try {
      program = await ApiClient().getMyProgram();
    } on ApiException {
      // Leave the card in its "no program" state if the backend is unreachable.
      program = null;
    }
    if (!mounted) return;
    setState(() {
      _program = program;
      _isLoadingProgram = false;
    });
  }

  Future<void> _openProgramSurvey() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProgramSurveyScreen()),
    );
    // Picking a program in the survey changes what these cards should show.
    await Future.wait([_loadProgram(), _loadWeek()]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: navy,
      appBar: _selectedTab == 0
          ? AppBar(title: const Text('Fitness'), backgroundColor: navy)
          : null,
      body: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: _buildSelectedScreen(),
      ),
      bottomNavigationBar: buildBottomNavigation(),
    );
  }

  Widget _buildSelectedScreen() {
    switch (_selectedTab) {
      case 1:
        return const NutritionScreen();
      case 2:
        return const HealthScreen();
      case 3:
        return const SettingsScreen();
      default:
        return SafeArea(
          bottom: false,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _buildPlannedWorkout(),
                    const SizedBox(height: 18),
                    _buildWeekCard(),
                    const SizedBox(height: 12),
                    _buildActionTiles(),
                    const SizedBox(height: 22),
                    buildPersonalBests(),
                    const SizedBox(height: 12),
                  ]),
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildPlannedWorkout() {
    return Column(
      children: [
        const Text(
          'Planned Workout',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: white,
            fontSize: 30,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 6),
        _buildProgramSummary(),
      ],
    );
  }

  /// Rounded light card shared by the week card, tiles and PR cards.
  BoxDecoration _cardDecoration({double radius = 24, Color? borderColor}) {
    return BoxDecoration(
      color: cardColor,
      borderRadius: BorderRadius.circular(radius),
      border: borderColor == null
          ? null
          : Border.all(color: borderColor, width: 2),
    );
  }

  /// Small blue rounded square holding a white icon.
  Widget _iconBadge(IconData icon, {double size = 44}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Icon(icon, color: white, size: size * 0.52),
    );
  }

  Widget _buildProgramSummary() {
    if (_isLoadingProgram) {
      return const SizedBox(
        height: 38,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: white),
          ),
        ),
      );
    }

    final program = _program;
    if (program == null) {
      return const Text(
        'No program yet. Find one to get started.',
        textAlign: TextAlign.center,
        style: TextStyle(color: lightBlue, fontSize: 14),
      );
    }

    return Column(
      children: [
        Text(
          program['name'] as String,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Next up: Day ${program['next_day']} of ${program['number_of_days']}',
          textAlign: TextAlign.center,
          style: const TextStyle(color: lightBlue, fontSize: 14),
        ),
        //only shows once the user has finished this day at least once
        if (program['estimated_completion_time'] != null) ...[
          const SizedBox(height: 2),
          Text(
            'Est. time: ${_formatMinutes((program['estimated_completion_time'] as num).toDouble())}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: lightBlue, fontSize: 13),
          ),
        ],
      ],
    );
  }

  //turns minutes into "~45 min" or "~1 hr 10 min"
  String _formatMinutes(double minutes) {
    final total = minutes.round().clamp(1, 1 << 30);
    final hours = total ~/ 60;
    final mins = total % 60;
    if (hours == 0) return '~$mins min';
    if (mins == 0) return '~$hours hr';
    return '~$hours hr $mins min';
  }

  Widget _buildStartWorkoutButton() {
    final hasProgram = _program != null;
    final showStart = hasProgram || _isLoadingProgram;

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        onPressed: hasProgram ? _startWorkout : _openProgramSurvey,
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: white,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        icon: Icon(
          showStart ? Icons.play_arrow_rounded : Icons.search_rounded,
          size: 24,
        ),
        label: Text(showStart ? 'Start Workout' : 'Find a program'),
      ),
    );
  }

  Future<void> _startWorkout() async {
    try {
      final workout = await ApiClient().startWorkout();
      final lifts = (workout['lift_data'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(
            (lift) => WorkoutExercise(
              exerciseId: lift['exercise_id'] as String?,
              name: lift['exercise'] as String? ?? 'Exercise',
              sets: (lift['sets'] as num?)?.toInt() ?? 0,
              reps: (lift['reps'] as num?)?.toInt() ?? 0,
              recommendedWeight: (lift['recommended_weight'] as num?)
                  ?.toDouble(),
            ),
          )
          .toList();

      if (!mounted) return;
      if (lifts.isEmpty) {
        throw const ApiException(502, 'The backend returned no exercises.');
      }

      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => WorkoutSessionScreen(
            workoutId: workout['workout_id'] as String?,
            plan: WorkoutPlan(
              title: workout['name'] as String? ?? 'Workout',
              dayNumber: (_program?['next_day'] as num?)?.toInt() ?? 1,
              totalDays: (_program?['number_of_days'] as num?)?.toInt() ?? 1,
              exercises: lifts,
            ),
            weightUnit: 'lb',
            onWorkoutSaved: (summary) {
              final id = summary.workoutId;
              if (id == null) return Future.value();
              return ApiClient().submitWorkout(
                workoutId: id,
                notes: summary.notes,
              );
            },
          ),
        ),
      );
      // Finishing a workout can set new PRs, so refresh those too.
      await Future.wait([_loadProgram(), _loadWeek(), _loadRecords()]);
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.message),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  /// 2×2 grid of shortcuts.
  Widget _buildActionTiles() {
    const gap = 12.0;
    Widget row(List<Widget> tiles) => Row(
      children: [
        Expanded(child: tiles[0]),
        const SizedBox(width: gap),
        Expanded(child: tiles[1]),
      ],
    );

    return Column(
      children: [
        row([
          _buildActionTile('Programs', Icons.fitness_center, _openProgramOverview),
          _buildActionTile('Goals', Icons.flag_outlined, _openGoals),
        ]),
        const SizedBox(height: gap),
        row([
          _buildActionTile('Builder', Icons.article_outlined, _openProgramSurvey),
          _buildActionTile(
            'Workout log',
            Icons.history_rounded,
            _openWorkoutHistory,
          ),
        ]),
      ],
    );
  }

  Widget _buildActionTile(String label, IconData icon, VoidCallback onTap) {
    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Row(
            children: [
              _iconBadge(icon),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: navy,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openProgramOverview() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProgramOverviewScreen()),
    );
    // The user may have built a program from the empty state in there.
    await Future.wait([_loadProgram(), _loadWeek()]);
  }

  Future<void> _openWorkoutHistory() async {
    await _openPage(const WorkoutHistoryScreen());
    await _loadWeek();
  }

  /// "This week" strip with the Start Workout button underneath.
  Widget _buildWeekCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      decoration: _cardDecoration(),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                'This week',
                style: TextStyle(
                  color: navy,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              if (!_isLoadingWeek)
                Text(
                  _weekTotal > 0
                      ? '$_weekCompleted of $_weekTotal done'
                      : 'No program yet',
                  style: const TextStyle(color: Colors.black54, fontSize: 13),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(child: Center(child: _buildWeekDay(i))),
            ],
          ),
          const SizedBox(height: 16),
          _buildStartWorkoutButton(),
        ],
      ),
    );
  }

  static const _dayLetters = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];
  static const Color _doneGreen = Color(0xFF16A34A);
  static const Color _emptyGrey = Color(0xFFE3E8EC);

  /// One day in the strip: green = lifted, dark ring = today,
  /// dashed = still ahead this week, grey = past day with no lift.
  Widget _buildWeekDay(int index) {
    final todayIndex = DateTime.now().weekday % 7;
    final workoutId = _completedDays[index];
    final done = workoutId != null;
    final isToday = index == todayIndex;
    final isFuture = index > todayIndex;
    const size = 30.0;

    Widget dot;
    if (done) {
      dot = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _doneGreen,
          border: isToday ? Border.all(color: navy, width: 2.5) : null,
        ),
      );
    } else if (isToday) {
      dot = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: white,
          border: Border.all(color: navy, width: 2.5),
        ),
      );
    } else if (isFuture) {
      dot = CustomPaint(
        size: const Size(size, size),
        painter: DashedCirclePainter(color: Colors.black38),
      );
    } else {
      dot = Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: _emptyGrey,
        ),
      );
    }

    final column = Column(
      children: [
        Text(
          _dayLetters[index],
          style: TextStyle(
            color: isToday ? navy : Colors.black54,
            fontSize: 12,
            fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        dot,
      ],
    );

    // Only days with a finished workout can be tapped to see its summary.
    if (!done) return column;
    return InkWell(
      onTap: () => _showWorkoutSummary(workoutId),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: column,
      ),
    );
  }

  /// Opens a bottom sheet with the summary of a workout done this week.
  void _showWorkoutSummary(String workoutId) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: paleBlue,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => FutureBuilder<Map<String, dynamic>>(
        future: ApiClient().getWorkout(workoutId),
        builder: (context, snapshot) {
          Widget body;
          if (snapshot.connectionState != ConnectionState.done) {
            body = const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(color: navy)),
            );
          } else if (snapshot.hasError || snapshot.data == null) {
            final error = snapshot.error;
            body = Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                error is ApiException
                    ? error.message
                    : 'Could not load that workout.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.black54, fontSize: 14),
              ),
            );
          } else {
            body = _buildWorkoutSummary(snapshot.data!);
          }
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
              child: body,
            ),
          );
        },
      ),
    );
  }

  Widget _buildWorkoutSummary(Map<String, dynamic> workout) {
    final name = workout['workout_name'] as String? ?? 'Workout';
    final day = (workout['workout_day'] as num?)?.toInt();
    final totalDays = (workout['total_days'] as num?)?.toInt();
    final duration = (workout['duration'] as num?)?.toDouble() ?? 0;
    final best = workout['best_exercise'] as Map<String, dynamic>?;

    Widget stat(String label, String value) {
      return Expanded(
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                color: navy,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: const TextStyle(
            fontFamily: 'Georgia',
            color: navy,
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (day != null && totalDays != null)
          Text(
            'Day $day of $totalDays · ${_formatMinutes(duration).replaceFirst('~', '')}',
            style: const TextStyle(color: Colors.black54, fontSize: 14),
          ),
        const SizedBox(height: 20),
        Row(
          children: [
            stat(
              'Exercises',
              '${(workout['number_exercises'] as num?)?.toInt() ?? 0}',
            ),
            stat('Sets', '${(workout['number_sets'] as num?)?.toInt() ?? 0}'),
            stat('Volume', '${_formatWeight(workout['total_volume'])} lb'),
          ],
        ),
        const SizedBox(height: 20),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: lightBlue,
            borderRadius: BorderRadius.circular(20),
          ),
          child: best == null
              ? const Text(
                  'No exercises were logged in this workout.',
                  style: TextStyle(color: Colors.black54, fontSize: 14),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('BEST LIFT', style: _prHeaderStyle),
                    const SizedBox(height: 6),
                    Text(
                      best['exercise_name'] as String? ?? 'Exercise',
                      style: const TextStyle(
                        color: Colors.black,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      // best_exercise is a single set now, so no "sets ×"
                      '${(best['reps'] as num?)?.toInt() ?? 0} reps @ '
                      '${_formatWeight(best['weight'])} lb',
                      style: const TextStyle(
                        color: Colors.black87,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget buildPersonalBests() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Personal bests',
              style: TextStyle(
                color: white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const Spacer(),
            // There's no "all records" endpoint, so this opens the manual
            // PR logger and refreshes the cards when the user comes back.
            TextButton(
              onPressed: _openLogPr,
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF6FA8FF),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 32),
                shape: const StadiumBorder(
                  side: BorderSide(color: Color(0xFF6FA8FF), width: 1.5),
                ),
              ),
              child: const Text(
                'Log PR',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildRecordCards(),
      ],
    );
  }

  Future<void> _openLogPr() async {
    await _openPage(const LogPrScreen());
    await _loadRecords();
  }

  Widget _buildRecordCards() {
    if (_isLoadingRecords) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: white),
          ),
        ),
      );
    }

    if (_records.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        decoration: _cardDecoration(radius: 18),
        child: const Text(
          'No records yet. Finish a workout to set your first PR.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.black54, fontSize: 14),
        ),
      );
    }

    // Always three slots so one or two records keep the same card width.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: i < _records.length
                  ? _buildRecordCard(_records[i], isNewest: i == 0)
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }

  /// One PR card. Weighted lifts lead with the weight; bodyweight lifts
  /// (weight 0) lead with the reps.
  Widget _buildRecordCard(Map<String, dynamic> record, {bool isNewest = false}) {
    final name = record['lift_name'] as String? ?? 'Exercise';
    final weight = (record['weight'] as num?)?.toDouble() ?? 0;
    final reps = (record['reps'] as num?)?.toInt() ?? 0;
    final isBodyweight = weight <= 0;

    final bigValue = isBodyweight ? '$reps' : _formatWeight(weight);
    final bigUnit = isBodyweight ? 'reps' : 'lb';
    final detail = isBodyweight
        ? 'Bodyweight'
        : '× $reps ${reps == 1 ? 'rep' : 'reps'}';

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      decoration: _cardDecoration(
        radius: 18,
        borderColor: isNewest ? const Color(0xFF8FB4EC) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBadge(Icons.emoji_events_outlined, size: 30),
              const Spacer(),
              if (isNewest)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'NEW',
                    style: TextStyle(
                      color: white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: navy,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: bigValue,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextSpan(
                    text: ' $bigUnit',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              style: const TextStyle(color: navy),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.black54, fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// Drops the trailing ".0" so 225.0 shows as "225" but 102.5 stays "102.5".
  String _formatWeight(Object? raw) {
    final weight = (raw as num?)?.toDouble() ?? 0;
    return weight == weight.roundToDouble()
        ? weight.toInt().toString()
        : weight.toString();
  }

  Widget buildBottomNavigation() {
    const labels = ['Fitness', 'Nutrition', 'Health', 'Settings'];

    const icons = [
      Icons.fitness_center,
      Icons.restaurant,
      Icons.favorite_outline,
      Icons.settings_outlined,
    ];

    final bottomInset = MediaQuery.of(context).padding.bottom;
    return SizedBox(
      height: 82 + bottomInset,
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF052858),
          border: Border(top: BorderSide(color: Color(0xFF104783), width: 1.5)),
        ),
        padding: EdgeInsets.fromLTRB(10, 12, 10, 12 + bottomInset),
        child: Row(
          children: List.generate(4, (index) {
            final selected = _selectedTab == index;

            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: InkWell(
                  onTap: () => _selectTab(index),
                  borderRadius: BorderRadius.circular(28),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 58,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: selected ? blue : lightBlue,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: lightBlue,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icons[index], size: 16, color: navy),
                            const SizedBox(width: 4),
                            Text(
                              labels[index],
                              style: const TextStyle(
                                color: navy,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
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
    );
  }
}

/// Draws a dashed circle outline for days that haven't happened yet.
class DashedCirclePainter extends CustomPainter {
  DashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 1.5;
    const dashCount = 12;
    const sweep = 2 * math.pi / dashCount;
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final rect = Rect.fromLTWH(
      strokeWidth / 2,
      strokeWidth / 2,
      size.width - strokeWidth,
      size.height - strokeWidth,
    );
    for (var i = 0; i < dashCount; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant DashedCirclePainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
