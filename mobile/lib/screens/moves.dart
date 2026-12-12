import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../bills.dart';
import '../format.dart';
import '../models.dart';
import '../outbox.dart';
import '../ui.dart';

enum _Kind { all, inn, sale, out, adjust }

final _kinds = <_Kind, (String, List<String>?)>{
  _Kind.all: ('ทั้งหมด', null),
  _Kind.inn: ('รับเข้า', ['receive', 'create']),
  _Kind.sale: ('ขาย', ['sale', 'void', 'refund']),
  _Kind.out: ('เอาออก', ['waste', 'use', 'lost', 'return']),
  _Kind.adjust: ('ปรับยอด', ['adjust']),
};

/// Every stock movement in a period: the shop's ledger.
class MovesTab extends StatefulWidget {
  const MovesTab({super.key});
  @override
  State<MovesTab> createState() => _MovesTabState();
}

class _MovesTabState extends State<MovesTab> {
  String to = todayTH();
  int days = 1;
  _Kind kind = _Kind.all;
  Fetched<StockMove>? fetched;
  int _req = 0;
  late int _waiting = Outbox.instance.pendingSales;
  late bool _online = netOnline.value;

  String get from => addDays(to, 1 - days);

  /// What the database (or the phone's copy) has, plus sales not sent yet.
  List<StockMove>? get moves {
    final f = fetched;
    if (f == null) return null;
    final rs = _kinds[kind]!.$2;
    return [if (rs == null || rs.contains('sale')) ...waitingMoves(from: from, to: to, sentAfter: f.savedAt), ...f.rows];
  }

  @override
  void initState() {
    super.initState();
    Outbox.instance.addListener(_outboxChanged);
    netOnline.addListener(_netChanged);
    _load();
  }

  @override
  void dispose() {
    Outbox.instance.removeListener(_outboxChanged);
    netOnline.removeListener(_netChanged);
    super.dispose();
  }

  // A bill was sent: its lines now come from the database.
  void _outboxChanged() {
    final w = Outbox.instance.pendingSales;
    final sent = w < _waiting;
    _waiting = w;
    if (sent) {
      _load(quiet: true);
    } else if (mounted) {
      setState(() {});
    }
  }

  void _netChanged() {
    final back = netOnline.value && !_online;
    _online = netOnline.value;
    if (back) _load(quiet: true);
  }

  Future<void> _load({bool quiet = false}) async {
    final req = ++_req;
    if (!quiet) setState(() => fetched = null);
    try {
      final f = await listMoves(from, to, reasons: _kinds[kind]!.$2);
      if (mounted && req == _req) setState(() => fetched = f);
    } catch (e) {
      if (!mounted || req != _req) return;
      setState(() => fetched = const Fetched([]));
      toast(context, 'โหลดประวัติไม่สำเร็จ: ${errorText(e)}', error: true);
    }
  }

  void _set(VoidCallback f) {
    setState(f);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final today = todayTH();
    final m = moves;
    var inValue = 0.0, outCount = 0, outValue = 0.0;
    for (final x in m ?? <StockMove>[]) {
      if (x.reason == 'receive' || x.reason == 'create') inValue += (x.unitCost ?? 0) * x.change;
      if (removeReasons.contains(x.reason)) {
        outCount++;
        outValue += (x.unitCost ?? 0) * -x.change;
      }
    }

    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          child: Column(
            children: [
              PeriodStepper(
                label: days == 1 ? dayLabel(to) : '${dayLabel(from)} – ${dayLabel(to)}',
                onPrev: () => _set(() => to = addDays(to, -days)),
                onNext: to.compareTo(today) >= 0
                    ? null
                    : () => _set(() {
                        final next = addDays(to, days);
                        to = next.compareTo(today) > 0 ? today : next;
                      }),
              ),
              TextTabs<int>(
                items: [(1, 'วันเดียว'), (7, '7 วัน'), (30, '30 วัน')],
                selected: days,
                onTap: (d) => _set(() => days = d),
              ),
              TextTabs<_Kind>(
                items: [for (final e in _kinds.entries) (e.key, e.value.$1)],
                selected: kind,
                onTap: (k) => _set(() => kind = k),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: brand,
            onRefresh: () => _load(quiet: true),
            child: ListView(
              children: [
                if (fetched?.savedAt != null) SavedNote(fetched!.savedAt!),
                if (m != null && m.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text.rich(
                      TextSpan(
                        text: '${m.length} รายการ',
                        children: [
                          if (inValue > 0) ...[
                            TextSpan(text: ' · รับเข้ามูลค่า '),
                            TextSpan(
                              text: baht(inValue),
                              style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                            ),
                          ],
                          if (outCount > 0) ...[
                            TextSpan(text: ' · เอาออกมูลค่า '),
                            TextSpan(
                              text: baht(outValue),
                              style: TextStyle(color: danger, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ],
                      ),
                      style: TextStyle(fontSize: 14, color: muted, fontFeatures: tabular),
                    ),
                  ),
                if (m == null)
                  LoadingRows()
                else if (m.isEmpty)
                  const EmptyText('ไม่มีความเคลื่อนไหวในช่วงนี้')
                else ...[
                  const Divider(),
                  for (final x in m) ...[
                    MoveTile(
                      x,
                      name: x.productName ?? 'สินค้า #${x.productId}',
                      unit: x.productUnit == null ? '' : unitLabel(x.productUnit!),
                    ),
                    const Divider(),
                  ],
                  if (fetched!.rows.length >= 300)
                    Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'แสดง 300 รายการล่าสุด เลือกช่วงวันให้สั้นลงเพื่อดูทั้งหมด',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
