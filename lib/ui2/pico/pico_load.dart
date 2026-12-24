import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_state.dart';
import '../revision.dart';
import '../screens/home_screen.dart';
import 'pico_data.dart';

mixin PicoLoad<T extends StatefulWidget> on State<T>, RevisionReload<T> {
  PicoData? data;
  bool loading = true, failed = false;
  bool get scoreAfterLoad => false;
  void initPico(PicoData? injected) {
    if (injected != null) {
      data = injected;
      loading = false;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) reload();
      });
    }
  }

  @override
  void reload() {
    loadPico();
  }

  Future<void> loadPico() async {
    final repo = repoOf(context);
    if (repo == null) {
      if (mounted) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
      return;
    }
    final token = beginRead(#pico);
    try {
      final result = await PicoData.load(repo);
      if (!mounted || !stillNewest(#pico, token)) return;
      setState(() {
        data = result;
        loading = false;
        failed = false;
      });
      if (mounted && scoreAfterLoad && result.needsScoring) {
        try {
          context.read<AppState>().kickScoringPipeline();
        } catch (_) {}
      }
    } catch (_) {
      if (stillNewest(#pico, token)) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
    }
  }
}
