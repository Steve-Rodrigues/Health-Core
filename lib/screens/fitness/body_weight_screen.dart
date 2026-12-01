import 'package:flutter/material.dart';

import '../../services/api.dart';

class BodyWeightScreen extends StatefulWidget {
  const BodyWeightScreen({super.key, this.apiClient});

  final ApiClient? apiClient;

  @override
  State<BodyWeightScreen> createState() => _BodyWeightScreenState();
}

class _BodyWeightScreenState extends State<BodyWeightScreen> {
  final _controller = TextEditingController();
  late final ApiClient _api;
  late Future<List<Map<String, dynamic>>> _weights;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _api = widget.apiClient ?? ApiClient();
    _weights = _api.getBodyWeights();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final value = double.tryParse(_controller.text);
    if (value == null || !value.isFinite || value <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid body weight.')),
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      await _api.logBodyWeight(value);
      if (!mounted) return;
      _controller.clear();
      setState(() {
        _weights = _api.getBodyWeights();
      });
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _reloadWeights() {
    setState(() {
      _weights = _api.getBodyWeights();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Body weight')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Weight',
                      suffixText: 'lb',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _isSaving ? null : _save,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Log'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _weights,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    final error = snapshot.error;
                    final message = error is ApiException
                        ? error.message
                        : 'Could not load your weight history.';
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(message, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: _reloadWeights,
                              child: const Text('Try again'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final entries = snapshot.data ?? [];
                  if (entries.isEmpty) {
                    return const Center(
                      child: Text('Your logged weights will appear here.'),
                    );
                  }
                  return ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (_, index) {
                      final entry = entries[index];
                      final loggedAt = entry['logged_at'];
                      final date = loggedAt is String
                          ? DateTime.tryParse(loggedAt)?.toLocal()
                          : null;
                      return ListTile(
                        leading: const Icon(Icons.monitor_weight_outlined),
                        title: Text('${entry['weight']} lb'),
                        subtitle: Text(
                          date == null
                              ? ''
                              : '${date.month}/${date.day}/${date.year}',
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
