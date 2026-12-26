import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../health/health_export.dart' show HealthLinkState;
import '../../notify/notification_prefs.dart';
import '../../data/db.dart';
import '../../state/app_state.dart';
import '../grammar.dart';
import '../onboarding/welcome.dart'
    show PassphraseCancelled, askBackupPassphrase, runImport;
import '../profile/data.dart' show exportDatabaseCopy;
import '../profile/settings.dart' show backToRoot;
import '../screens/home_screen.dart' show go, watchAppOf;
import '../theme.dart';
import 'pico_parts.dart';
import 'pico_progress.dart';
import 'pico_sync.dart';

class PicoSettings extends StatefulWidget {
  const PicoSettings({super.key});

  static final ValueNotifier<int> syncRequest = ValueNotifier<int>(0);

  @override
  State<PicoSettings> createState() => _PicoSettingsState();
}

class _PicoSettingsState extends State<PicoSettings> {
  NotificationPrefs? _prefs;
  String? _version, _note;

  /// The save or restore last started, and how it went, shown under its row.
  String? _job;
  PicoState _state = PicoState.working;
  String _progress = '';

  void _show(String job, PicoState state, String text) {
    if (!mounted) return;
    setState(() {
      _job = job;
      _state = state;
      _progress = text;
    });
  }

