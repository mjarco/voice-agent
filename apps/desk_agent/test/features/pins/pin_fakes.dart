import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/core/network/pin_writer.dart';
import 'package:pa_core/features/pins/domain/pin_lines.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

/// In-memory pins: a list the writer below changes, as PA would.
class FakePinsRepository implements PinsRepository {
  FakePinsRepository(List<PinDetail> pins, {this.listError}) : pins = [...pins];

  final List<PinDetail> pins;
  final Object? listError;
  final unpinned = <String>[];

  @override
  Future<List<PinSummary>> fetchPins() async {
    if (listError != null) throw listError!;
    return [
      for (final p in pins)
        PinSummary(
          recordId: p.recordId,
          pinName: p.pinName,
          createdAt: p.createdAt,
        ),
    ];
  }

  @override
  Future<PinDetail> fetchPin(String recordId) async {
    for (final p in pins) {
      if (p.recordId == recordId) return p;
    }
    throw PinNotFoundException();
  }

  @override
  Future<void> unpin(String recordId) async {
    unpinned.add(recordId);
    pins.removeWhere((p) => p.recordId == recordId);
  }

  void put(PinDetail pin) {
    final i = pins.indexWhere((p) => p.recordId == pin.recordId);
    if (i < 0) {
      pins.insert(0, pin);
    } else {
      pins[i] = pin;
    }
  }
}

class FakePinWriter implements PinWriter {
  FakePinWriter(this.repo, {this.proposal = 'Propozycja', this.refuse});

  final FakePinsRepository repo;
  final String proposal;
  final Object? refuse;
  final created = <PinTextCreateRequest>[];
  final edits = <(String, String?, String?)>[];
  final pinned = <PinCreateRequest>[];
  final suggested = <(String, String)>[];
  int _next = 100;

  @override
  Future<PinSuggestion> suggestPinFromText(String text) async =>
      PinSuggestion(name: proposal, aliases: const ['brama']);

  @override
  Future<PinSuggestion> suggestPin(
    String conversationId,
    String eventId,
  ) async {
    suggested.add((conversationId, eventId));
    return PinSuggestion(name: proposal);
  }

  @override
  Future<PinCreateResult> createTextPin(PinTextCreateRequest request) async {
    if (refuse != null) throw refuse!;
    created.add(request);
    final pin = PinDetail(
      recordId: 'r${_next++}',
      pinName: request.name,
      text: request.text,
      aliases: request.aliases,
      createdAt: DateTime.utc(2026, 12, 22, 10),
    );
    repo.put(pin);
    return PinCreateResult(pin: pin, created: true);
  }

  @override
  Future<PinCreateResult> createPin(PinCreateRequest request) async {
    if (refuse != null) throw refuse!;
    pinned.add(request);
    final pin = PinDetail(
      recordId: 'r${_next++}',
      pinName: request.name,
      text: 'z rozmowy',
      conversationId: request.conversationId,
      createdAt: DateTime.utc(2026, 12, 22, 10),
    );
    repo.put(pin);
    return PinCreateResult(pin: pin, created: true);
  }

  @override
  Future<PinCreateResult> editPin(
    String recordId, {
    String? name,
    String? text,
  }) async {
    if (refuse != null) throw refuse!;
    edits.add((recordId, name, text));
    final old = await repo.fetchPin(recordId);
    final pin = PinDetail(
      recordId: recordId,
      pinName: name ?? old.pinName,
      text: text ?? old.text,
      createdAt: old.createdAt,
    );
    repo.put(pin);
    return PinCreateResult(pin: pin, created: false);
  }
}

List<PinDetail> samplePins() => [
  PinDetail(
    recordId: 'r1',
    pinName: 'Numer do hydraulika',
    text: 'Pan Marek: 600 100 200',
    createdAt: DateTime.utc(2026, 12, 20, 10),
  ),
  PinDetail(
    recordId: 'r2',
    pinName: 'Rozmiar buta córki',
    text: '33',
    createdAt: DateTime.utc(2026, 12, 18, 12),
  ),
];

/// Ticks as personal-agent does: on the line, guarded by its text.
class FakePinLineTicker implements PinLineTicker {
  FakePinLineTicker(this.repo, {this.refuse});

  final FakePinsRepository repo;
  Object? refuse;
  final calls = <(String, int, String, bool)>[];

  @override
  Future<PinDetail> setLine(
    String recordId,
    PinLine line, {
    required bool done,
  }) async {
    calls.add((recordId, line.n, line.text, done));
    if (refuse != null) throw refuse!;
    final old = await repo.fetchPin(recordId);
    final lines = old.text.split('\n');
    lines[line.n] = lines[line.n].replaceFirst(
      RegExp(r'\[[ xX]\]'),
      done ? '[x]' : '[ ]',
    );
    final pin = PinDetail(
      recordId: recordId,
      pinName: old.pinName,
      text: lines.join('\n'),
      createdAt: old.createdAt,
    );
    repo.put(pin);
    return pin;
  }
}

PinDetail checklistPin() => PinDetail(
  recordId: 'c1',
  pinName: 'Lista na wyjazd',
  text: '# Wyjazd\n- [ ] paszport\n- [x] ładowarka\n  - [ ] kabel\nKoniec.',
  createdAt: DateTime.utc(2026, 12, 21, 9),
);
