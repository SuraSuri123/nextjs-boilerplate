import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../bills.dart';
import '../format.dart';
import '../models.dart';
import '../outbox.dart';
import '../ui.dart';
import 'dashboard.dart';
import 'refund.dart';

enum _Mode { overview, day, month, product }

/// The overview with its live chart, income per day and per month, the bills
/// of a day, and sales per product.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({super.key});
  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  _Mode mode = _Mode.overview;
  String day = todayTH();
  String month = thisMonthTH();
  bool productByDay = false;

  /// v10: the branches the owner or main-branch staff can switch between.
  List<Branch> branches = const [];

  @override
  void initState() {
    super.initState();
    if (me?.seesAllBranches == true) {
      branchList()
          .then((b) {
            if (mounted) setState(() => branches = b);
          })
          .catchError((_) {}); // offline: this branch only, as before
    }
  }

  @override
  Widget build(BuildContext context) {
    final byDay = mode == _Mode.day || (mode == _Mode.product && productByDay);
    final today = todayTH();
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          child: Column(
            children: [
              if (branches.length > 1)
                Container(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: line)),
                  ),
                  child: TextTabs<int?>(
                    items: [
                      (null, me!.branchName.isEmpty ? 'สาขานี้' : me!.branchName),
                      (0, 'ทุกสาขา'),
                      for (final b in branches)
                        if (b.id != me!.branchId) (b.id, b.name),
                    ],
                    selected: reportBranch,
                    onTap: (v) => setState(() => reportBranch = v),
                  ),
                ),
              Container(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: line)),
                ),
                child: TextTabs<_Mode>(
                  expand: true,
                  fontSize: 15,
                  items: [
                    (_Mode.overview, 'ภาพรวม'),
                    (_Mode.day, 'รายวัน'),
                    (_Mode.month, 'รายเดือน'),
                    (_Mode.product, 'รายสินค้า'),
                  ],
                  selected: mode,
                  onTap: (m) => setState(() => mode = m),
                ),
              ),
              if (mode == _Mode.product)
                TextTabs<bool>(
                  items: [(false, 'ทั้งเดือน'), (true, 'วันเดียว')],
                  selected: productByDay,
                  onTap: (v) => setState(() => productByDay = v),
                ),
              if (mode == _Mode.overview)
                const SizedBox.shrink()
              else if (byDay)
                PeriodStepper(
                      label: day == today ? 'วันนี้ · ${dayLabel(day)}' : dayLabel(day),
                      onPrev: () => setState(() => day = addDays(day, -1)),
                      onNext: day.compareTo(today) >= 0 ? null : () => setState(() => day = addDays(day, 1)),
                    )
              else
                PeriodStepper(
                      label: monthLabel(month),
                      onPrev: () => setState(() => month = addMonths(month, -1)),
                      onNext: month.compareTo(thisMonthTH()) >= 0
                          ? null
                          : () => setState(() => month = addMonths(month, 1)),
                    ),
            ],
          ),
        ),
        Expanded(
          // a new branch choice loads every view again
          child: KeyedSubtree(
            key: ValueKey('branch$reportBranch'),
            child: switch (mode) {
            _Mode.overview => const OverviewView(),
            _Mode.day => _DayView(key: ValueKey(day), day: day),
            _Mode.month => _MonthView(
              key: ValueKey(month),
              month: month,
              onPickDay: (d) => setState(() {
                day = d;
                mode = _Mode.day;
              }),
            ),
            _Mode.product =>
              productByDay
                  ? _ProductSales(key: ValueKey('d$day'), from: day, to: day)
                  : _ProductSales(key: ValueKey('m$month'), from: '$month-01', to: monthEnd(month)),
            },
          ),
        ),
      ],
    );
  }
}

