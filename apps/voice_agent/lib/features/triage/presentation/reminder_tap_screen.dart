import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:voice_agent/core/widgets/triage_actions.dart';

/// Where a timed reminder's tap lands (`/reminder/<routine_id>`): a triage's
/// commitment opens its talk, any other the agenda, as before. Offline, or
/// when PA does not answer soon, the agenda at once; so too when the talk
/// cannot open.
class ReminderTapScreen extends ConsumerStatefulWidget {
  const ReminderTapScreen({super.key, required this.routineId});

  final String routineId;

  /// How long the tap waits for PA before it goes to the agenda.
  static const wait = Duration(seconds: 5);

  @override
  ConsumerState<ReminderTapScreen> createState() => _ReminderTapScreenState();
}

class _ReminderTapScreenState extends ConsumerState<ReminderTapScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_route()));
  }

  Future<void> _route() async {
    try {
      final open = await ref
          .read(triagePortProvider)
          .open()
          .timeout(ReminderTapScreen.wait);
      for (final t in open) {
        if (t.routineId == widget.routineId) {
          if (!mounted) return;
          final opened = await openTriageTalk(
            context,
            ref,
            t,
            fromReminder: true,
            wait: ReminderTapScreen.wait,
          );
          if (opened) return;
          break;
        }
      }
    } on Object {
      // Offline, refused or slow: the agenda, as any reminder.
    }
    if (mounted) context.go('/agenda');
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
