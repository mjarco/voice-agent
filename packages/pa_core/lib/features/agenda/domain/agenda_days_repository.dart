import 'package:pa_core/core/models/agenda.dart';

/// The agenda of several days, one by one. Apart from [AgendaRepository],
/// which the phone keeps for today.
abstract class AgendaDaysRepository {
  /// [days] days from [from] (`YYYY-MM-DD`), 1 to 31.
  Future<AgendaDays> fetchDays(String from, int days);
}
