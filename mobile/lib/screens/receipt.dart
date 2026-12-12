import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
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
    const base = TextStyle(fontSize: 14, color: Colors.black, height: 1.35, fontFeatures: tabular);
    const bold = TextStyle(fontWeight: FontWeight.w700);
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
    const rule = Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Divider(color: Colors.black, height: 1, thickness: 1),
    );
    final s = sale;
    final change = s.change;
    final vat = s.vatRate != null;
    final small = const TextStyle(fontSize: 12);
    String plain(double v) => baht(v).replaceFirst('฿', '');

    return DefaultTextStyle(
      style: base,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            header.name,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          if (header.address != null) Text(header.address!, textAlign: TextAlign.center),
          if (header.phone != null) Text('โทร ${header.phone}', textAlign: TextAlign.center),
          if (header.vatRegistered && header.taxId != null) ...[
            Text('เลขประจำตัวผู้เสียภาษี ${header.taxId}', textAlign: TextAlign.center, style: small),
            Text(header.branchLabel, textAlign: TextAlign.center, style: small),
          ],
          if (s.isTaxInvoice && s.posNo != null) Text('POS# ${s.posNo}', textAlign: TextAlign.center, style: small),
          const SizedBox(height: 4),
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
          pair('ยอดสุทธิ', baht(s.total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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
          if (s.queued) ...[rule, const Text('ยังไม่ได้ส่งเข้าระบบ (ไม่มีเน็ต)', textAlign: TextAlign.center)],
          if (s.voided) ...[rule, const Text('คืนเงินทั้งบิลแล้ว', textAlign: TextAlign.center, style: bold)],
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
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: line)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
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
                      child: const Text('คืนเงิน', style: TextStyle(color: danger, fontWeight: FontWeight.w600)),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, sale),
                    child: const Text('ปิด', style: TextStyle(color: muted)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Center(
                  child: Container(
                    width: 300,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(border: Border.all(color: line)),
                    child: ReceiptView(sale: sale, header: me!.receipt),
                  ),
                ),
              ),
            ),
            if (justSold && sale.change != null && sale.change! > 0)
              Container(
                color: brandSoft,
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'เงินทอน ${baht(sale.change!)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: brand),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, sale),
                style: FilledButton.styleFrom(textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                child: Text(justSold ? 'ขายบิลต่อไป' : 'กลับ'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Today's bills, newest first; tap one to see its receipt again.
class TodayReceiptsSheet extends StatefulWidget {
  const TodayReceiptsSheet({super.key});
  @override
  State<TodayReceiptsSheet> createState() => _TodayReceiptsSheetState();
}

class _TodayReceiptsSheetState extends State<TodayReceiptsSheet> {
  List<Sale>? sales;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await receiptsOfDay(todayTH());
      if (mounted) setState(() => sales = r);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Widget _row(BuildContext context, Sale s) {
    return InkWell(
      onTap: () async {
        final r = await Navigator.of(context).push(MaterialPageRoute<Sale>(builder: (_) => ReceiptScreen(sale: s)));
        if (r != null && r.refunds.length != s.refunds.length) _load();
      },
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: line)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.number, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                    '${timeLabel(s.date)} · ${paymentLabels[s.payment] ?? s.payment}'
                    '${s.refundLabel != null ? ' · ${s.refundLabel}' : ''}${s.queued ? ' · ยังไม่ซิงค์' : ''}',
                    style: TextStyle(fontSize: 13, color: s.refundLabel != null ? danger : muted),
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

  @override
  Widget build(BuildContext context) {
    final queued = [
      for (final e in Outbox.instance.pending.reversed)
        if (e.kind == 'sale') localSale(e.payload),
    ];
    final list = sales == null ? null : [...queued, ...sales!];
    return SheetFrame(
      title: 'บิลวันนี้',
      body: error != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [ErrorLine('โหลดบิลจากระบบไม่ได้: $error'), for (final s in queued) _row(context, s)],
            )
          : list == null
          ? (queued.isEmpty ? const LoadingRows() : Column(children: [for (final s in queued) _row(context, s)]))
          : list.isEmpty
          ? const EmptyText('วันนี้ยังไม่มีบิล')
          : Column(children: [for (final s in list) _row(context, s)]),
    );
  }
}

/// What this phone prints for receipt [receiptNo], from the shop settings it
/// loaded: VAT rate (null = no VAT), receipt or abbreviated tax invoice, and
/// its machine number. Sent with the bill so the database records the same.
Map<String, dynamic> printedTax(String? receiptNo) {
  final h = me?.receipt;
  final rate = h != null && h.vatRegistered ? h.vatRate : null;
  final machine = h?.machineFor(receiptNo);
  final abb = rate != null && h!.taxInvoice && h.taxId != null && machine != null;
  return {'vat_rate': rate, 'doc_kind': abb ? 'abb_tax_invoice' : 'receipt', 'pos_no': abb ? machine : null};
}

/// A receipt for a bill kept on the phone, built from what will be sent.
Sale localSale(Map<String, dynamic> p) {
  final items = (p['items'] as List).cast<Map>();
  final subtotal = items.fold(0.0, (s, e) => s + lineTotal(n(e['unit_price']), n(e['quantity'])));
  final discount = n(p['discount']).clamp(0, subtotal).toDouble();
  final total = round2(subtotal - discount);
  final transfer = switch (p['pay']) {
    'transfer' => total,
    'mixed' => n(p['transfer']).clamp(0, total).toDouble(),
    _ => 0.0,
  };
  // What the phone printed (sent with the bill); older queued bills lack it.
  // Bills queued by an older app version say nothing: they printed a receipt.
  final tax = p.containsKey('doc_kind')
      ? p
      : {...printedTax(p['receipt_no'] as String?), 'doc_kind': 'receipt', 'pos_no': null};
  final rate = nOrNull(tax['vat_rate']);
  final vat = rate != null
      ? vatSplit(
          subtotal: subtotal,
          exemptSubtotal: items
              .where((e) => e['vat_exempt'] == true)
              .fold(0.0, (s, e) => s + lineTotal(n(e['unit_price']), n(e['quantity']))),
          discount: discount,
          total: total,
          rate: rate,
        )
      : null;
  return Sale.fromJson({
    'sale_id': 0,
    'sale_date': p['sold_at'],
    'receipt_no': p['receipt_no'],
    'payment_method': p['pay'],
    'subtotal': subtotal,
    'discount_amount': discount,
    'total_amount': total,
    'cash_amount': round2(total - transfer),
    'transfer_amount': transfer,
    'cash_received': p['cash_received'],
    'created_by_name': me?.displayName,
    '_queued': true,
    if (vat != null) ...{'vat_rate': rate, 'vat_base': vat.base, 'vat_amount': vat.vat, 'exempt_amount': vat.exempt},
    'doc_kind': tax['doc_kind'],
    'pos_no': tax['pos_no'],
    'sale_items': [
      for (final e in items)
        {
          'product_name': e['name'],
          'unit': e['unit'],
          'quantity': e['quantity'],
          'unit_price': e['unit_price'],
          'subtotal': lineTotal(n(e['unit_price']), n(e['quantity'])),
          'vat_exempt': e['vat_exempt'] == true,
        },
    ],
  });
}
