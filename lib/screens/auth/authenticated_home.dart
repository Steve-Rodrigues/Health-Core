import 'package:flutter/material.dart';

import '../../services/api.dart';
import '../fitness/fitness_survey_screen.dart';
import '../home/overview_screen.dart';

class AuthenticatedHome extends StatefulWidget {
  const AuthenticatedHome({super.key});

  static bool isSurveyComplete(Map<String, dynamic> profile) =>
      profile['current_weight'] != null &&
      profile['goal_weight'] != null &&
      profile['workouts_per_week_goal'] != null &&
      profile['sleep_goal'] != null &&
      profile['height'] != null;

  @override
  State<AuthenticatedHome> createState() => _AuthenticatedHomeState();
}

class _AuthenticatedHomeState extends State<AuthenticatedHome> {
  late Future<Map<String, dynamic>> _profile;

  @override
  void initState() {
    super.initState();
    _profile = _loadProfile();
  }

  Future<Map<String, dynamic>> _loadProfile() async {
    final api = ApiClient();
    await api.ensureUser();
    return api.getUserProfile();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _profile,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }

      if (snapshot.hasError) {
        final error = snapshot.error;
        final message = error is ApiException ? error.message : '$error';
        return Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => setState(() {
                      _profile = _loadProfile();
                    }),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      final profile = snapshot.data!;
      if (!AuthenticatedHome.isSurveyComplete(profile)) {
        return const FitnessSurveyScreen();
      }
      return OverviewScreen(userProfile: profile);
    },
  );
}
