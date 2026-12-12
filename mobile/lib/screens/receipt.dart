import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../bills.dart';
import '../format.dart';
import '../layout.dart';
import '../models.dart';
import '../outbox.dart';
import '../ui.dart';
import 'refund.dart';

/// A receipt laid out like a 58 mm till slip: black on white, one column.
/// The same widget is drawn into the printer later, so it keeps to plain
/// text and thin rules.
class ReceiptView extends StatelessWidget {
  final Sale sale;
  final ReceiptHeader header;
  const ReceiptView({super.key, required this.sale, required this.header});

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(fontSize: 14, color: Colors.black, height: 1.35, fontFeatures: tabular);
    final bold = TextStyle(fontWeight: FontWeight.w700);
    Widget pair(String l, String r, {TextStyle? style}) => DefaultTextStyle.merge(
      style: style,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(l)),
          Text(r),
        ],
      ),
    );
    final rule = Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Divider(color: Colors.black, height: 1, thickness: 1),
    );
    final s = sale;
    final change = s.change;
    final vat = s.vatRate != null;
    final small = TextStyle(fontSize: 12);
    String plain(double v) => baht(v).replaceFirst('฿', '');

    return DefaultTextStyle(
      style: base,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            header.name,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          if (header.address != null) Text(header.address!, textAlign: TextAlign.center),
          if (header.phone != null) Text('โทร ${header.phone}', textAlign: TextAlign.center),
          if (header.vatRegistered && header.taxId != null) ...[
            Text('เลขประจำตัวผู้เสียภาษี ${header.taxId}', textAlign: TextAlign.center, style: small),
            Text(header.branchLabel, textAlign: TextAlign.center, style: small),
          ],
          if (s.isTaxInvoice && s.posNo != null) Text('POS# ${s.posNo}', textAlign: TextAlign.center, style: small),
          SizedBox(height: 4),
          Text(s.isTaxInvoice ? 'ใบกำกับภาษีอย่างย่อ' : 'ใบเสร็จรับเงิน', textAlign: TextAlign.center, style: bold),
          rule,
          pair('เลขที่', s.number),
          pair('วันที่', dateTimeLabel(s.date)),
          if (s.sellerName != null) pair('ผู้ขาย', s.sellerName!),
          rule,
          for (final it in s.items) ...[
            Text(vat && it.vatExempt ? '${it.productName} (ยกเว้น VAT)' : it.productName),
            pair(
              '  ${qty(it.quantity)} ${unitLabels[it.unit] ?? it.unit} × ${baht(it.unitPrice).replaceFirst('฿', '')}',
              baht(it.subtotal).replaceFirst('฿', ''),
            ),
          ],
          rule,
          if (s.discount > 0) ...[
            pair('รวม', baht(s.subtotal).replaceFirst('฿', '')),
            pair('ส่วนลด', '-${baht(s.discount).replaceFirst('฿', '')}'),
          ],
          pair('ยอดสุทธิ', baht(s.total), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          if (vat && s.isTaxInvoice) ...[
            if (s.exemptAmount > 0) pair('สินค้ายกเว้น VAT', plain(s.exemptAmount), style: small),
            pair('มูลค่าก่อน VAT', plain(s.vatBase), style: small),
            pair('VAT ${qty(s.vatRate!)}%', plain(s.vatAmount), style: small),
          ],
          if (vat) Text('ราคารวมภาษีมูลค่าเพิ่มแล้ว', textAlign: TextAlign.center, style: small),
          if (s.cash > 0) pair('เงินสด', baht(s.cash).replaceFirst('฿', '')),
          if (s.transfer > 0) pair('โอน/สแกน', baht(s.transfer).replaceFirst('฿', '')),
          if (s.cashReceived != null && change != null) ...[
            pair('รับเงินมา', baht(s.cashReceived!).replaceFirst('฿', '')),
            pair('เงินทอน', baht(change).replaceFirst('฿', ''), style: bold),
          ],
          if (s.taxInvoiceNo != null) ...[
            rule,
            Text('ออกใบกำกับภาษีเต็มรูปแล้ว เลขที่ ${s.taxInvoiceNo}', textAlign: TextAlign.center, style: small),
          ],
          if (s.queued) ...[rule, Text('ยังไม่ได้ส่งเข้าระบบ (ไม่มีเน็ต)', textAlign: TextAlign.center)],
          if (s.voided) ...[rule, Text('คืนเงินทั้งบิลแล้ว', textAlign: TextAlign.center, style: bold)],
          for (final r in s.refunds) ...[
            rule,
            pair('คืนเงิน ${dateTimeLabel(r.date)}', '-${plain(r.amount)}', style: bold),
            for (final it in s.items)
              if (r.items[it.id] != null)
                pair('  ${it.productName} × ${qty(r.items[it.id]!)}', '', style: small),
            if (r.reason != null) Text('  ${r.reason}', style: small),
          ],
          if (s.refunds.isNotEmpty) pair('คงเหลือสุทธิ', baht(s.kept), style: bold),
          if (header.footer != null) ...[rule, Text(header.footer!, textAlign: TextAlign.center)],
        ],
      ),
    );
  }
}