  bool _busy = false,
      _savingAlerts = false,
      _deleting = false,
      _prefsFailed = false;
  AppState? _app;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await NotificationPrefs.load();
      if (mounted) setState(() => _prefs = prefs);
    } catch (_) {
      if (mounted) {
        setState(() {
          _prefsFailed = true;
          _note = 'Could not load alert settings.';
        });
      }
    }
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() => _version = '${info.version} (${info.buildNumber})');
      }
    } catch (_) {
      // Do not guess the installed version.
    }
  }

  Future<void> _alerts(bool value) async {
    if (_savingAlerts || _prefs == null) return;
    setState(() => _savingAlerts = true);
    try {
      final next = (await NotificationPrefs.load()).copyWith(
        deviceEnabled: value,
      );
      await next.save();
      if (mounted) setState(() => _prefs = next);
    } catch (_) {
      if (mounted) setState(() => _note = 'Could not save alert settings.');
    } finally {
      if (mounted) setState(() => _savingAlerts = false);
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    _show('save', PicoState.working, 'Writing your copy. Keep PicoWhoop open.');
    try {
      final bytes = await LocalDb.databaseFileBytes().catchError((_) => 0);
      if (bytes > 0) {
        _show(
          'save',
          PicoState.working,
          'Writing your copy, about ${(bytes / 1e6).ceil()} MB. Keep PicoWhoop open.',
        );
      }
      if (!mounted) return;
      final note = await exportDatabaseCopy(
        context,
        onReady: () => _show(
          'save',
          PicoState.working,
          'Your copy is ready. Choose where to save it.',
        ),
      );
      _show(
        'save',
        note.startsWith('Database shared') ? PicoState.done : PicoState.failed,
        note.startsWith('Database shared')
            ? 'Done. Your copy was saved or shared.'
            : note.startsWith('Sharing cancelled')
            ? 'Cancelled. No copy was saved.'
            : "The copy was made, but the iPhone didn't say whether it was saved.",
      );
    } catch (_) {
      _show('save', PicoState.failed, 'Could not save a copy. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Bring a saved copy back. It merges: a reading in the copy replaces the one
  /// saved here for the same moment, so ask first when there is anything here.
  Future<void> _restore() async {
    final app = _app;
    if (_busy || app == null) return;
    if (app.lastRecordAt != null || (await app.dataHistoryDays()).isNotEmpty) {
      if (!mounted) return;
      final sure = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: Glow.card,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Restore a copy?', style: picoHead()),
                const SizedBox(height: 8),
                Text(
                  'Where the copy and this iPhone both have a reading, the copy replaces it. Everything else here stays. From an old Edge copy, only missing days are added.',
                  style: picoBody(Glow.mut),
                ),
                const SizedBox(height: 22),
                PicoButton(
                  'Choose a copy',
                  onTap: () => Navigator.pop(c, true),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: Text('Cancel', style: picoLabel(Glow.ink)),
                ),
              ],
            ),
          ),
        ),
      );
      if (sure != true) return;
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _note = null;
      _job = null;
    });
    String? note;
    var ok = false;
    try {
      final picked = await FilePicker.platform.pickFiles();
      final path = picked?.files.single.path;
      if (path == null || !mounted) return;
      _show(
        'restore',
        PicoState.working,
        'Restoring: reading your copy. Keep PicoWhoop open.',
      );
      final r = await runImport(app, [
        path,
      ], askPassphrase: () => askBackupPassphrase(context));
      ok = r.readError == null && !r.nothingLanded;
      note = !ok
          ? 'Nothing was restored. Choose a copy saved from PicoWhoop.'
          : 'Restored ${r.days} ${r.days == 1 ? 'day' : 'days'}.';
    } on PassphraseCancelled {
      note = null;
    } catch (_) {
      note = 'Could not restore that copy. Your data here is unchanged.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (note != null) {
          _show('restore', ok ? PicoState.done : PicoState.failed, note);
        }
      }
    }
  }

  Future<void> _delete() async {
    if (_deleting) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Glow.card,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Delete everything?', style: picoHead()),
              const SizedBox(height: 8),
              Text(
                'This erases every night and reading on this iPhone. You can’t undo it. Data already in Apple Health stays there.',
                style: picoBody(Glow.mut),
              ),
              const SizedBox(height: 22),
              PicoButton('Keep my data', onTap: () => Navigator.pop(c, false)),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(
                  'Delete everything',
                  style: picoLabel(Glow.heart.hi),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final app = _app;
    if (app == null) {
      setState(() => _note = 'Could not delete data. Try again.');
      return;
    }
    setState(() => _deleting = true);
    try {
      await app.resetAllData();
      if (mounted) backToRoot(context);
    } catch (_) {
      if (mounted) setState(() => _note = 'Could not delete data. Try again.');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final app = watchAppOf(c);
    _app = app;
    final battery = app?.device.batteryPct;
    final band = app == null
        ? 'Not available'
        : !app.isPaired
        ? 'No band connected'
        : '${app.isConnected ? 'Connected' : 'Not connected'}${battery == null ? '' : ', ${battery.round()}% battery'}';
    final health = app == null
        ? 'Not available'
        : !app.healthSyncEnabled
        ? 'Off'
        : switch (app.healthState) {
            HealthLinkState.ready => 'On',
            HealthLinkState.needsPermission => 'Needs access',
            HealthLinkState.unknown => 'Not checked',
            _ => 'Not available',
          };
    Widget group(List<Widget> children) =>
        PicoCard(child: Column(children: children));
    return Scaffold(
      backgroundColor: Glow.bg,
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, picoTop(c), 24, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PicoBack(''),
            const SizedBox(height: 14),
            Text('Settings', style: picoTitle()),
            const SizedBox(height: 18),
            group([
              PicoRow(
                'About you',
                sub: 'Age, height, weight and sex',
                onTap: () => go(c, const PicoAboutYou()),
              ),
              PicoRow(
                'WHOOP band',
                sub: band,
                onTap: () {
                  Navigator.of(c).pop();
                  PicoSettings.syncRequest.value++;
                },
              ),
              PicoRow(
                'Apple Health',
                sub: health,
                onTap: () => go(c, const PicoAppleHealth()),
              ),
            ]),
            const SizedBox(height: 12),
            group([
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Alert me about the band',
                          style: picoLabel(Glow.ink),
                        ),
                        Text(
                          'Nearly empty, or no sync for a day. The app sends nothing else.',
                          style: picoSmall(Glow.mut),
                        ),
                      ],
                    ),
                  ),
                  if (_prefsFailed)
                    Text('Unavailable', style: picoSmall(Glow.mut))
                  else if (_prefs == null)
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(),
                    )
                  else
                    Switch(
                      value: _prefs!.deviceEnabled,
                      onChanged: _savingAlerts ? null : _alerts,
                    ),
                ],
              ),
            ]),
            const SizedBox(height: 12),
            group([
              PicoRow(
                'Save a copy of my data',
                sub: 'Share a complete copy',
                onTap: _busy ? null : _export,
              ),
              if (_job == 'save') PicoStatus(_state, _progress),
              PicoRow(
                'Restore a copy',
                sub:
                    'One is kept on this iPhone daily, until you delete the app',
                onTap: _busy ? null : _restore,
              ),
              if (_job == 'restore')
                if (_state == PicoState.working && app?.deriving == true)
                  PicoStatus(
                    _state,
                    'Restoring. ${syncProgress(app)?.line ?? 'Working out your numbers'}.',
                    value: syncProgress(app)?.value,
                  )
                else
                  PicoStatus(_state, _progress),
              PicoRow(
                'Delete everything',
                sub: 'Erases all data in PicoWhoop',
                onTap: _deleting ? null : _delete,
              ),
              if (_deleting)
                const PicoStatus(
                  PicoState.working,
                  'Deleting your data from this iPhone',
                ),
            ]),
            if (_note != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_note!, style: picoBody(Glow.mut)),
              ),
            const SizedBox(height: 18),
            Text(
              'PicoWhoop${_version == null ? '' : ' $_version'}. Built on OpenStrap Edge.',
              textAlign: TextAlign.center,
              style: picoSmall(Glow.mut),
            ),
            TextButton(
              onPressed: () => showLicensePage(context: c),
              child: Text('Licences', style: picoSmall(Glow.mut)),
            ),
          ],
        ),
      ),
    );
  }
}

