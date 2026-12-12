// Sales overview (ภาพรวม): headline numbers against the period before, a line
// chart of the chosen number, and the same figures as a table. Refreshes by
// itself every 15 seconds while it is on screen and the internet is there, so
// a bill sold on any phone shows within moments.
//
// One query does it all: income_summary (by hour for today, by day for 7 or
// 30 days) for this period and for the one before.

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../outbox.dart';
import '../ui.dart';

enum OverviewRange { today, week, month }

enum Metric { net, gross, refunds, discounts, profit, bills }

const _metricLabels = {
  Metric.net: 'ยอดสุทธิ',
  Metric.gross: 'ยอดขาย',
  Metric.refunds: 'คืนเงิน',
  Metric.discounts: 'ส่วนลด',
  Metric.profit: 'กำไร',
  Metric.bills: 'จำนวนบิล',
};

/// More of it is good news (refunds and discounts are not).
const _upIsGood = {Metric.net, Metric.gross, Metric.profit, Metric.bills};

double metricOf(SummaryRow r, Metric m) => switch (m) {
  Metric.net => r.revenue,
  Metric.gross => r.gross,
  Metric.refunds => r.refunds,
  Metric.discounts => r.discounts,
  Metric.profit => r.profit,
  Metric.bills => r.bills.toDouble(),
};

String metricText(Metric m, double v) => m == Metric.bills ? qty(v) : baht(v);

/// One point of the chart: an hour of a day, or a day.
class Bucket {
  final String label; // "14:00" or "ส. 12 ธ.ค."
  final SummaryRow now;
  final SummaryRow before;
  const Bucket(this.label, this.now, this.before);
}

/// The periods compared, as income_summary arguments.
({String from, String to, String group, String prevFrom, String prevTo}) rangeDates(OverviewRange r, String today) =>
    switch (r) {
      OverviewRange.today => (
        from: today,
        to: today,
        group: 'hour',
        prevFrom: addDays(today, -1),
        prevTo: addDays(today, -1),
      ),
      OverviewRange.week => (
        from: addDays(today, -6),
        to: today,
        group: 'day',
        prevFrom: addDays(today, -13),
        prevTo: addDays(today, -7),
      ),
      OverviewRange.month => (
        from: addDays(today, -29),
        to: today,
        group: 'day',
        prevFrom: addDays(today, -59),
        prevTo: addDays(today, -30),
      ),
    };

/// Lines up this period's rows with the period before's: by hour of the day
/// (today, from the first busy hour to now) or by day number in the period.
List<Bucket> buckets(
  OverviewRange r,
  String today,
  List<SummaryRow> now,
  List<SummaryRow> before, {
  required int hourNow,
}) {
  final d = rangeDates(r, today);
  if (r == OverviewRange.today) {
    final a = {for (final x in now) x.hour ?? 0: x};
    final b = {for (final x in before) x.hour ?? 0: x};
    final busy = [...a.keys, ...b.keys];
    final first = math.min(busy.isEmpty ? 6 : busy.reduce(math.min), 6);
    final last = math.max(hourNow, a.keys.isEmpty ? 0 : a.keys.reduce(math.max));
    return [
      for (var h = first; h <= last; h++)
        Bucket('${h.toString().padLeft(2, '0')}:00', a[h] ?? const SummaryRow(), b[h] ?? const SummaryRow()),
    ];
  }
  final a = {for (final x in now) x.period: x};
  final b = {for (final x in before) x.period: x};
  final days = r == OverviewRange.week ? 7 : 30;
  return [
    for (var k = 0; k < days; k++)
      Bucket(
        dayLabel(addDays(d.from, k)),
        a[addDays(d.from, k)] ?? const SummaryRow(),
        b[addDays(d.prevFrom, k)] ?? const SummaryRow(),
      ),
  ];
}

class OverviewView extends StatefulWidget {
  const OverviewView({super.key});
  @override
  State<OverviewView> createState() => _OverviewViewState();
}

class _OverviewViewState extends State<OverviewView> {
  OverviewRange range = OverviewRange.today;
  Metric metric = Metric.net;
  Fetched<SummaryRow>? now, before;
  String? error;
  DateTime? loadedAt;
  int? picked; // bucket under the finger
  Timer? _timer;
  int _req = 0;
  late int _waiting = Outbox.instance.pendingSales;
  late bool _online = netOnline.value;

