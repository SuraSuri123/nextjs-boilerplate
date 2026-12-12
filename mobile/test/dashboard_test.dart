import 'package:flutter_test/flutter_test.dart';
import 'package:stock_app/models.dart';
import 'package:stock_app/screens/dashboard.dart';

SummaryRow _r(String day, double net, {int? hour, int bills = 1}) => SummaryRow.fromJson({
  'period': day,
  'bills': bills,
  'revenue': net,
  'cost': net / 2,
  'profit': net / 2,
  'cash': net,
  'transfer': 0,
  'gross': net,
  'discounts': 0,
  'refunds': 0,
  'hour': hour,
});

void main() {
  const today = '2026-12-12';

  test('today: hours from the first busy one (or 6:00) to now, lined up with yesterday', () {
    final b = buckets(
      OverviewRange.today,
      today,
      [_r(today, 100, hour: 8), _r(today, 50, hour: 10)],
      [_r('2026-12-11', 70, hour: 5), _r('2026-12-11', 30, hour: 8), _r('2026-12-11', 999, hour: 20)],
      hourNow: 11,
    );
    expect(b.first.label, '05:00'); // yesterday sold at 5
    expect(b.last.label, '11:00'); // up to now, not yesterday's 20:00
    final at8 = b.firstWhere((x) => x.label == '08:00');
    expect(at8.now.revenue, 100);
    expect(at8.before.revenue, 30);
    expect(b.firstWhere((x) => x.label == '09:00').now.revenue, 0); // quiet hour is a zero, not a gap
  });

  test('7 days: day k of this week against day k of the week before', () {
    final d = rangeDates(OverviewRange.week, today);
    expect((d.from, d.to, d.prevFrom, d.prevTo), ('2026-12-06', today, '2026-11-29', '2026-12-05'));
    final b = buckets(OverviewRange.week, today, [_r('2026-12-06', 10), _r(today, 40)], [_r('2026-11-29', 20)], hourNow: 9);
    expect(b.length, 7);
    expect(b.first.now.revenue, 10);
    expect(b.first.before.revenue, 20);
    expect(b.last.now.revenue, 40);
    expect(rangeDates(OverviewRange.month, today).prevTo, '2026-11-12');
  });

  test('axis numbers are round and short', () {
    expect(SalesChart.niceMax(0), 1);
    expect(SalesChart.niceMax(730), 1000);
    expect(SalesChart.niceMax(1200), 2000);
    expect(SalesChart.niceMax(4100), 5000);
    expect(SalesChart.compact(5000), '5,000');
    expect(SalesChart.compact(25000), '25K');
    expect(SalesChart.compact(1500000), '1.5M');
  });

  test('the finger picks the nearest point', () {
    // plot from x=52 to width-10; 5 points over 300 px wide → step 59.5
    expect(SalesChart.indexAt(0, 300, 5), 0);
    expect(SalesChart.indexAt(52 + 59.5 * 2 + 10, 300, 5), 2);
    expect(SalesChart.indexAt(1000, 300, 5), 4);
  });

  test('metrics read the right field', () {
    final r = SummaryRow.fromJson({
      'period': today,
      'bills': 3,
      'revenue': 90,
      'cost': 50,
      'profit': 40,
      'cash': 90,
      'transfer': 0,
      'gross': 110,
      'discounts': 5,
      'refunds': 15,
    });
    expect([for (final m in Metric.values) metricOf(r, m)], [90, 110, 15, 5, 40, 3]);
  });

  test('just after midnight with nothing sold yet: one empty hour, no crash', () {
    final b = buckets(OverviewRange.today, today, [], [_r('2026-12-11', 70, hour: 8)], hourNow: 0);
    expect(b.map((x) => x.label), ['00:00']);
    expect(b.single.now.revenue, 0);
  });

  test('yesterday up to the same time: the current hour counts in proportion', () {
    final t = totalOf(
      [_r('2026-12-11', 1000, hour: 13), _r('2026-12-11', 600, hour: 14)],
      lastHour: 14,
      lastHourShare: 6 / 60,
    );
    expect(t.revenue, 1060);
  });

  test('percentages: crumbs from adding are zero, huge changes are capped', () {
    final crumbs = totalOf([_r('2026-12-11', 12.10), _r('2026-12-11', 15.20), _r('2026-12-11', -27.30)]);
    expect(crumbs.revenue, 0);
    expect(changeOf(50, crumbs.revenue, upIsGood: true).text, 'ใหม่');
    expect(changeOf(5000, 1, upIsGood: true).text, '▲ >999%');
    expect(changeOf(90, 100, upIsGood: true), (text: '▼ 10.0%', good: false));
    expect(changeOf(90, 100, upIsGood: false).good, isTrue); // fewer refunds is good
    expect(changeOf(-50, -100, upIsGood: true), (text: '▲ 50.0%', good: true)); // a smaller loss
    expect(changeOf(0, 0, upIsGood: true).text, 'ไม่เปลี่ยน');
  });
}
