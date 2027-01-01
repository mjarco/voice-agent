import 'package:pa_core/features/money/domain/money.dart';

// The Polish words of the household ledger: personal-agent sends keys and
// numbers. They are desk-agent's (`money_words.dart` there), as an app cannot
// import the other.

const movementKinds = ['expense', 'income', 'transfer'];

String kindLabel(String kind) => switch (kind) {
  'expense' => 'Wydatek',
  'income' => 'Wpływ',
  'transfer' => 'Własny',
  _ => 'Nieznany',
};

const _months = [
  'sty', 'lut', 'mar', 'kwi', 'maj', 'cze', //
  'lip', 'sie', 'wrz', 'paź', 'lis', 'gru',
];

/// "24 gru, 09:05", in local time.
String dayTime(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.day} ${_months[l.month - 1]}, ${two(l.hour)}:${two(l.minute)}';
}

/// "1 234,50".
String _number(double v) {
  final s = v.abs().toStringAsFixed(2);
  final whole = s.substring(0, s.length - 3);
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write('\u00a0');
    b.write(whole[i]);
  }
  return '$b,${s.substring(s.length - 2)}';
}

/// "−12,34 zł", "+1 000,00 zł", "250,00 zł" for a transfer.
String movementAmount(MoneyMovement m) {
  final unit = m.currency == 'PLN' || m.currency.isEmpty ? 'zł' : m.currency;
  final v = '${_number(m.amount)}\u00a0$unit';
  return switch (m.kind) {
    'expense' => '−$v',
    'income' => '+$v',
    _ => v,
  };
}

/// "1 ruch", "3 ruchy", "12 ruchów".
String movementsCount(int n) {
  if (n == 1) return '1 ruch';
  final tens = n % 100;
  final ones = n % 10;
  final few = ones >= 2 && ones <= 4 && (tens < 12 || tens > 14);
  return '$n ${few ? 'ruchy' : 'ruchów'}';
}

/// What a movement leaves open.
String clarifyLabel(String key) {
  String after() => key.substring(key.indexOf(':') + 1);
  if (key.startsWith('unknown_card:')) return 'nieznana karta ••${after()}';
  if (key.startsWith('unknown_account:')) return 'nieznane konto „${after()}”';
  if (key.startsWith('unknown_to_account:')) {
    return 'nieznane konto docelowe „${after()}”';
  }
  return switch (key) {
    'kind' => 'rodzaj ruchu',
    'category' => 'kategoria',
    'account' => 'konto',
    'to_account' => 'konto docelowe',
    'format' => 'nowy wzór powiadomienia: sprawdź kwotę i rodzaj',
    _ => key,
  };
}

/// "1 234,50", "1234.5", "1 234 zł" → 1234.5; null for anything else or for
/// zero and less.
double? parseAmount(String s) {
  final t = s
      .replaceAll(RegExp(r'[\s\u00a0]'), '')
      .replaceAll(RegExp(r'zł$', caseSensitive: false), '')
      .replaceAll(',', '.');
  final v = double.tryParse(t);
  return v == null || !v.isFinite || v <= 0 ? null : v;
}

/// An amount for a field: "1234,5" → "1234,50"; whole without the comma.
String amountField(double? v) {
  if (v == null) return '';
  return v
      .toStringAsFixed(v == v.roundToDouble() ? 0 : 2)
      .replaceAll('.', ',');
}
