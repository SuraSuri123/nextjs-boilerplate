import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../ui.dart';

const _cols = ['ต้นงวด', 'รับเข้า', 'ขาย', 'เอาออก', 'ปรับ', 'ปลายงวด'];

/// Monthly stock report: opening, in, out and closing per product.
class ReportTab extends StatefulWidget {
  const ReportTab({super.key});
  @override
  State<ReportTab> createState() => _ReportTabState();
}

class _ReportTabState extends State<ReportTab> {
  String month = thisMonthTH();
  List<StockReportRow>? rows;
  bool onlyMoved = true;
  int _req = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final req = ++_req;
    setState(() => rows = null);
    try {
      final r = await stockReport('$month-01', monthEnd(month));
      if (mounted && req == _req) setState(() => rows = r);
    } catch (e) {
      if (!mounted || req != _req) return;
      setState(() => rows = []);
      toast(context, 'โหลดรายงานไม่สำเร็จ: ${errorText(e)}', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = rows;
    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          child: PeriodStepper(
            label: monthLabel(month),
            onPrev: () {
              month = addMonths(month, -1);
              _load();
            },
            onNext: month.compareTo(thisMonthTH()) >= 0
                ? null
                : () {
                    month = addMonths(month, 1);
                    _load();
                  },
          ),
        ),
        Expanded(
          child: r == null ? const LoadingRows() : RefreshIndicator(color: brand, onRefresh: _load, child: _body(r)),
        ),
      ],
    );
  }

  Widget _body(List<StockReportRow> r) {
    double pos(double v) => v > 0 ? v : 0;
    final opening = r.fold(0.0, (s, x) => s + pos(x.opening) * x.costPrice);
    final closing = r.fold(0.0, (s, x) => s + pos(x.closing) * x.costPrice);
    final received = r.fold(0.0, (s, x) => s + x.receivedValue);
    final removed = r.fold(0.0, (s, x) => s + x.removedValue);
    final losses = r.where((x) => x.removed > 0).toList()..sort((a, b) => b.removedValue.compareTo(a.removedValue));
    final shown = r.where((x) => !onlyMoved || x.moved).toList();

    Widget stat(String l, String v, {Color tone = ink, bool strong = false}) => Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              l,
              style: TextStyle(
                color: strong ? ink : const Color(0xFF475569),
                fontWeight: strong ? FontWeight.w700 : null,
              ),
            ),
          ),
          Text(
            v,
            style: TextStyle(
              color: tone,
              fontWeight: FontWeight.w700,
              fontSize: strong ? 18 : 15,
              fontFeatures: tabular,
            ),
          ),
        ],
      ),
    );

    return ListView(
      children: [
        stat('มูลค่าสต็อกต้นเดือน', baht(opening)),
        stat('รับเข้า (ทุน)', '+${baht(received)}', tone: brand),
        stat('เสีย / หาย / ใช้เอง (ทุน)', '−${baht(removed)}', tone: danger),
        stat('มูลค่าสต็อกปลายเดือน', baht(closing), strong: true),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text('มูลค่าต้นและปลายเดือนคิดจากราคาทุนปัจจุบัน', style: TextStyle(fontSize: 12, color: muted)),
        ),
        if (losses.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: Text('ของที่เอาออก (ไม่ใช่การขาย)', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const Divider(),
          for (final x in losses) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      x.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  Text(
                    '${qty(x.removed)} ${unitLabel(x.unit)} · ',
                    style: const TextStyle(fontSize: 14, color: Color(0xFF475569), fontFeatures: tabular),
                  ),
                  Text(
                    baht(x.removedValue),
                    style: const TextStyle(fontSize: 14, color: danger, fontFeatures: tabular),
                  ),
                ],
              ),
            ),
            const Divider(),
          ],
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 4, 4),
          child: Row(
            children: [
              const Expanded(
                child: Text('เข้า-ออกรายสินค้า', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              InkWell(
                onTap: () => setState(() => onlyMoved = !onlyMoved),
                child: Row(
                  children: [
                    Checkbox(value: onlyMoved, onChanged: (v) => setState(() => onlyMoved = v ?? true)),
                    const Text('เฉพาะที่เคลื่อนไหว', style: TextStyle(fontSize: 14, color: Color(0xFF475569))),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (shown.isEmpty)
          const EmptyText('ไม่มีความเคลื่อนไหวในเดือนนี้')
        else ...[
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                for (final c in _cols)
                  Expanded(
                    child: Text(
                      c,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: muted),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(),
          for (var k = 0; k < shown.length; k++) ...[
            if (k == 0 || shown[k - 1].category != shown[k].category) GroupLabel(shown[k].category),
            _row(shown[k]),
            const Divider(),
          ],
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _row(StockReportRow x) {
    final vals = [x.opening, x.received, x.sold, x.removed, x.adjusted, x.closing];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              text: x.name,
              children: [
                TextSpan(
                  text: ' (${unitLabel(x.unit)})${x.isActive ? '' : ' · เลิกขาย'}',
                  style: const TextStyle(fontWeight: FontWeight.w400, color: faint),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              for (var c = 0; c < vals.length; c++)
                Expanded(
                  child: Text(
                    '${c == 4 && vals[c] > 0 ? '+' : ''}${qty(vals[c])}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontFeatures: tabular,
                      fontWeight: c == 5 ? FontWeight.w700 : null,
                      color: c == 1 && vals[c] != 0
                          ? brand
                          : (c == 2 || c == 3) && vals[c] != 0
                          ? danger
                          : c != 5 && vals[c] == 0
                          ? const Color(0xFFCBD5E1)
                          : ink,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