  static const refreshEvery = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(refreshEvery, (_) => _tick());
    Outbox.instance.addListener(_outboxChanged);
    netOnline.addListener(_netChanged);
  }

  @override
  void dispose() {
    _timer?.cancel();
    Outbox.instance.removeListener(_outboxChanged);
    netOnline.removeListener(_netChanged);
    super.dispose();
  }

  // Only while this page is on screen (other tabs switch tickers off) and online.
  void _tick() {
    if (!mounted || !netOnline.value || !TickerMode.valuesOf(context).enabled) return;
    _load(quiet: true);
  }

  void _outboxChanged() {
    final w = Outbox.instance.pendingSales;
    if (w < _waiting) _load(quiet: true); // this phone's offline bills just arrived
    _waiting = w;
  }

  void _netChanged() {
    if (netOnline.value && !_online) _load(quiet: true);
    _online = netOnline.value;
  }

  Future<void> _load({bool quiet = false}) async {
    final req = ++_req;
    final d = rangeDates(range, todayTH());
    if (!quiet) {
      setState(() {
        now = null;
        picked = null;
      });
    }
    try {
      final r = await Future.wait([
        incomeSummary(d.from, d.to, d.group),
        incomeSummary(d.prevFrom, d.prevTo, d.group),
      ]);
      if (!mounted || req != _req) return;
      setState(() {
        now = r[0];
        before = r[1];
        error = null;
        loadedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted || req != _req) return;
      setState(() {
        error = errorText(e);
        now ??= const Fetched([]);
        before ??= const Fetched([]);
      });
    }
  }

  String get _beforeName => switch (range) {
    OverviewRange.today => 'เมื่อวาน',
    OverviewRange.week => '7 วันก่อนหน้า',
    OverviewRange.month => '30 วันก่อนหน้า',
  };

  String get _nowName => switch (range) {
    OverviewRange.today => 'วันนี้',
    OverviewRange.week => '7 วันล่าสุด',
    OverviewRange.month => '30 วันล่าสุด',
  };

  @override
  Widget build(BuildContext context) {
    final n = now, b = before;
    final today = todayTH();
    final hourNow = thaiHourNow();
    final bs = n == null || b == null ? null : buckets(range, today, n.rows, b.rows, hourNow: hourNow);
    final totalNow = SummaryRow.sum(n?.rows ?? []);
    // today is compared with yesterday up to the same hour, so the numbers are fair
    final totalBefore = SummaryRow.sum([
      for (final x in b?.rows ?? <SummaryRow>[])
        if (range != OverviewRange.today || (x.hour ?? 0) <= hourNow) x,
    ]);
    final savedAt = n?.savedAt ?? b?.savedAt;

    return RefreshIndicator(
      color: brand,
      onRefresh: () => _load(quiet: true),
      child: ListView(
        children: [
          TextTabs<OverviewRange>(
            items: [(OverviewRange.today, 'วันนี้'), (OverviewRange.week, '7 วัน'), (OverviewRange.month, '30 วัน')],
            selected: range,
            onTap: (r) {
              setState(() => range = r);
              _load();
            },
          ),
          if (savedAt != null) SavedNote(savedAt),
          if (error != null && savedAt == null) ErrorLine('โหลดไม่สำเร็จ: $error'),
          if (bs == null)
            LoadingRows(count: 5)
          else ...[
            _kpis(totalNow, totalBefore),
            _chartBlock(bs),
            _table(bs),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Text(
                savedAt != null
                    ? 'จะอัปเดตเองเมื่อต่อเน็ต'
                    : 'อัปเดตเองทุก 15 วินาที${loadedAt == null ? '' : ' · ล่าสุด ${_clock(loadedAt!)}'}',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _clock(DateTime t) {
    final th = t.toUtc().add(const Duration(hours: 7));
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(th.hour)}:${two(th.minute)}:${two(th.second)}';
  }

  // ------------------------------------------------------------------ numbers

  Widget _kpis(SummaryRow t, SummaryRow p) {
    final compare = range == OverviewRange.today ? 'เมื่อวานถึงเวลาเดียวกัน' : _beforeName;
    return LayoutBuilder(
      builder: (_, box) {
        final cols = box.maxWidth >= 640 ? 3 : 2;
        final w = (box.maxWidth - 32 - (cols - 1) * 8) / cols;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in Metric.values)
                    SizedBox(width: w, child: _tile(m, metricOf(t, m), metricOf(p, m))),
                ],
              ),
              Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('เปอร์เซ็นต์เทียบกับ $compare · แตะตัวเลขเพื่อดูกราฟ', style: TextStyle(fontSize: 12, color: muted)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tile(Metric m, double v, double p) {
    final on = m == metric;
    String change;
    Color tone;
    if (p == 0) {
      change = v == 0 ? 'ไม่เปลี่ยน' : 'ใหม่';
      tone = muted;
    } else {
      final pct = (v - p) / p.abs() * 100;
      final up = pct >= 0;
      change = '${up ? '▲' : '▼'} ${pct.abs() >= 100 ? pct.abs().round() : pct.abs().toStringAsFixed(1)}%';
      tone = pct.abs() < 0.05 ? muted : ((up == _upIsGood.contains(m)) ? brand : danger);
    }
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        onTap: () => setState(() => metric = m),
        child: Container(
          constraints: BoxConstraints(minHeight: 76),
          padding: EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: on ? brandSoft : panel,
            border: Border(bottom: BorderSide(color: on ? brand : line, width: on ? 2 : 1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_metricLabels[m]!, style: TextStyle(fontSize: 13, color: inkSoft)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  metricText(m, v),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: ink),
                ),
              ),
              Text(change, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: tone)),
            ],
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------- chart

  Widget _chartBlock(List<Bucket> bs) {
    final k = (picked ?? bs.length - 1).clamp(0, bs.length - 1);
    final pick = bs[k];
    final prevColor = isDark ? muted : faint;
    Widget key(Color c, String text, {double w = 2}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 16, height: w, color: c),
        SizedBox(width: 6),
        Text(text, style: TextStyle(fontSize: 12, color: inkSoft)),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_metricLabels[metric]!, style: TextStyle(fontWeight: FontWeight.w700)),
          SizedBox(height: 2),
          // what the finger is on (or the latest point): the chart's tooltip
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${pick.label}  '),
                TextSpan(
                  text: metricText(metric, metricOf(pick.now, metric)),
                  style: TextStyle(fontWeight: FontWeight.w700, color: ink),
                ),
                TextSpan(text: '  ·  $_beforeName ${metricText(metric, metricOf(pick.before, metric))}'),
              ],
            ),
            style: TextStyle(fontSize: 13, color: muted, fontFeatures: tabular),
          ),
          SizedBox(height: 8),
          LayoutBuilder(
            builder: (_, box) {
              final h = math.min(220.0, math.max(160.0, box.maxWidth * 0.45));
              void at(Offset o) {
                final i = SalesChart.indexAt(o.dx, box.maxWidth, bs.length);
                if (i != picked) setState(() => picked = i);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => at(d.localPosition),
                onHorizontalDragUpdate: (d) => at(d.localPosition),
                child: SizedBox(
                  height: h,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: SalesChart(
                      now: [for (final x in bs) metricOf(x.now, metric)],
                      before: [for (final x in bs) metricOf(x.before, metric)],
                      labels: [for (final x in bs) x.label],
                      picked: k,
                      money: metric != Metric.bills,
                      colors: (line: brand, prev: prevColor, grid: line, text: muted, surface: paper, cross: inkSoft),
                    ),
                  ),
                ),
              );
            },
          ),
          SizedBox(height: 8),
          Wrap(
            spacing: 16,
            children: [key(brand, _nowName), key(prevColor, _beforeName, w: 1.5)],
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------- table

  Widget _table(List<Bucket> bs) {
    final rows = [
      for (final x in bs.reversed)
        if (x.now.bills > 0 || x.now.revenue != 0 || x.now.refunds != 0) x,
    ];
    final head = TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600);
    final cell = TextStyle(fontSize: 14, fontFeatures: tabular, color: ink);
    Widget r(List<Widget> c, {bool top = false}) => Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: top ? 6 : 9),
      child: Row(
        children: [
          Expanded(flex: 4, child: c[0]),
          Expanded(flex: 2, child: Align(alignment: Alignment.centerRight, child: c[1])),
          Expanded(flex: 4, child: Align(alignment: Alignment.centerRight, child: c[2])),
          Expanded(flex: 4, child: Align(alignment: Alignment.centerRight, child: c[3])),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(range == OverviewRange.today ? 'รายชั่วโมง' : 'รายวัน', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        Container(height: 1, color: line),
        r([
          Text(range == OverviewRange.today ? 'เวลา' : 'วัน', style: head),
          Text('บิล', style: head),
          Text('ยอดสุทธิ', style: head),
          Text('กำไร', style: head),
        ], top: true),
        if (rows.isEmpty)
          EmptyText(range == OverviewRange.today ? 'วันนี้ยังไม่มีการขาย' : 'ช่วงนี้ไม่มีการขาย')
        else
          for (final x in rows)
            r([
              Text(x.label, style: cell),
              Text('${x.now.bills}', style: cell),
              Text(baht(x.now.revenue), style: cell.copyWith(fontWeight: FontWeight.w600)),
              Text(baht(x.now.profit), style: cell.copyWith(color: x.now.profit < 0 ? danger : ink)),
            ]),
      ],
    );
  }
}

/// A line chart of one number: this period (2 px, with a light wash under it
/// and a dot on the latest point) and the period before (thinner, grey). Plain
/// hairline grid, no second axis. [picked] gets a crosshair.
class SalesChart extends CustomPainter {
  final List<double> now, before;
  final List<String> labels;
  final int picked;
  final bool money;
  final ({Color line, Color prev, Color grid, Color text, Color surface, Color cross}) colors;

  SalesChart({
    required this.now,
    required this.before,
    required this.labels,
    required this.picked,
    required this.money,
    required this.colors,
  });

  static const left = 52.0, right = 10.0, top = 8.0, bottom = 22.0;

  /// The point nearest to x (in the chart's own coordinates).
  static int indexAt(double x, double width, int count) {
    if (count <= 1) return 0;
    final step = (width - left - right) / (count - 1);
    return ((x - left) / step).round().clamp(0, count - 1);
  }

  /// A round top for the value axis: 1, 2 or 5 times a power of ten.
  static double niceMax(double v) {
    if (v <= 0) return 1;
    final p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final m in [1.0, 2.0, 5.0, 10.0]) {
      if (v <= m * p) return m * p;
    }
    return 10 * p;
  }

  /// Axis numbers: in full under 10,000, then 10K, 1.5M.
  static String compact(double v) {
    if (v.abs() >= 1000000) return '${_trim(v / 1000000)}M';
    if (v.abs() >= 10000) return '${_trim(v / 1000)}K';
    return qty(v);
  }

  static String _trim(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  TextPainter _text(String s, double size) =>
      TextPainter(text: TextSpan(text: s, style: TextStyle(fontSize: size, color: colors.text)), textDirection: TextDirection.ltr)
        ..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final n = now.length;
    if (n == 0) return;
    final w = size.width - left - right, h = size.height - top - bottom;
    final hi = [...now, ...before].fold(0.0, math.max);
    final lo = [...now, ...before].fold(0.0, math.min); // profit can go below 0
    final top0 = niceMax(hi);
    final bot0 = lo < 0 ? -niceMax(-lo) : 0.0;
    double x(int k) => left + (n == 1 ? w / 2 : w * k / (n - 1));
    double y(double v) => top + h * (1 - (v - bot0) / (top0 - bot0));

    // grid: zero, half way and the top, hairline and solid
    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    for (final v in {bot0, 0.0, (top0 + bot0) / 2, top0}) {
      final yy = y(v).roundToDouble() + 0.5;
      canvas.drawLine(Offset(left, yy), Offset(size.width - right, yy), grid);
      final t = _text(compact(v), 11);
      t.paint(canvas, Offset(left - 6 - t.width, yy - t.height / 2));
    }

    // x labels: about five, never overlapping
    final every = math.max(1, (n / 5).ceil());
    double lastRight = -1;
    for (var k = 0; k < n; k++) {
      if (k % every != 0 && k != n - 1) continue;
      final t = _text(labels[k], 11);
      final lx = (x(k) - t.width / 2).clamp(0.0, size.width - t.width);
      if (lx < lastRight + 6) continue;
      t.paint(canvas, Offset(lx, size.height - bottom + 6));
      lastRight = lx + t.width;
    }

    Path path(List<double> v) {
      final p = Path()..moveTo(x(0), y(v[0]));
      for (var k = 1; k < v.length; k++) {
        p.lineTo(x(k), y(v[k]));
      }
      return p;
    }

    // the period before: thinner and grey, under this period
    canvas.drawPath(
      path(before),
      Paint()
        ..color = colors.prev
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    // this period: a light wash, then the 2 px line
    final wash = path(now)
      ..lineTo(x(n - 1), y(math.max(bot0, 0)))
      ..lineTo(x(0), y(math.max(bot0, 0)))
      ..close();
    canvas.drawPath(wash, Paint()..color = colors.line.withValues(alpha: 0.10));
    canvas.drawPath(
      path(now),
      Paint()
        ..color = colors.line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );

    // crosshair on the picked point
    final px = x(picked);
    canvas.drawLine(
      Offset(px, top),
      Offset(px, top + h),
      Paint()
        ..color = colors.cross
        ..strokeWidth = 1,
    );
    void dot(double v, Color c) {
      final o = Offset(px, y(v));
      canvas.drawCircle(o, 6, Paint()..color = colors.surface); // 2 px ring in the surface colour
      canvas.drawCircle(o, 4, Paint()..color = c);
    }

    dot(before[picked], colors.prev);
    dot(now[picked], colors.line);
  }

  @override
  bool shouldRepaint(SalesChart o) =>
      o.picked != picked ||
      o.money != money ||
      o.colors != colors ||
      !_same(o.now, now) ||
      !_same(o.before, before) ||
      !_same(o.labels, labels);

  static bool _same<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var k = 0; k < a.length; k++) {
      if (a[k] != b[k]) return false;
    }
    return true;
  }
}
