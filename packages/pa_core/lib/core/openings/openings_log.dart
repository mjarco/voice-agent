import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/network/openings_port.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The device's side of the log of openings (ADR-CORE-157 of personal-agent):
/// a queue kept on the device, sent at once when it can be and with its own
/// times when it could not.
class OpeningsLog {
  OpeningsLog(
    this._port, {
    DateTime Function() clock = DateTime.now,
    void Function()? onSent,
  }) : _clock = clock,
       _onSent = onSent;

  /// How long a thing stays in view before it counts; passing through does
  /// not.
  static const moment = Duration(seconds: 5);

  static const _key = 'openings_queue_v1';

  /// More than months of use offline; the oldest go first.
  static const _most = 2000;

  final OpeningsPort _port;
  final DateTime Function() _clock;

  /// Told after each part that left the device.
  final void Function()? _onSent;
  final _random = Random.secure();
  Future<void> _turn = Future.value();
  bool _sending = false;

  /// Keeps that [ref] was in view since [moment] ago, then sends what waits.
  Future<void> opened(OpenedKind kind, String ref) async {
    final o = Opening(
      id: [
        for (var i = 0; i < 16; i++)
          _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join(),
      kind: kind,
      ref: ref,
      openedAt: _clock().subtract(moment),
    );
    await _change((all) => [...all, o]);
    await flush();
  }

  /// Sends what waits; what cannot go now stays for the next time.
  Future<void> flush() async {
    if (_sending) return;
    _sending = true;
    try {
      while (true) {
        final batch = (await _change((all) => all))
            .take(OpeningsPort.maxBatch)
            .toList();
        if (batch.isEmpty) return;
        if (await _port.send(batch) == OpeningsSent.later) return;
        final gone = {for (final o in batch) o.id};
        await _change((all) => [for (final o in all) if (!gone.contains(o.id)) o]);
        _onSent?.call();
      }
    } finally {
      _sending = false;
    }
  }

  /// One change of the kept queue at a time.
  Future<List<Opening>> _change(
    List<Opening> Function(List<Opening> all) change,
  ) {
    final done = _turn.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final all = _read(prefs.getString(_key));
      final next = change(all);
      if (!identical(next, all)) {
        final kept = next.length > _most
            ? next.sublist(next.length - _most)
            : next;
        await prefs.setString(
          _key,
          jsonEncode([for (final o in kept) o.toMap()]),
        );
      }
      return next;
    });
    _turn = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  static List<Opening> _read(String? raw) {
    if (raw == null) return [];
    try {
      final json = jsonDecode(raw);
      return json is List
          ? json.map(Opening.tryFromMap).nonNulls.toList()
          : [];
    } on FormatException {
      return [];
    }
  }
}