/// Full screen receipt after a sale, or when looking a bill up again.
class ReceiptScreen extends StatefulWidget {
  final Sale sale;
  final bool justSold;
  const ReceiptScreen({super.key, required this.sale, this.justSold = false});
  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  late Sale sale = widget.sale;
  bool get justSold => widget.justSold && sale.refunds.isEmpty;

  @override
  Widget build(BuildContext context) {
    final canRefund = me!.canVoid && !sale.queued && !sale.fullyRefunded && sale.taxInvoiceNo == null && sale.id > 0;
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: line)),
              ),
              padding: EdgeInsets.fromLTRB(16, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      justSold ? 'บันทึกการขายแล้ว' : 'ใบเสร็จ ${sale.number}',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: justSold ? brand : ink),
                    ),
                  ),
                  if (canRefund)
                    TextButton(
                      onPressed: () async {
                        final r = await openRefund(context, sale);
                        if (r != null && mounted) setState(() => sale = r);
                      },
                      child: Text('คืนเงิน', style: TextStyle(color: danger, fontWeight: FontWeight.w600)),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, sale),
                    child: Text('ปิด', style: TextStyle(color: muted)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Container(
                    width: 300,
                    padding: EdgeInsets.all(16),
                    // a paper slip: white in the dark look too
                    decoration: BoxDecoration(color: Colors.white, border: Border.all(color: line)),
                    child: ReceiptView(sale: sale, header: me!.receipt),
                  ),
                ),
              ),
            ),
            if (justSold && sale.change != null && sale.change! > 0)
              Container(
                color: brandSoft,
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'เงินทอน ${baht(sale.change!)}',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: brand),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, sale),
                style: FilledButton.styleFrom(textStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                child: Text(justSold ? 'ขายบิลต่อไป' : 'กลับ'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the receipts page (today's bills first).
Future<void> openReceipts(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReceiptsScreen()));

/// A day's bills, newest first; tap one to see its receipt again (and give
/// money back). Without internet it shows the list kept on this phone plus
/// the bills this phone sold since, marked "ยังไม่ซิงค์" until they are sent.
/// On a wide screen the receipt opens beside the list.
class ReceiptsScreen extends StatefulWidget {
  const ReceiptsScreen({super.key});
  @override
  State<ReceiptsScreen> createState() => _ReceiptsScreenState();
}

class _ReceiptsScreenState extends State<ReceiptsScreen> {
  String day = todayTH();
  Fetched<Sale>? fetched;
  String? error;
  String? picked; // receipt number open beside the list
  int _req = 0;
  late int _waiting = Outbox.instance.pendingSales;
  late bool _online = netOnline.value;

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

  // A bill was sent (or a new one queued): redraw, and after a send load the
  // database's list again.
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
      final f = await receiptsOfDay(day);
      if (mounted && req == _req) {
        setState(() {
          fetched = f;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && req == _req) {
        setState(() {
          fetched = const Fetched<Sale>([]);
          error = errorText(e);
        });
      }
    }
  }

  void _go(int n) {
    final d = addDays(day, n);
    if (d.compareTo(todayTH()) > 0) return;
    setState(() {
      day = d;
      picked = null;
    });
    _load();
  }

  Future<void> _refund(Sale s) async {
    final r = await openRefund(context, s);
    if (r != null) _load(quiet: true);
  }

  Widget _row(Sale s, {required bool wide, required bool on}) {
    return InkWell(
      onTap: () async {
        if (wide) {
          setState(() => picked = s.number);
          return;
        }
        final r = await Navigator.of(context).push(MaterialPageRoute<Sale>(builder: (_) => ReceiptScreen(sale: s)));
        if (r != null && r.refunds.length != s.refunds.length) _load(quiet: true);
      },
      child: Container(
        decoration: BoxDecoration(
          color: on ? brandSoft : null,
          border: Border(bottom: BorderSide(color: line)),
        ),
        padding: EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: Text(timeLabel(s.date), style: TextStyle(fontFeatures: tabular, color: muted)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.number, style: TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                    [
                      paymentLabels[s.payment] ?? s.payment,
                      if (s.sellerName != null) s.sellerName!,
                      if (s.refundLabel != null) s.refundLabel!,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: s.refundLabel != null ? danger : muted),
                  ),
                  if (s.queued)
                    Padding(
                      padding: EdgeInsets.only(top: 3),
                      child: Text(
                        'ยังไม่ซิงค์',
                        style: TextStyle(fontSize: 13, color: warnInk, fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
            Text(
              baht(s.total),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontFeatures: tabular,
                decoration: s.fullyRefunded ? TextDecoration.lineThrough : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(List<Sale>? list, {required bool wide, String? on}) {
    final f = fetched;
    final queued = list?.where((s) => s.queued).length ?? 0;
    final kept = list?.fold(0.0, (t, s) => t + s.kept) ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PeriodStepper(
          label: day == todayTH() ? 'วันนี้ · ${dayLabel(day)}' : dayLabel(day),
          onPrev: () => _go(-1),
          onNext: day == todayTH() ? null : () => _go(1),
        ),
        if (f != null && f.savedAt != null) SavedNote(f.savedAt!),
        if (error != null) ErrorLine('โหลดบิลจากระบบไม่ได้: $error'),
        if (list != null && list.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: line)),
            ),
            padding: EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Text(
              '${list.length} บิล · รวม ${baht(kept)}${queued > 0 ? ' · ยังไม่ซิงค์ $queued บิล' : ''}',
              style: TextStyle(color: muted, fontSize: 14),
            ),
          ),
        Expanded(
          child: list == null
              ? SingleChildScrollView(child: LoadingRows())
              : list.isEmpty
              ? SingleChildScrollView(child: EmptyText(day == todayTH() ? 'วันนี้ยังไม่มีบิล' : 'ไม่มีบิลในวันนั้น'))
              : RefreshIndicator(
                  onRefresh: () => _load(quiet: true),
                  child: ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, k) => _row(list[k], wide: wide, on: list[k].number == on),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _pane(Sale s) {
    final canRefund = me!.canVoid && !s.queued && !s.fullyRefunded && s.taxInvoiceNo == null && s.id > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          padding: EdgeInsets.fromLTRB(16, 4, 8, 4),
          constraints: BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(
                child: Text('ใบเสร็จ ${s.number}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              if (canRefund)
                OutlinedButton(
                  onPressed: () => _refund(s),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: danger,
                    side: BorderSide(color: danger),
                    minimumSize: Size(0, 44),
                  ),
                  child: Text('คืนเงิน', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Center(
              child: Container(
                width: 300,
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, border: Border.all(color: line)),
                child: ReceiptView(sale: s, header: me!.receipt),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = fetched;
    final list = f == null ? null : mergeOwnBills(day, f);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: line)),
              ),
              padding: EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(
                children: [
                  IconButton(onPressed: () => Navigator.pop(context), icon: Glyph('‹', size: 30), tooltip: 'กลับ'),
                  Expanded(
                    child: Text('ใบเสร็จ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (_, c) {
                  if (c.maxWidth < splitFrom) return Readable(child: _list(list, wide: false));
                  final sel = list == null || list.isEmpty
                      ? null
                      : list.firstWhere((s) => s.number == picked, orElse: () => list.first);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 400, child: _list(list, wide: true, on: sel?.number)),
                      VerticalDivider(width: 1, color: line),
                      Expanded(
                        child: sel == null
                            ? EmptyText(list == null ? '' : 'เลือกบิลทางซ้ายเพื่อดูใบเสร็จ')
                            : ColoredBox(color: panel, child: _pane(sel)),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