class PicoAboutYou extends StatefulWidget {
  const PicoAboutYou({super.key, this.initial, this.onSave});
  final Map<String, dynamic>? initial;
  final Future<void> Function(Map<String, dynamic>)? onSave;

  @override
  State<PicoAboutYou> createState() => _PicoAboutYouState();
}

class _PicoAboutYouState extends State<PicoAboutYou> {
  final _age = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();
  String? _sex, _error;
  bool _initialized = false, _saving = false;
  AppState? _app;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = watchAppOf(context);
    _app = app;
    if (_initialized) return;
    final values = widget.initial ?? app?.user ?? const <String, dynamic>{};
    _age.text = values['age']?.toString() ?? '';
    _height.text = values['height_cm']?.toString() ?? '';
    _weight.text = values['weight_kg']?.toString() ?? '';
    final sex = (values['sex'] as String?)?.toLowerCase();
    _sex = sex;
    _initialized = true;
  }

  @override
  void dispose() {
    _age.dispose();
    _height.dispose();
    _weight.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final age = Typed.of(_age.text),
        height = Typed.of(_height.text),
        weight = Typed.of(_weight.text);
    bool invalid(Typed t, double low, double high) =>
        t.bad ||
        (t.value != null &&
            (!t.value!.isFinite || t.value! <= low || t.value! >= high));
    if (invalid(age, 0, 120) ||
        (age.value != null && age.value != age.value!.roundToDouble())) {
      setState(
        () => _error = 'Enter an age from 1 to 119 years. Nothing was saved.',
      );
      return;
    }
    if (invalid(height, 50, 260)) {
      setState(
        () => _error =
            'Enter a height over 50 and under 260 cm. Nothing was saved.',
      );
      return;
    }
    if (invalid(weight, 20, 400)) {
      setState(
        () => _error =
            'Enter a weight over 20 and under 400 kg. Nothing was saved.',
      );
      return;
    }
    final app = _app;
    if (app == null && widget.onSave == null) {
      setState(() => _error = 'Could not save your profile. Try again.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final fields = <String, dynamic>{
        'age': age.value?.round(),
        'height_cm': height.value,
        'weight_kg': weight.value,
        'sex': _sex,
      };
      if (widget.onSave != null) {
        await widget.onSave!(fields);
      } else {
        await app!.updateProfile(fields);
      }
      if (mounted) Navigator.of(context).maybePop();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save your profile. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    watchAppOf(c);
    Widget field(String label, String unit, TextEditingController controller) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: picoBody(),
            decoration: InputDecoration(
              labelText: '$label ($unit)',
              labelStyle: picoBody(Glow.mut),
              hintText: 'Not set',
              hintStyle: picoBody(Glow.mut),
            ),
          ),
        );
    return Scaffold(
      backgroundColor: Glow.bg,
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, picoTop(c), 24, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PicoBack(''),
            const SizedBox(height: 14),
            Text('About you', style: picoTitle()),
            const SizedBox(height: 18),
            PicoCard(
              child: Column(
                children: [
                  field('Age', 'years', _age),
                  field('Height', 'cm', _height),
                  field('Weight', 'kg', _weight),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    style: picoBody(),
                    dropdownColor: Glow.card,
                    initialValue: _sex,
                    decoration: InputDecoration(
                      labelText: 'Sex',
                      labelStyle: picoBody(Glow.mut),
                    ),
                    hint: const Text('Not set'),
                    items: [
                      const DropdownMenuItem<String>(
                        value: null,
                        child: Text('Not set'),
                      ),
                      const DropdownMenuItem(value: 'f', child: Text('Female')),
                      const DropdownMenuItem(value: 'm', child: Text('Male')),
                      const DropdownMenuItem(
                        value: 'other',
                        child: Text('Prefer not to say'),
                      ),
                      if (_sex != null &&
                          !const ['f', 'm', 'other'].contains(_sex))
                        DropdownMenuItem(value: _sex, child: Text(_sex!)),
                    ],
                    onChanged: (v) => setState(() => _sex = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Used only to work out strain and calories. It stays on this iPhone.',
              style: picoBody(Glow.mut),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: picoBody()),
              ),
            const SizedBox(height: 18),
            PicoButton(
              _saving ? 'Saving...' : 'Save',
              onTap: _saving ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
