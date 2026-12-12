import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models.dart';
import '../outbox.dart';
import '../shift.dart';
import '../ui.dart';

/// Open a shift with the float, put cash in or take it out, close it with
/// the cash counted. Works without internet.
class ShiftSheet extends StatefulWidget {
  const ShiftSheet({super.key});
  @override
  State<ShiftSheet> createState() => _ShiftSheetState();
}

enum _Step { view, cashIn, cashOut, close }

class _ShiftSheetState extends State<ShiftSheet> {
  final amount = TextEditingController();
  final note = TextEditingController();
  _Step step = _Step.view;
  bool busy = false;
  Map<String, dynamic>? result;

  ShiftStore get shift => ShiftStore.instance;

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  void _go(_Step s) => setState(() {
    step = s;
    amount.clear();
    note.clear();
  });

  Future<void> _run(Future<void> Function() f) async {
    setState(() => busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _row(String l, String v, {TextStyle? style}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: DefaultTextStyle.merge(
      style: (style ?? const TextStyle(fontSize: 15)).copyWith(fontFeatures: tabular),
      child: Row(children: [Text(l), const Spacer(), Text(v)]),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (result != null) return _result(result!);
    if (!shift.isOpen) return _openForm();
    return switch (step) {
      _Step.view => _view(),
      _Step.cashIn || _Step.cashOut => _cashForm(step == _Step.cashIn ? 'in' : 'out'),
      _Step.close => _closeForm(),
    };
  }

  Widget _openForm() {
    final v = parseNum(amount.text);
    return SheetFrame(
      title: 'เปิดกะ',
      footer: FilledButton(
        onPressed: busy || v == null || v < 0
            ? null
            : () => _run(() async {
                await shift.start(round2(v));
                if (mounted) Navigator.pop(context);
              }),
        child: const Text('เปิดกะ'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('ใส่เงินทอนที่มีในลิ้นชักตอนเริ่ม', style: TextStyle(color: muted)),
          const SizedBox(height: 10),
          NumField(
            amount,
            hint: 'เงินทอนตั้งต้น (บาท)',
            autofocus: true,
            fontSize: 22,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }

  Widget _view() {
    final c = shift.current!;
    return SheetFrame(
      title: 'กะของเครื่องนี้',
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(onPressed: () => _go(_Step.cashIn), child: const Text('เงินเข้า')),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(onPressed: () => _go(_Step.cashOut), child: const Text('เงินออก')),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(onPressed: () => _go(_Step.close), child: const Text('ปิดกะ')),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row('เปิดเมื่อ', dateTimeLabel(c['opened_at'] as String)),
          _row('เงินทอนตั้งต้น', baht(n(c['opening_cash']))),
          _row('ขาย (${i(c['bills'])} บิล) เงินสด', baht(n(c['cash_sales']))),
          _row('ขาย โอน/สแกน', baht(n(c['transfer_sales'])), style: const TextStyle(fontSize: 15, color: muted)),
          _row('เงินเข้า', baht(n(c['cash_in']))),
          _row('เงินออก', n(c['cash_out']) > 0 ? '-${baht(n(c['cash_out']))}' : baht(0)),
          const Divider(color: ink, thickness: 2, height: 18),
          _row(
            'ควรมีในลิ้นชัก',
            baht(shift.expectedCash),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'นับจากบิลที่ขายในเครื่องนี้ บิลที่คืนเงินจากเครื่องอื่นจะปรับตอนปิดกะ',
            style: TextStyle(fontSize: 13, color: muted),
          ),
        ],
      ),
    );
  }

  Widget _cashForm(String kind) {
    final v = parseNum(amount.text);
    return SheetFrame(
      title: kind == 'in' ? 'เงินเข้าลิ้นชัก' : 'เงินออกจากลิ้นชัก',
      footer: FilledButton(
        onPressed: busy || v == null || v <= 0
            ? null
            : () => _run(() async {
                await shift.cash(kind, round2(v), note.text.trim().isEmpty ? null : note.text.trim());
                _go(_Step.view);
              }),
        child: const Text('บันทึก'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NumField(amount, hint: 'จำนวนเงิน (บาท)', autofocus: true, fontSize: 22, onChanged: (_) => setState(() {})),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            maxLength: 200,
            decoration: InputDecoration(hintText: kind == 'in' ? 'เช่น แลกเหรียญ' : 'เช่น จ่ายค่าน้ำแข็ง'),
          ),
          TextButton(
            onPressed: () => _go(_Step.view),
            child: const Text('กลับ', style: TextStyle(color: muted)),
          ),
        ],
      ),
    );
  }

  Widget _closeForm() {
    final v = parseNum(amount.text);
    return SheetFrame(
      title: 'ปิดกะ',
      footer: FilledButton(
        onPressed: busy || v == null || v < 0
            ? null
            : () => _run(() async {
                final r = await shift.finish(round2(v), note.text.trim().isEmpty ? null : note.text.trim());
                if (mounted) setState(() => result = r);
              }),
        child: Text(busy ? 'กำลังปิดกะ…' : 'ปิดกะ'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('นับเงินสดทั้งหมดในลิ้นชัก แล้วใส่ยอดที่นับได้', style: TextStyle(color: muted)),
          const SizedBox(height: 10),
          NumField(
            amount,
            hint: 'เงินที่นับได้ (บาท)',
            autofocus: true,
            fontSize: 22,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            maxLength: 200,
            decoration: const InputDecoration(hintText: 'หมายเหตุ (ถ้ามี)'),
          ),
          TextButton(
            onPressed: () => _go(_Step.view),
            child: const Text('กลับ', style: TextStyle(color: muted)),
          ),
        ],
      ),
    );
  }

  Widget _result(Map<String, dynamic> r) {
    final diff = n(r['difference']);
    return SheetFrame(
      title: 'ปิดกะแล้ว',
      footer: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('เสร็จ')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row('เงินทอนตั้งต้น', baht(n(r['opening_cash']))),
          _row('ขายเงินสด', baht(n(r['cash_sales']))),
          _row('เงินเข้า / ออก', '${baht(n(r['cash_in']))} / -${baht(n(r['cash_out']))}'),
          _row('ควรมี', baht(n(r['expected_cash']))),
          _row('นับได้', baht(n(r['counted_cash']))),
          const Divider(color: ink, thickness: 2, height: 18),
          _row(
            diff == 0 ? 'ตรงพอดี' : (diff > 0 ? 'เงินเกิน' : 'เงินขาด'),
            baht(diff.abs()),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: diff == 0 ? brand : (diff > 0 ? warn : danger),
            ),
          ),
          if (r['local'] == true) ...[
            const SizedBox(height: 8),
            const Text(
              'ยังไม่มีเน็ต ตัวเลขนี้นับจากเครื่องนี้ จะส่งเข้าระบบเมื่อต่อเน็ตได้',
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Work the database refused (e.g. the account was switched off). Shown so
/// it can be sent again or dropped after telling the owner.
class FailedSheet extends StatefulWidget {
  const FailedSheet({super.key});
  @override
  State<FailedSheet> createState() => _FailedSheetState();
}

class _FailedSheetState extends State<FailedSheet> {
  static const _labels = {'sale': 'บิล', 'shift_open': 'เปิดกะ', 'shift_cash': 'เงินเข้า/ออก', 'shift_close': 'ปิดกะ'};

  @override
  Widget build(BuildContext context) {
    final ob = Outbox.instance;
    return SheetFrame(
      title: 'ส่งเข้าระบบไม่ได้',
      body: ob.failed.isEmpty
          ? const EmptyText('ไม่มีรายการ')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final e in List.of(ob.failed))
                  Container(
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: line)),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_labels[e.kind] ?? e.kind} ${e.payload['receipt_no'] ?? ''} · ${dateTimeLabel(e.at)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(e.error ?? '', style: const TextStyle(color: danger, fontSize: 14)),
                        Row(
                          children: [
                            TextButton(
                              onPressed: () async {
                                await ob.retryFailed(e);
                                if (mounted) setState(() {});
                              },
                              child: const Text('ส่งอีกครั้ง'),
                            ),
                            TextButton(
                              onPressed: () async {
                                if (!await confirm(context, 'ลบรายการนี้ออกจากเครื่อง?', ok: 'ลบ', destructive: true)) {
                                  return;
                                }
                                await ob.dropFailed(e);
                                if (mounted) setState(() {});
                              },
                              child: const Text('ลบ', style: TextStyle(color: danger)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
