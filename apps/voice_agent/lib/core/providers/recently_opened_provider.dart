import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/network/openings_port.dart';

/// The log of what the owner opened, in personal-agent; bound on the root
/// `ProviderScope`. Null without a binding: nothing is shown.
final openingsPortProvider = Provider<OpeningsPort?>((ref) => null);
