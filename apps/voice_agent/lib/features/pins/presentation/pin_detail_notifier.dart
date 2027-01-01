import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';
import 'package:pa_core/features/pins/domain/pins_state.dart';

class PinDetailNotifier extends StateNotifier<PinDetailState> {
  PinDetailNotifier(this._repository, this._recordId)
      : super(const PinDetailLoading()) {
    load();
  }

  final PinsRepository _repository;
  final String _recordId;
  String? lastActionError;

  Future<void> load() async {
    state = const PinDetailLoading();
    lastActionError = null;
    try {
      final pin = await _repository.fetchPin(_recordId);
      // Disposed with its page (autoDispose): a page left before the answer
      // takes nothing more.
      if (mounted) state = PinDetailLoaded(pin: pin);
    } catch (e) {
      if (!mounted) return;
      state = PinDetailError(
        message: e.toString(),
        gone: e is PinNotFoundException,
      );
    }
  }

  Future<void> refresh() => load();

  /// Reads the pin again behind the one shown, which stays when it cannot be
  /// read.
  Future<void> reread() async {
    if (state is! PinDetailLoaded) return load();
    try {
      final pin = await _repository.fetchPin(_recordId);
      if (mounted) state = PinDetailLoaded(pin: pin);
    } on PinNotFoundException catch (e) {
      if (mounted) state = PinDetailError(message: e.toString(), gone: true);
    } catch (_) {
      // What was read is still worth showing.
    }
  }

  /// Shows the pin as the server answered a save, with no second read.
  void show(PinDetail pin) {
    lastActionError = null;
    state = PinDetailLoaded(pin: pin);
  }

  /// Unpin this reference. Returns true on success; on failure records
  /// [lastActionError] and returns false. The list refreshes on return per
  /// ADR-ARCH-011, so this notifier does not mutate list state. A refusal
  /// because the pin has a newer version reads it again.
  Future<bool> unpin() async {
    lastActionError = null;
    try {
      await _repository.unpin(_recordId);
      return true;
    } catch (e) {
      final message = e is PinsException ? e.message : e.toString();
      if (e is PinRefusedException && e.isStale) await load();
      lastActionError = message;
      return false;
    }
  }
}
