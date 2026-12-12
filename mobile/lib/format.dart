// Number and date text in Thai, mirroring lib/format.ts of the website.
// Thailand has no daylight saving, so "Thai time" is always UTC+7.

const _thaiOffset = Duration(hours: 7);

String _group(String digits) {
  final b = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
    b.write(digits[i]);
  }
  return b.toString();
}

/// ฿1,234.50
String baht(num n) {
  final neg = n < 0;
  final s = n.abs().toStringAsFixed(2);
  final dot = s.indexOf('.');
  return '${neg ? '-' : ''}฿${_group(s.substring(0, dot))}${s.substring(dot)}';
}

/// 1,234 or 1.25 (at most 3 decimals, no trailing zeros)
String qty(num n) {
  final neg = n < 0;
  var s = n.abs().toStringAsFixed(3);
  s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  final dot = s.indexOf('.');
  final whole = dot < 0 ? s : s.substring(0, dot);
  final frac = dot < 0 ? '' : s.substring(dot);
  return '${neg ? '-' : ''}${_group(whole)}$frac';
}

/// Line total rounded like the database: round(price * qty, 2).
/// price × quantity rounded to satang the way the database does it: in whole
/// numbers (satang × grams), half away from zero, so 163.70 × 2.25 = 368.33.
double lineTotal(num price, num quantity) {
  final milli = (price * 100).round() * (quantity * 1000).round(); // satang × 1000
  final cents = milli >= 0 ? (milli + 500) ~/ 1000 : -((-milli + 500) ~/ 1000);
  return cents / 100;
}

double round2(num n) => (n * 100).round() / 100;

DateTime _thaiNow() => DateTime.now().toUtc().add(_thaiOffset);

String _pad(int n) => n.toString().padLeft(2, '0');

String _ymd(DateTime d) => '${d.year}-${_pad(d.month)}-${_pad(d.day)}';

/// Today in Thailand as YYYY-MM-DD.
String todayTH() => _ymd(_thaiNow());

/// The hour (0-23) in Thailand now.
int thaiHourNow() => _thaiNow().hour;

String thisMonthTH() => todayTH().substring(0, 7);

DateTime _parseYmd(String ymd) {
  final p = ymd.split('-').map(int.parse).toList();
  return DateTime.utc(p[0], p[1], p.length > 2 ? p[2] : 1);
}

String addDays(String ymd, int n) => _ymd(_parseYmd(ymd).add(Duration(days: n)));

String addMonths(String ym, int n) {
  final d = _parseYmd('$ym-01');
  final m = DateTime.utc(d.year, d.month + n, 1);
  return '${m.year}-${_pad(m.month)}';
}

String monthEnd(String ym) {
  final d = _parseYmd('$ym-01');
  final last = DateTime.utc(d.year, d.month + 1, 0);
  return _ymd(last);
}

const _monthsShort = [
  'ม.ค.',
  'ก.พ.',
  'มี.ค.',
  'เม.ย.',
  'พ.ค.',
  'มิ.ย.',
  'ก.ค.',
  'ส.ค.',
  'ก.ย.',
  'ต.ค.',
  'พ.ย.',
  'ธ.ค.',
];
const _monthsLong = [
  'มกราคม',
  'กุมภาพันธ์',
  'มีนาคม',
  'เมษายน',
  'พฤษภาคม',
  'มิถุนายน',
  'กรกฎาคม',
  'สิงหาคม',
  'กันยายน',
  'ตุลาคม',
  'พฤศจิกายน',
  'ธันวาคม',
];
const _weekdays = ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];

/// "พ. 10 ธ.ค."
String dayLabel(String ymd) {
  final d = _parseYmd(ymd);
  return '${_weekdays[d.weekday - 1]} ${d.day} ${_monthsShort[d.month - 1]}';
}

/// "ธันวาคม 2569" (Buddhist year, as Thai phones show it)
String monthLabel(String ym) {
  final d = _parseYmd('$ym-01');
  return '${_monthsLong[d.month - 1]} ${d.year + 543}';
}

DateTime _toThai(String iso) => DateTime.parse(iso).toUtc().add(_thaiOffset);

/// "14:05"
/// Thai day (yyyy-mm-dd) of a moment given as ISO text.
String thaiDayOf(String iso) => _ymd(_toThai(iso));

String timeLabel(String iso) {
  final d = _toThai(iso);
  return '${_pad(d.hour)}:${_pad(d.minute)}';
}

/// "8 ธ.ค. 14:05"
String dateTimeLabel(String iso) {
  final d = _toThai(iso);
  return '${d.day} ${_monthsShort[d.month - 1]} ${_pad(d.hour)}:${_pad(d.minute)}';
}

/// Parse what a person typed into a number field; null when empty or not a number.
double? parseNum(String s) {
  final t = s.trim().replaceAll(',', '');
  return t.isEmpty ? null : double.tryParse(t);
}
