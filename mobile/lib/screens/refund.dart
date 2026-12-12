// Refund (คืนเงิน): the customer brings back some or all of a bill. Pick the
// lines and how many, how the money goes back, then save. Needs the
// internet: the database checks what may still be given back.

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../outbox.dart';
import '../shift.dart';
import '../ui.dart';

/// Opens the refund sheet for [sale]. Returns the bill with its new refund,
/// or null when nothing was given back.
Future<Sale?> openRefund(BuildContext context, Sale sale) async {
  if (sale.queued) {
    toast(context, 'บิลนี้ยังไม่ได้ส่งเข้าระบบ รอต่อเน็ตแล้วค่อยคืนเงิน', error: true);
    return null;
  }
  if (!Outbox.instance.online) {
    toast(context, 'คืนเงินต้องต่ออินเทอร์เน็ต', error: true);
    return null;
  }
  final r = await openSheet<Sale>(context, (_) => RefundSheet(sale: sale));
  if (r != null && context.mounted) toast(context, 'คืนเงินแล้ว');
  return r;
}

class RefundSheet extends StatefulWidget {
  final Sale sale;
  const RefundSheet({super.key, required this.sale});
  @override
  State<RefundSheet> createState() => _RefundSheetState();
}

class _RefundSheetState extends State<RefundSheet> {
  Sale get s => widget.sale;

  /// Quantity to give back, by sale_item_id.
  final pick = <int, double>{};
  late String pay = s.payment == 'transfer' ? 'transfer' : 'cash';
  final reason = TextEditingController();
  final kg = <int, TextEditingController>{};

  /// Same bill sent twice (a retry) is refunded once.
  final clientId = newClientId();
  bool busy = false;
  String? error;

  List<SaleItem> get lines => [for (final it in s.items) if (s.refundable(it) > 0) it];

  @override
  void dispose() {
    reason.dispose();
    for (final c in kg.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool get all => lines.every((it) => (pick[it.id] ?? 0) >= s.refundable(it));

  /// What goes back: each line's share of what the customer really paid
  /// (after the bill discount); everything left = exactly what is left.
  double get amount {
    if (all) return round2(s.kept);
    var t = 0.0;
    for (final it in lines) {
      final q = pick[it.id] ?? 0;
      if (q <= 0 || it.quantity <= 0 || s.subtotal <= 0) continue;
      t += round2(it.subtotal * s.total / s.subtotal * q / it.quantity);
    }
    return round2(t);
  }

  void set(SaleItem it, double q) {
    final max = s.refundable(it);
    setState(() {
      final v = q.clamp(0, max).toDouble();
      if (v <= 0) {
        pick.remove(it.id);
      } else {
        pick[it.id] = v;
      }
      error = null;
    });
  }

  void pickAll() {
    setState(() {
      for (final it in lines) {
        pick[it.id] = s.refundable(it);
        kg[it.id]?.text = qty(s.refundable(it)).replaceAll(',', '');
      }
    });
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      // A shift opened offline must reach the database first, so the cash
      // refund comes out of this phone's drawer.
      await Outbox.instance.send();
      final r = await refundSale(
        saleId: s.id,
        items: all ? null : Map.of(pick),
        pay: pay,
        reason: reason.text.trim().isEmpty ? null : reason.text.trim(),
        clientId: clientId,
        shiftId: ShiftStore.instance.id,
      );
      final mine = r.refunds.isEmpty ? null : r.refunds.reduce((a, b) => a.id > b.id ? a : b);
      if (mine != null) await ShiftStore.instance.addRefund(mine.cash);
      if (mounted) Navigator.pop(context, r);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = errorText(e);
        });
      }
    }
  }

  Widget _line(SaleItem it) {
    final left = s.refundable(it);
    final done = s.refundedQty(it.id);
    final q = pick[it.id] ?? 0;
    final isKg = it.unit == 'kg';
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(it.productName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                Text(
                  'ซื้อ ${qty(it.quantity)} ${unitLabel(it.unit)} · ${baht(it.subtotal)}'
                  '${done > 0 ? ' · คืนแล้ว ${qty(done)}' : ''}',
                  style: const TextStyle(fontSize: 13, color: muted, fontFeatures: tabular),
                ),
              ],
            ),
          ),
          if (isKg)
            SizedBox(
              width: 96,
              child: NumField(
                kg.putIfAbsent(it.id, TextEditingController.new),
                hint: 'กก.',
                align: TextAlign.end,
                onChanged: (v) => set(it, parseNum(v) ?? 0),
              ),
            )
          else ...[
            _step('−', q > 0 ? () => set(it, q - 1) : null),
            SizedBox(
              width: 44,
              child: Text(
                qty(q),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  fontFeatures: tabular,
                  color: q > 0 ? danger : faint,
                ),
              ),
            ),
            _step('+', q < left ? () => set(it, q + 1) : null),
          ],
        ],
      ),
    );
  }

  Widget _step(String t, VoidCallback? on) => SizedBox(
    width: 44,
    height: 44,
    child: OutlinedButton(
      onPressed: on,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        side: BorderSide(color: on == null ? line : ink),
      ),
      child: Glyph(t, size: 22, color: on == null ? line : ink),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final a = amount;
    final any = pick.values.any((v) => v > 0);
    return SheetFrame(
      title: 'คืนเงิน ${s.number}',
      footer: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: danger,
          disabledBackgroundColor: danger.withValues(alpha: 0.35),
        ),
        onPressed: busy || !any ? null : save,
        child: Text(
          busy
              ? 'กำลังบันทึก…'
              : any
              ? 'คืนเงิน ${baht(a)} (${pay == 'cash' ? 'เงินสด' : 'โอนคืน'})'
              : 'เลือกสินค้าที่ลูกค้าคืน',
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${dateTimeLabel(s.date)} · จ่าย ${baht(s.total)}'
            '${s.refunded > 0 ? ' · คืนไปแล้ว ${baht(s.refunded)}' : ''}',
            style: const TextStyle(color: muted, fontSize: 14, fontFeatures: tabular),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(
                child: Text('สินค้าที่คืน', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              TextButton(onPressed: all ? null : pickAll, child: const Text('คืนทั้งหมด')),
            ],
          ),
          const Divider(),
          for (final it in lines) _line(it),
          const SizedBox(height: 14),
          const Text('คืนเงินเป็น', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          ChoiceGrid<String>(
            items: const [('cash', 'เงินสด'), ('transfer', 'โอนคืน')],
            selected: pay,
            color: danger,
            onTap: (v) => setState(() => pay = v),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: reason,
            maxLength: 200,
            decoration: const InputDecoration(hintText: 'เหตุผล เช่น ของเสีย หมดอายุ (ไม่บังคับ)', counterText: ''),
          ),
          const SizedBox(height: 6),
          const Text(
            'สินค้าที่คืนจะกลับเข้าสต็อก ยอดขายวันนี้จะหักยอดคืนเงินให้เอง',
            style: TextStyle(fontSize: 13, color: muted),
          ),
          if (error != null) ...[const SizedBox(height: 8), ErrorLine(error!)],
        ],
      ),
    );
  }
}
