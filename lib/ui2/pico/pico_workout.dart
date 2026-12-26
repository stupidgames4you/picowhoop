import 'package:flutter/material.dart';

import '../../compute/manual_session.dart';
import '../../data/db.dart';
import '../../data/day_label.dart';
import '../../health/health_export.dart';
import '../../state/app_state.dart';
import '../activity/catalogue.dart';
import '../revision.dart';
import '../theme.dart';
import '../screens/home_screen.dart' show go, repoOf, watchAppOf;
import '../screens/log_workout.dart' show Suggestion;
import 'pico_data.dart';
import 'pico_parts.dart';

/// The short list offered; the full catalogue is too long to pick from here.
const kPicoSports = <String>[
  'walking',
  'running',
  'cycling',
  'weight_training',
  'golf',
  'tennis',
  'swimming',
  'football',
  'hiking',
  'general_workout',
];
String _sport(String? key) => key == 'general_workout'
    ? 'Other'
    : activityByName(key)?.name ??
          (key == null || key.isEmpty ? 'No data' : key.replaceAll('_', ' '));
String _clock(int seconds) =>
    hhmm(DateTime.fromMillisecondsSinceEpoch(seconds * 1000).toLocal());
String _number(num? n, String unit) =>
    n == null ? 'No data' : '${n.round()} $unit';
String _percent(num? n) =>
    n == null ? 'No data' : '${strainPercent(n).round()}%';
String _elapsed(Duration d) =>
    '${d.inHours.toString().padLeft(2, '0')}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

class PicoWorkoutData {
  const PicoWorkoutData({
    this.found = const [],
    this.saved = const [],
    this.failed = false,
  });
  final List<Suggestion> found;
  final List<Map<String, dynamic>> saved;
  final bool failed;
}

class PicoWorkoutsCard extends StatefulWidget {
  const PicoWorkoutsCard({super.key, this.data});
  final PicoWorkoutData? data;
  @override
  State<PicoWorkoutsCard> createState() => _PicoWorkoutsCardState();
}

