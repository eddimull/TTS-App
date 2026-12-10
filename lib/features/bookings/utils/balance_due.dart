/// Contract wording for when the balance is due. Mirrors the backend's
/// `Contracts::balanceDueClause()` so the preview reads the same as the PDF.
library;

/// Days before the performance the balance is due when a contract sets none.
const int defaultBalanceDueDays = 10;

const _ones = [
  'zero',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
  'eleven',
  'twelve',
  'thirteen',
  'fourteen',
  'fifteen',
  'sixteen',
  'seventeen',
  'eighteen',
  'nineteen',
];
const _tens = [
  '',
  '',
  'twenty',
  'thirty',
  'forty',
  'fifty',
  'sixty',
  'seventy',
  'eighty',
  'ninety',
];

/// Spells out 0–999 ("twenty-one", "one hundred five").
String numberToWords(int n) {
  if (n < 20) return _ones[n];
  if (n < 100) {
    final rest = n % 10;
    return _tens[n ~/ 10] + (rest == 0 ? '' : '-${_ones[rest]}');
  }
  final rest = n % 100;
  return '${_ones[n ~/ 100]} hundred${rest == 0 ? '' : ' ${numberToWords(rest)}'}';
}

/// The contract's days, or the standard ten when it sets none.
int effectiveBalanceDueDays(int? days) =>
    days == null || days < 0 ? defaultBalanceDueDays : days;

/// "on the day of the Performance" or "at least ten (10) days before the
/// Performance".
String balanceDueClause(int? days) {
  final d = effectiveBalanceDueDays(days);
  if (d == 0) return 'on the day of the Performance';
  final words = d < 1000 ? numberToWords(d) : '$d';
  return 'at least $words ($d) ${d == 1 ? 'day' : 'days'} before the Performance';
}