class _Totals extends StatelessWidget {
  final SummaryRow t;
  const _Totals(this.t);
  @override
  Widget build(BuildContext context) {
    Widget row(String l, String v, [Color? tone]) => Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(l, style: TextStyle(fontSize: 14, color: inkSoft)),
          ),
          Text(
            v,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tone, fontFeatures: tabular),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('รายได้ · ${t.bills} บิล', style: TextStyle(fontSize: 14, color: muted)),
              Text(
                baht(t.revenue),
                style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  fontFeatures: tabular,
                ),
              ),
            ],
          ),
        ),
        Divider(),
        if (t.refunds > 0) row('คืนเงิน', '-${baht(t.refunds)}', danger),
        row('ต้นทุน', baht(t.cost)),
        row('กำไร', baht(t.profit), t.profit < 0 ? danger : brand),
        row(paymentLabels['cash']!, baht(t.cash)),
        row(paymentLabels['transfer']!, baht(t.transfer)),
        SizedBox(height: 18),
      ],
    );
  }
}

class _DayView extends StatefulWidget {
  final String day;
  const _DayView({super.key, required this.day});
  @override
  State<_DayView> createState() => _DayViewState();
}

class _DayViewState extends State<_DayView> {
  SummaryRow totals = SummaryRow();
  List<Sale>? sales;
  DateTime? savedAt;
  int? busyId;
  late int _waiting = Outbox.instance.pendingSales;

  @override
  void initState() {
    super.initState();
    Outbox.instance.addListener(_outboxChanged);
    _load();
  }

  @override
  void dispose() {
    Outbox.instance.removeListener(_outboxChanged);
    super.dispose();
  }

