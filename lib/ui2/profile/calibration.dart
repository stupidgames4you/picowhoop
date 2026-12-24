// Profile & calibration — one place for body inputs, activity targets, and
// step-source preferences that scoring reads.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../data/local_repository.dart' show kDefaultStepGoal;
import '../../state/app_state.dart';
import '../ui2.dart';
import 'devices.dart';
import 'profile.dart' show SetRow, goto, settingsGroup;
import 'settings.dart' show EditProfile;

/// Write one profile field and say what happened. `updateProfile` throws when
/// the write did not land, and a silent Save looks the same either way.
Future<void> _saveField(
  BuildContext c,
  Map<String, dynamic> fields,
  String saved,
) async {
  final app = c.read<AppState>();
  final messenger = ScaffoldMessenger.of(c);
  String said;
  try {
    await app.updateProfile(fields);
    said = saved;
  } catch (_) {
    said = 'Could not save that. Nothing was changed — try again.';
  }
  if (messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(said)));
  }
}

class CalibrationScreen extends StatelessWidget {
  const CalibrationScreen({super.key});

  @override
  Widget build(BuildContext c) {
    final app = c.watch<AppState>();
    final profile = app.user ?? const {};
    return Scaffold(
      backgroundColor: P.of(c).bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
          children: [
            NavBar('Profile & calibration'),
            const SizedBox(height: S.x4),
            settingsGroup(c, 'Body', [
              SetRow(
                LucideIcons.userPen,
                C.purple,
                'Edit profile',
                sub: 'Age, sex, height and weight for calories, zones and load',
                onTap: () => goto(c, const EditProfile()),
              ),
            ]),
            settingsGroup(c, 'Heart rate & load', [
              _RestingHrField(initial: profile['resting_hr'] as num?),
              SetRow(
                LucideIcons.watch,
                C.blue,
                'Data sources',
                sub: 'Which sensor wins for HR, sleep and steps',
                onTap: () => goto(c, const MyDevices()),
              ),
            ]),
            settingsGroup(c, 'Activity', [
              _StepGoalField(
                initial: (profile['step_goal'] as num?)?.toInt(),
              ),
              SetRow(
                LucideIcons.smartphone,
                C.green,
                'Phone pedometer',
                sub: app.phoneStepsEnabled
                    ? 'On — all-day steps prefer the phone counter'
                    : 'Off — enable to count steps from this phone',
                value: app.phoneStepsEnabled ? 'On' : 'Off',
                chevron: false,
                onTap: () => app.phoneStepsEnabled
                    ? app.disablePhoneSteps()
                    : app.requestPhoneSteps(),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class _RestingHrField extends StatefulWidget {
  const _RestingHrField({this.initial});
  final num? initial;

  @override
  State<_RestingHrField> createState() => _RestingHrFieldState();
}

class _RestingHrFieldState extends State<_RestingHrField> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initial?.round().toString() ?? '');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = Typed.of(_ctrl.text);
    if (t.bad) {
      sayUnreadable(context, ['Resting HR']);
      return;
    }
    if (t.value == null || _ctrl.text.trim().isEmpty) {
      await _saveField(
          context, {'resting_hr': null}, 'Resting HR override cleared.');
      return;
    }
    final bpm = t.value!.round();
    if (bpm < 30 || bpm > 120) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Resting HR should be between 30 and 120 bpm.'),
      ));
      return;
    }
    await _saveField(
        context, {'resting_hr': bpm}, 'Resting HR saved: $bpm bpm.');
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Resting HR override (optional)',
              style: F.body.copyWith(color: p.ink)),
          const SizedBox(height: S.x1),
          Text(
            'Used only when nightly resting HR is missing — for strain and '
            'calories, not as a medical reading.',
            style: F.over.copyWith(color: p.ink3),
          ),
          const SizedBox(height: S.x2),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'bpm',
                  hintText: 'Leave blank to use sleep-derived RHR',
                ),
                onSubmitted: (_) => _save(),
              ),
            ),
            const SizedBox(width: S.x2),
            Pressable(
              onTap: _save,
              semanticLabel: 'Save resting heart rate',
              child: Pill('Save', C.blue),
            ),
          ]),
        ],
      ),
    );
  }
}

class _StepGoalField extends StatefulWidget {
  const _StepGoalField({this.initial});
  final int? initial;

  @override
  State<_StepGoalField> createState() => _StepGoalFieldState();
}

class _StepGoalFieldState extends State<_StepGoalField> {
  late final TextEditingController _ctrl =
      TextEditingController(text: '${widget.initial ?? kDefaultStepGoal}');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = Typed.of(_ctrl.text);
    if (t.bad || t.value == null) {
      sayUnreadable(context, ['Step goal']);
      return;
    }
    final goal = t.value!.round();
    if (goal < 500 || goal > 100000) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Step goal must be between 500 and 100,000.'),
      ));
      return;
    }
    await _saveField(
        context, {'step_goal': goal}, 'Step goal saved: $goal steps.');
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Daily step goal', style: F.body.copyWith(color: p.ink)),
          const SizedBox(height: S.x2),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Steps'),
                onSubmitted: (_) => _save(),
              ),
            ),
            const SizedBox(width: S.x2),
            Pressable(
              onTap: _save,
              semanticLabel: 'Save step goal',
              child: Pill('Save', C.green),
            ),
          ]),
          const SizedBox(height: S.x1),
          Text(
            'Home and notifications read this target. Phone pedometer is the '
            'default all-day counter when enabled.',
            style: F.over.copyWith(color: p.ink3),
          ),
        ],
      ),
    );
  }
}
