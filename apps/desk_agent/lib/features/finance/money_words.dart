import 'package:pa_core/features/finance/domain/gem.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/finance/finance_words.dart';

/// The words of the household ledger and of GEM (Polish): personal-agent
/// sends keys (a movement's `clarify`, the budget's `advice`, a GEM step's
/// `action`) and numbers; these say them.

const _monthNames = [
  'styczeń', 'luty', 'marzec', 'kwiecień', 'maj', 'czerwiec', //
  'lipiec', 'sierpień', 'wrzesień', 'październik', 'listopad', 'grudzień',
];

/// "grudzień 2026".
String monthName(DateTime m) => '${_monthNames[m.month - 1]} ${m.year}';

/// "2026-12" → "grudzień 2026"; anything else as it came.
String monthKeyName(String key) {
  final m = parseMonth(key);
  return m == null ? key : monthName(m);
}

/// "24 gru 2026, 09:05", in local time.
String dayTime(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${day(l)}, ${two(l.hour)}:${two(l.minute)}';
}

/// "2026-12-05" → "5 gru 2026".
String dayKeyName(String key) {
  final d = DateTime.tryParse(key);
  return d == null ? key : day(d);
}

const _weekdays = [
  'poniedziałek', 'wtorek', 'środa', 'czwartek', 'piątek', 'sobota', //
  'niedziela',
];

const _ofMonths = [
  'stycznia', 'lutego', 'marca', 'kwietnia', 'maja', 'czerwca', //
  'lipca', 'sierpnia', 'września', 'października', 'listopada', 'grudnia',
];

/// "2026-12-30" → "środa 30 grudnia".
String dayHeading(String key) {
  final d = DateTime.tryParse(key);
  return d == null
      ? key
      : '${_weekdays[d.weekday - 1]} ${d.day} ${_ofMonths[d.month - 1]}';
}

/// "1 ruch", "3 ruchy", "12 ruchów".
String movementsCount(int n) => '$n ${_plural(n, 'ruch', 'ruchy', 'ruchów')}';

/// "1 miesiąc", "3 miesiące", "12 miesięcy".
String monthsCount(int n) =>
    '$n ${_plural(n, 'miesiąc', 'miesiące', 'miesięcy')}';

String _plural(int n, String one, String few, String many) {
  if (n == 1) return one;
  final tens = n % 100;
  final ones = n % 10;
  if (ones >= 2 && ones <= 4 && (tens < 12 || tens > 14)) return few;
  return many;
}

const movementKinds = ['expense', 'income', 'transfer'];

String kindLabel(String kind) => switch (kind) {
  'expense' => 'Wydatek',
  'income' => 'Wpływ',
  'transfer' => 'Przelew własny',
  'unknown' => 'Nieznany',
  _ => kind,
};

String stateLabel(String state) => switch (state) {
  'new' => 'Nowy',
  'confirmed' => 'Potwierdzony',
  'duplicate' => 'Duplikat',
  _ => state,
};

/// "250,00 zł", without a direction.
String amountOf(MoneyMovement m) =>
    '${number(m.amount)}\u00a0'
    '${m.currency == 'PLN' || m.currency.isEmpty ? 'zł' : m.currency}';

/// A movement's amount with its direction: "−12,34 zł", "+1 000,00 zł",
/// "250,00 zł" for a transfer.
String movementAmount(MoneyMovement m) {
  final v = amountOf(m);
  return switch (m.kind) {
    'expense' => '−$v',
    'income' => '+$v',
    _ => v,
  };
}

/// What a movement leaves open, as the owner settles it.
String clarifyLabel(String key) {
  if (key.startsWith('unknown_card:')) {
    return 'nieznana karta ••${key.substring(13)}';
  }
  if (key.startsWith('unknown_account:')) {
    return 'nieznane konto „${key.substring(16)}”';
  }
  if (key.startsWith('unknown_to_account:')) {
    return 'nieznane konto docelowe „${key.substring(19)}”';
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

/// The first thing a movement asks, as a question.
String clarifyQuestion(MoneyMovement m) {
  if (m.pair != null) return 'Czy to przelew własny?';
  bool open(String key) => m.clarify.any((c) => c.startsWith(key));
  if (open('kind')) return 'Co to za ruch?';
  if (open('unknown_card:')) return 'Z którego konta jest ta karta?';
  if (open('account') || open('unknown_account:')) {
    return m.kind == 'income'
        ? 'Na które konto to przyszło?'
        : 'Z którego konta to poszło?';
  }
  if (open('to_account') || open('unknown_to_account:')) {
    return 'Na które konto?';
  }
  if (open('category')) return 'Jaka to kategoria?';
  if (open('format')) return 'Czy kwota i rodzaj się zgadzają?';
  return 'Co tu ustalić?';
}

/// Why a category was suggested.
String whyLabel(String why) => switch (why) {
  'place-rule' => 'zapamiętane dla tego miejsca',
  'store-type' => 'typ sklepu',
  'place' => 'położenie telefonu',
  _ => why,
};

String bankLabel(String bank) => switch (bank) {
  'ing' => 'ING',
  'millennium' => 'Millennium',
  'revolut' => 'Revolut',
  'cash' => 'Gotówka',
  'other' => 'Inny',
  _ => bank,
};

String accountKindLabel(String kind) => switch (kind) {
  'current' => 'bieżące',
  'savings' => 'oszczędnościowe',
  'cash' => 'gotówka',
  'external' => 'zewnętrzne',
  _ => kind,
};

/// Where the surplus goes, one sentence per key.
String adviceText(Advice a) => switch (a.kind) {
  'set_balance' => 'Wpisz saldo konta ${a.account}, żeby policzyć poduszkę.',
  'deficit' => 'Wydatki przewyższyły wpływy o ${zl(a.amount)}.',
  'cushion' =>
    'Odłóż ${zl(a.amount)} na poduszkę'
        '${a.account.isEmpty ? '' : ' (${a.account})'}; '
        'brakuje jej ${zl(a.left)}.',
  'allowance' =>
    'Wpłać ${zl(a.amount)} na ${a.account}; w tym roku zostało '
        '${zl(a.left)} limitu.',
  'rest' => 'Zostaje ${zl(a.amount)} bez przeznaczenia.',
  _ => '${a.kind}: ${zl(a.amount)}',
};

/// A GEM step in an account.
String gemStepText(GemStep s, {String pick = ''}) => switch (s.action) {
  'sell' =>
    'Sprzedaj całość ${s.code} (${units(s.qty)} j., ok. ${zl(s.valuePln)})',
  'buy' => 'Kup ok. ${units(s.qty)} j. ${s.code} za ok. ${zl(s.valuePln)}',
  'choose' =>
    'Wybierz instrument dla ${pick.isEmpty ? 'wskazania' : pick} '
        '(ok. ${zl(s.valuePln)}): w ustawieniach reguły',
  _ => '${s.action} ${s.code}',
};

/// "1 234,50", "1234.5", "1 234 zł" → 1234.5; null for anything else or
/// for zero and less.
double? parseAmount(String s) {
  final t = s
      .replaceAll(RegExp(r'[\s\u00a0]'), '')
      .replaceAll(RegExp(r'zł$', caseSensitive: false), '')
      .replaceAll(',', '.');
  final v = double.tryParse(t);
  return v == null || !v.isFinite || v <= 0 ? null : v;
}

/// An amount for a field: "1234,5" without spaces, "" for null.
String amountField(double? v) {
  if (v == null) return '';
  final s = v == v.roundToDouble()
      ? v.toStringAsFixed(0)
      : v.toStringAsFixed(2);
  return s.replaceAll('.', ',');
}