class _PicoWorkoutsCardState extends State<PicoWorkoutsCard>
    with RevisionReload<PicoWorkoutsCard> {
  PicoWorkoutData? _data;
  @override
  bool get revisionReloads => widget.data == null;
  @override
  void initState() {
    super.initState();
    _data = widget.data;
    if (_data == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reload();
      });
    }
  }

  @override
  void didUpdateWidget(PicoWorkoutsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.data != oldWidget.data && widget.data != null) {
      _data = widget.data;
    }
  }

  @override
  void reload() {
    if (mounted) _load();
  }

  Future<void> _load() async {
    final token = beginRead(#workouts);
    final repo = repoOf(context);
    if (repo == null) {
      if (stillNewest(#workouts, token)) {
        setState(() => _data = const PicoWorkoutData(failed: true));
      }
      return;
    }
    try {
      final now = DateTime.now();
      final midnight = DateTime(now.year, now.month, now.day);
      final rows = await repo.getSessions(
        from: midnight.millisecondsSinceEpoch ~/ 1000,
        to: now.millisecondsSinceEpoch ~/ 1000,
      );
      final suggestions = await LocalDb.activeWorkoutSuggestions();
      final cutoff = now.millisecondsSinceEpoch ~/ 1000 - 7 * 24 * 60 * 60;
      final found = <Suggestion>[
        for (final row in suggestions)
          if (Suggestion.from(row) case final Suggestion s)
            if (s.startTs >= cutoff &&
                s.startTs <= now.millisecondsSinceEpoch ~/ 1000)
              s,
      ]..sort((a, b) => b.startTs.compareTo(a.startTs));
      final saved = rows.where((r) {
        final start = (r['start_ts'] as num?)?.toInt();
        return start != null &&
            dayLabelOf(
                  DateTime.fromMillisecondsSinceEpoch(start * 1000).toLocal(),
                ) ==
                dayLabelOf(now) &&
            r['status'] == 'done' &&
            r['end_ts'] != null;
      }).toList();
      if (stillNewest(#workouts, token)) {
        setState(() => _data = PicoWorkoutData(found: found, saved: saved));
      }
    } catch (_) {
      if (stillNewest(#workouts, token)) {
        setState(() => _data = const PicoWorkoutData(failed: true));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = watchAppOf(context);
    final d = _data;
    return PicoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Workouts', style: Glow.type(15, FontWeight.w700)),
          if (d == null)
            const PicoStatus(PicoState.working, 'Reading your workouts')
          else if (d.failed) ...[
            Text("Could not load workouts.", style: picoSmall()),
            PicoButton('Try again', onTap: reload),
          ] else ...[
            for (final s in d.found)
              PicoRow(
                'Found: ${dayLabelOf(DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000).toLocal()) == todayLabel() ? '' : '${shortDay(dayLabelOf(DateTime.fromMillisecondsSinceEpoch(s.startTs * 1000).toLocal()))}, '}${_clock(s.startTs)} to ${_clock(s.endTs)}',
                sub:
                    '${s.durationMin} min, average heart rate ${_number(s.avgBpm, 'bpm')}',
                onTap: () => go(
                  context,
                  PicoWorkoutReview(suggestion: s, onChanged: reload),
                ),
              ),
            for (final row in d.saved)
              PicoRow(
                _sport(row['type'] as String?),
                sub:
                    '${_clock((row['start_ts'] as num).toInt())} to ${_clock((row['end_ts'] as num).toInt())}, ${_number(row['duration_min'] as num?, 'min')}${row['calories'] == null ? '' : ', ${_number(row['calories'] as num?, 'kcal')}'}${row['strain'] == null ? '' : ', strain ${_percent(row['strain'] as num?)}'}',
                onTap: () =>
                    go(context, PicoSavedWorkout(row: row, onChanged: reload)),
              ),
            if (d.found.isEmpty && d.saved.isEmpty)
              Text('No workouts today', style: picoSmall()),
          ],
          const SizedBox(height: 12),
          if (app?.activeWorkout != null)
            PicoButton(
              'Workout running ${_elapsed(app!.activeWorkout!.elapsed)}',
              onTap: () => go(context, PicoLiveWorkout(onChanged: reload)),
            )
          else
            PicoButton(
              'Start workout',
              onTap: app == null
                  ? null
                  : () => go(context, PicoWorkoutPicker(onChanged: reload)),
            ),
        ],
      ),
    );
  }
}

class PicoWorkoutReview extends StatefulWidget {
  const PicoWorkoutReview({
    super.key,
    required this.suggestion,
    this.onChanged,
  });
  final Suggestion suggestion;
  final VoidCallback? onChanged;
  @override
  State<PicoWorkoutReview> createState() => _PicoWorkoutReviewState();
}

class _PicoWorkoutReviewState extends State<PicoWorkoutReview> {
  late int start, end;
  String sport = 'general_workout', error = '';
  bool busy = false;
  String doing = '';
  @override
  void initState() {
    super.initState();
    start = widget.suggestion.startTs;
    end = widget.suggestion.endTs;
    final key = widget.suggestion.activity?.typeKey;
    if (kPicoSports.contains(key)) sport = key!;
  }

  Future<void> save() async {
    final repo = repoOf(context);
    if (repo == null || busy) return;
    if (start >= end || end > DateTime.now().millisecondsSinceEpoch ~/ 1000) {
      setState(() => error = 'Check the start and end times.');
      return;
    }
    setState(() {
      busy = true;
      doing = 'Saving your workout';
      error = '';
    });
    var saved = false;
    try {
      final result = await repo.logManualWorkout(
        startTs: start,
        endTs: end,
        type: sport,
      );
      saved = true;
      if (mounted) setState(() => doing = 'Saved. Updating Apple Health');
      await HealthExporter.exportWorkoutId(result['workout_id'] as String?);
      await LocalDb.dismissWorkoutSuggestion(widget.suggestion.id);
      widget.onChanged?.call();
      if (mounted) Navigator.of(context).pop();
    } on ManualWindowException catch (e) {
      try {
        await LocalDb.dismissWorkoutSuggestion(widget.suggestion.id);
        widget.onChanged?.call();
      } catch (_) {}
      if (mounted) {
        setState(() {
          error = e.error.message.replaceAll('?', ',');
          busy = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          error = saved
              ? 'Workout saved. Could not clear the found workout.'
              : 'Could not save workout. Try again.';
          busy = false;
        });
      }
      if (saved) widget.onChanged?.call();
    }
  }

  Future<void> dismiss() async {
    if (busy) return;
    setState(() {
      busy = true;
      doing = 'Removing this from the list';
      error = '';
    });
    try {
      await LocalDb.dismissWorkoutSuggestion(widget.suggestion.id);
      widget.onChanged?.call();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not dismiss workout. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _page(context, 'Review workout', [
    PicoRow(
      'Date',
      value: longDay(
        dayLabelOf(DateTime.fromMillisecondsSinceEpoch(start * 1000).toLocal()),
      ),
    ),
    PicoRow('Start', value: _clock(start)),
    _stepper(
      'Start',
      () {
        if (start - 300 < end) setState(() => start -= 300);
      },
      () {
        if (start + 300 < end) setState(() => start += 300);
      },
    ),
    PicoRow('End', value: _clock(end)),
    _stepper(
      'End',
      () {
        if (end - 300 > start) setState(() => end -= 300);
      },
      () {
        if (end + 300 <= DateTime.now().millisecondsSinceEpoch ~/ 1000) {
          setState(() => end += 300);
        }
      },
    ),
    PicoRow('Minutes', value: '${((end - start) / 60).round()}'),
    PicoRow(
      'Average heart rate',
      value: _number(widget.suggestion.avgBpm, 'bpm'),
    ),
    PicoRow(
      'Highest heart rate',
      value: _number(widget.suggestion.peakBpm, 'bpm'),
    ),
    const SizedBox(height: 12),
    Text('Sport', style: picoBody()),
    for (final key in kPicoSports)
      PicoRow(
        _sport(key),
        value: sport == key ? 'Selected' : null,
        onTap: () => setState(() => sport = key),
      ),
    if (error.isNotEmpty) Text(error, style: picoBody()),
    if (busy) PicoStatus(PicoState.working, doing),
    PicoButton('Save workout', onTap: busy ? null : save),
    Text(
      'Saving also sends it to Apple Health when that is on.',
      style: picoSmall(),
    ),
    const SizedBox(height: 12),
    PicoButton('Not a workout', onTap: busy ? null : dismiss),
  ]);
  Widget _stepper(String name, VoidCallback minus, VoidCallback plus) => Row(
    children: [
      Expanded(child: PicoButton('$name - 5 min', onTap: minus)),
      const SizedBox(width: 8),
      Expanded(child: PicoButton('$name + 5 min', onTap: plus)),
    ],
  );
}

class PicoWorkoutPicker extends StatelessWidget {
  const PicoWorkoutPicker({super.key, this.onChanged});
  final VoidCallback? onChanged;
  @override
  Widget build(BuildContext context) {
    final app = watchAppOf(context);
    return _page(context, 'Choose sport', [
      for (final key in kPicoSports)
        PicoRow(
          _sport(key),
          onTap: () {
            if (app == null) return;
            app.startWorkout(type: key);
            Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => PicoLiveWorkout(onChanged: onChanged),
              ),
            );
          },
        ),
    ]);
  }
}

Future<bool> _confirm(BuildContext context, String title, String body) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;

class PicoSavedWorkout extends StatefulWidget {
  const PicoSavedWorkout({super.key, required this.row, this.onChanged});
  final Map<String, dynamic> row;
  final VoidCallback? onChanged;
  @override
  State<PicoSavedWorkout> createState() => _PicoSavedWorkoutState();
}

class _PicoSavedWorkoutState extends State<PicoSavedWorkout> {
  String error = '';
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final app = watchAppOf(context);
    return _page(context, _sport(widget.row['type'] as String?), [
      PicoRow('Start', value: _clock((widget.row['start_ts'] as num).toInt())),
      PicoRow('End', value: _clock((widget.row['end_ts'] as num).toInt())),
      PicoRow(
        'Minutes',
        value: _number(widget.row['duration_min'] as num?, 'min'),
      ),
      PicoRow(
        'Calories',
        value: _number(widget.row['calories'] as num?, 'kcal'),
      ),
      PicoRow('Strain', value: _percent(widget.row['strain'] as num?)),
      const SizedBox(height: 12),
      Text('A copy already in Apple Health stays there.', style: picoSmall()),
      const SizedBox(height: 12),
      if (error.isNotEmpty) Text(error, style: picoBody()),
      if (busy) const PicoStatus(PicoState.working, 'Removing your workout'),
      PicoButton(
        'Remove workout',
        onTap: busy
            ? null
            : () async {
                final id = widget.row['id'];
                if (app == null ||
                    app.repo == null ||
                    id is! String ||
                    !await _confirm(
                      context,
                      'Remove workout?',
                      'A copy already in Apple Health stays there.',
                    )) {
                  return;
                }
                if (!mounted) return;
                setState(() => busy = true);
                try {
                  await app.deleteWorkout(id);
                  widget.onChanged?.call();
                  if (mounted) Navigator.of(context).pop();
                } catch (_) {
                  if (mounted) {
                    setState(() {
                      busy = false;
                      error = 'Could not remove workout. Try again.';
                    });
                  }
                }
              },
      ),
    ]);
  }
}

class PicoLiveWorkout extends StatefulWidget {
  const PicoLiveWorkout({super.key, this.onChanged});
  final VoidCallback? onChanged;
  @override
  State<PicoLiveWorkout> createState() => _PicoLiveWorkoutState();
}

class _PicoLiveWorkoutState extends State<PicoLiveWorkout> {
  LiveWorkoutState? finished;
  String error = '';
  bool busy = false;
  String doing = '';
  @override
  Widget build(BuildContext context) {
    final app = watchAppOf(context);
    final w = finished ?? app?.activeWorkout;
    return _page(
      context,
      finished == null ? 'Workout running' : 'Workout summary',
      [
        if (w == null)
          Text('No workout running', style: picoBody())
        else ...[
          PicoRow('Sport', value: _sport(w.type)),
          PicoRow('Elapsed', value: _elapsed(w.elapsed)),
          Text('Heart rate', style: picoBody()),
          PicoNumber(
            finished == null && app?.liveHr != null
                ? '${app!.liveHr}'
                : 'No data',
            'bpm',
            size: 44,
          ),
          if (finished == null)
            Text('Keep the phone near the band.', style: picoSmall()),
          PicoRow('Strain', value: _percent(w.strain)),
          PicoRow('Calories', value: _number(w.caloriesOrNull, 'kcal')),
          PicoRow(
            'Highest heart rate',
            value: _number(w.maxHrSeen > 0 ? w.maxHrSeen : null, 'bpm'),
          ),
        ],
        if (error.isNotEmpty) Text(error, style: picoBody()),
        if (busy) PicoStatus(PicoState.working, doing),
        if (finished != null) const PicoStatus(PicoState.done, 'Workout saved'),
        if (finished != null)
          PicoButton('Done', onTap: () => Navigator.of(context).pop())
        else if (w != null && app != null) ...[
          PicoButton(
            'Finish workout',
            onTap: busy
                ? null
                : () async {
                    setState(() {
                      busy = true;
                      doing = 'Saving your workout';
                      error = '';
                    });
                    try {
                      await app.stopWorkout();
                      widget.onChanged?.call();
                      if (mounted) {
                        setState(() {
                          finished = w;
                          busy = false;
                        });
                      }
                    } catch (_) {
                      if (mounted) {
                        setState(() {
                          busy = false;
                          error = 'Could not finish workout. Try again.';
                        });
                      }
                    }
                  },
          ),
          const SizedBox(height: 12),
          PicoButton(
            'Discard',
            onTap: busy
                ? null
                : () async {
                    if (!await _confirm(
                      context,
                      'Discard workout?',
                      'This removes the workout.',
                    )) {
                      return;
                    }
                    if (!mounted) return;
                    final id = w.workoutId;
                    if (id == null) return;
                    setState(() {
                      busy = true;
                      doing = 'Discarding this workout';
                    });
                    try {
                      await app.deleteWorkout(id);
                      widget.onChanged?.call();
                      if (mounted) Navigator.of(context).pop();
                    } catch (_) {
                      if (mounted) {
                        setState(() {
                          busy = false;
                          error = 'Could not discard workout. Try again.';
                        });
                      }
                    }
                  },
          ),
        ],
      ],
    );
  }
}

Widget _page(BuildContext context, String title, List<Widget> children) =>
    Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PicoBack(title),
              const SizedBox(height: 16),
              ...children,
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