  // A bill was sent: the database's totals now include it, so load them again.
  void _outboxChanged() {
    final w = Outbox.instance.pendingSales;
    final sent = w < _waiting;
    _waiting = w;
    if (sent) {
      _load();
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _load() async {
    try {
      final res = await Future.wait([incomeSummary(widget.day, widget.day, 'day'), salesOfDay(widget.day)]);
      if (!mounted) return;
      final t = res[0] as Fetched<SummaryRow>, b = res[1] as Fetched<Sale>;
      setState(() {
        totals = SummaryRow.sum(t.rows);
        sales = b.rows;
        savedAt = t.savedAt ?? b.savedAt;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => sales = []);
      toast(context, 'โหลดไม่สำเร็จ: ${errorText(e)}', error: true);
    }
  }

  Future<void> _refund(Sale s) async {
    setState(() => busyId = s.id);
    try {
      final r = await openRefund(context, s);
      if (r != null) await _load();
    } finally {
      if (mounted) setState(() => busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    // plus bills sold on this phone that the totals above do not have yet:
    // not sent, or sent after the copy kept on the phone was loaded
    final s = sales == null ? null : mergeOwnBills(widget.day, Fetched(sales!, savedAt));
    final inTotals = {for (final x in sales ?? <Sale>[]) x.number};
    final waiting = [for (final x in s ?? <Sale>[]) if (!inTotals.contains(x.number)) x];
    final waitingTotal = waiting.fold(0.0, (t, x) => t + x.total);
    return RefreshIndicator(
      color: brand,
      onRefresh: _load,
      child: ListView(
        children: [
          if (savedAt != null) SavedNote(savedAt!),
          _Totals(totals),
          if (waiting.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                'ยอดด้านบนยังไม่รวม ${waiting.length} บิล ${baht(waitingTotal)} ที่ขายในเครื่องนี้',
                style: TextStyle(color: warnInk, fontWeight: FontWeight.w600, fontSize: 14),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text('รายการขาย', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          Divider(),
          if (s == null)
            LoadingRows(count: 4, height: 80)
          else if (s.isEmpty)
            EmptyText('ไม่มีการขายในวันนี้')
          else
            for (final x in s) ...[_bill(x), Divider()],
          SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _bill(Sale s) {
    final small = TextStyle(fontSize: 14, color: inkSoft, fontFeatures: tabular);
    return Opacity(
      opacity: s.fullyRefunded ? 0.6 : 1,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text:
                          '${s.number} · ${timeLabel(s.date)} · ${s.payment == 'mixed' ? 'สด ${baht(s.cash)} + โอน ${baht(s.transfer)}' : paymentLabels[s.payment] ?? s.payment}',
                      children: [
                        if (s.queued)
                          TextSpan(
                            text: '  ยังไม่ซิงค์',
                            style: TextStyle(color: warnInk, fontWeight: FontWeight.w700),
                          ),
                        if (s.refundLabel != null)
                          TextSpan(
                            text: '  ${s.refundLabel}',
                            style: TextStyle(color: danger, fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                    style: TextStyle(fontSize: 14, color: muted),
                  ),
                ),
                Text(
                  baht(s.total),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    fontFeatures: tabular,
                    decoration: s.fullyRefunded ? TextDecoration.lineThrough : null,
                  ),
                ),
              ],
            ),
            SizedBox(height: 2),
            for (final it in s.items)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${it.productName} × ${qty(it.quantity)} ${unitLabel(it.unit)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                  ),
                  Text(baht(it.subtotal), style: small),
                ],
              ),
            if (s.discount > 0)
              Row(
                children: [
                  Expanded(
                    child: Text('ส่วนลด', style: small.copyWith(color: muted)),
                  ),
                  Text('-${baht(s.discount)}', style: small.copyWith(color: muted)),
                ],
              ),
            for (final r in s.refunds)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'คืนเงิน ${timeLabel(r.date)}${r.reason != null ? ' · ${r.reason}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small.copyWith(color: danger),
                    ),
                  ),
                  Text('-${baht(r.amount)}', style: small.copyWith(color: danger)),
                ],
              ),
            if (!s.queued && !s.fullyRefunded && s.taxInvoiceNo == null && me!.canVoid)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size(0, 36)),
                  onPressed: busyId == s.id ? null : () => _refund(s),
                  child: Text('คืนเงิน', style: TextStyle(color: danger, fontSize: 14)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MonthView extends StatefulWidget {
  final String month;
  final ValueChanged<String> onPickDay;
  const _MonthView({super.key, required this.month, required this.onPickDay});
  @override
  State<_MonthView> createState() => _MonthViewState();
}

class _MonthViewState extends State<_MonthView> {
  List<SummaryRow>? rows;
  DateTime? savedAt;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await incomeSummary('${widget.month}-01', monthEnd(widget.month), 'day');
      if (mounted) setState(() => (rows = r.rows, savedAt = r.savedAt, error = null));
    } catch (e) {
      if (mounted) setState(() => (rows = [], error = errorText(e)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = rows;
    final t = SummaryRow.sum(r ?? []);
    final max = (r ?? <SummaryRow>[]).fold(1.0, (m, x) => x.revenue > m ? x.revenue : m);
    return RefreshIndicator(
      color: brand,
      onRefresh: _load,
      child: ListView(
        children: [
          if (savedAt != null) SavedNote(savedAt!),
          if (error != null) ErrorLine('โหลดไม่สำเร็จ: $error'),
          _Totals(t),
          if (r != null && r.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'เฉลี่ยต่อวันที่ขาย ${baht(t.revenue / r.length)} · กำไร ${baht(t.profit / r.length)}',
                style: TextStyle(fontSize: 14, color: muted),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Text('แยกตามวัน', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          Divider(),
          if (r == null)
            LoadingRows()
          else if (r.isEmpty)
            EmptyText('ไม่มีการขายในเดือนนี้')
          else
            for (final x in r.reversed) ...[
              InkWell(
                onTap: () => widget.onPickDay(x.period),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(dayLabel(x.period), style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                          Text(
                            baht(x.revenue),
                            style: TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular),
                          ),
                        ],
                      ),
                      SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: (x.revenue / max).clamp(0, 1).toDouble(),
                                child: Container(height: 4, color: brand),
                              ),
                            ),
                          ),
                          SizedBox(width: 8),
                          Text(
                            '${x.bills} บิล · กำไร ${baht(x.profit)}',
                            style: TextStyle(fontSize: 12, color: muted, fontFeatures: tabular),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Divider(),
            ],
          SizedBox(height: 16),
        ],
      ),
    );
  }
}

enum _PSort { revenue, profit, quantity }

class _ProductSales extends StatefulWidget {
  final String from, to;
  const _ProductSales({super.key, required this.from, required this.to});
  @override
  State<_ProductSales> createState() => _ProductSalesState();
}

class _ProductSalesState extends State<_ProductSales> {
  List<ProductSalesRow>? rows;
  String? error;
  _PSort sort = _PSort.revenue;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await productSales(widget.from, widget.to);
      if (mounted) setState(() => (rows = r, error = null));
    } catch (e) {
      if (mounted) setState(() => (rows = [], error = errorText(e)));
    }
  }

  double _key(ProductSalesRow r) => switch (sort) {
    _PSort.revenue => r.revenue,
    _PSort.profit => r.profit,
    _PSort.quantity => r.quantity,
  };

  @override
  Widget build(BuildContext context) {
    final r = rows == null ? null : ([...rows!]..sort((a, b) => _key(b).compareTo(_key(a))));
    final revenue = (r ?? <ProductSalesRow>[]).fold(0.0, (s, x) => s + x.revenue);
    final profit = (r ?? <ProductSalesRow>[]).fold(0.0, (s, x) => s + x.profit);
    final margin = revenue > 0 ? (profit / revenue * 100).round() : 0;
    double bar(ProductSalesRow x) => sort == _PSort.profit ? x.profit : x.revenue;
    final max = (r ?? <ProductSalesRow>[]).fold(1.0, (m, x) => bar(x) > m ? bar(x) : m);

    return RefreshIndicator(
      color: brand,
      onRefresh: _load,
      child: ListView(
        children: [
          if (error != null) ErrorLine('โหลดไม่สำเร็จ: $error'),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ขายได้ · ${r?.length ?? 0} สินค้า', style: TextStyle(fontSize: 14, color: muted)),
                Text(
                  baht(revenue),
                  style: TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    fontFeatures: tabular,
                  ),
                ),
                Text.rich(
                  TextSpan(
                    text: 'กำไร ',
                    children: [
                      TextSpan(
                        text: baht(profit),
                        style: TextStyle(fontWeight: FontWeight.w700, color: profit < 0 ? danger : brand),
                      ),
                      TextSpan(text: ' ($margin%)'),
                    ],
                  ),
                  style: TextStyle(fontSize: 14, color: inkSoft, fontFeatures: tabular),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: line)),
            ),
            child: TextTabs<_PSort>(
              items: [(_PSort.revenue, 'ขายได้มาก'), (_PSort.profit, 'กำไรมาก'), (_PSort.quantity, 'จำนวนมาก')],
              selected: sort,
              onTap: (s) => setState(() => sort = s),
            ),
          ),
          if (r == null)
            LoadingRows()
          else if (r.isEmpty)
            const EmptyText('ไม่มีการขายในช่วงนี้')
          else
            for (var k = 0; k < r.length; k++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '${k + 1}',
                        style: TextStyle(fontSize: 14, color: faint, fontFeatures: tabular),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  r[k].name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                              ),
                              Text(
                                baht(r[k].revenue),
                                style: TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${qty(r[k].quantity)} ${unitLabel(r[k].unit)} · ${r[k].bills} บิล',
                                  style: TextStyle(fontSize: 14, color: muted),
                                ),
                              ),
                              Text(
                                'กำไร ${baht(r[k].profit)} · ${r[k].margin}%',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: r[k].profit < 0 ? danger : brand,
                                  fontFeatures: tabular,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: (bar(r[k]) / max).clamp(0, 1).toDouble(),
                              child: Container(height: 4, color: brand.withValues(alpha: 0.7)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
            ],
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
