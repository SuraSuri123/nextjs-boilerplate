import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:stock_app/bills.dart';
import 'package:stock_app/api.dart';
import 'package:stock_app/models.dart';
import 'package:stock_app/screens/receipt.dart';

void _profile({bool vat = true, bool taxInvoice = false}) {
  me = Profile.fromJson({
    'user_id': 'u1',
    'username': 'rene',
    'display_name': 'Rene',
    'role': 'owner',
    'store_id': 1,
    'store_name': 'ร้านทดสอบ',
    'receipt': {
      'name': 'ร้านทดสอบ',
      'vat_registered': vat,
      'vat_rate': 7,
      'tax_id': '0105555123450',
      'branch_no': '00000',
      'tax_invoice': taxInvoice,
      'machines': {'V1': 'E0123456789'},
    },
  });
}

Map<String, dynamic> _bill() => {
  'items': [
    {'product_id': 1, 'quantity': 1, 'unit_price': 107, 'name': 'สบู่', 'unit': 'item', 'vat_exempt': false},
    {'product_id': 2, 'quantity': 1, 'unit_price': 50, 'name': 'ไข่', 'unit': 'item', 'vat_exempt': true},
  ],
  'pay': 'cash',
  'discount': 15.70,
  'receipt_no': 'V1-000002',
  'sold_at': '2026-12-11T03:00:00Z',
};

/// A bill as the phone sends it: with what it printed.
Map<String, dynamic> _printed([String receiptNo = 'V1-000002']) => {
  ..._bill(),
  'receipt_no': receiptNo,
  ...printedTax(receiptNo),
};

void main() {
  test('VAT split matches the database (supabase/tests/50_vat.sql)', () {
    final v = vatSplit(subtotal: 157, exemptSubtotal: 50, discount: 15.70, total: 141.30, rate: 7);
    expect(v.exempt, 45.00);
    expect(v.vat, 6.30);
    expect(v.base, 90.00);
    final w = vatSplit(subtotal: 214, exemptSubtotal: 0, discount: 0, total: 214, rate: 7);
    expect(w.vat, 14.00);
    expect(w.base, 200.00);
  });

  test('a bill kept offline gets the same VAT split', () {
    _profile();
    final s = localSale(_bill());
    expect(s.total, 141.30);
    expect(s.vatRate, 7);
    expect(s.vatAmount, 6.30);
    expect(s.exemptAmount, 45.00);
    expect(s.docKind, 'receipt');
    expect(s.items.where((e) => e.vatExempt).length, 1);
  });

  test('no VAT for a shop that is not VAT registered', () {
    _profile(vat: false);
    final s = localSale(_bill());
    expect(s.vatRate, isNull);
    expect(s.vatAmount, 0);
  });

  test('the bill says what the phone printed', () {
    _profile(taxInvoice: true);
    expect(printedTax('V1-000001'), {'vat_rate': 7.0, 'doc_kind': 'abb_tax_invoice', 'pos_no': 'E0123456789'});
    expect(printedTax('ZZ-000001'), {'vat_rate': 7.0, 'doc_kind': 'receipt', 'pos_no': null});
    _profile(vat: false);
    expect(printedTax('V1-000001'), {'vat_rate': null, 'doc_kind': 'receipt', 'pos_no': null});
  });

  test('a queued bill shows what was printed even after settings change', () {
    _profile(taxInvoice: true);
    final bill = {..._bill(), ...printedTax('V1-000002')};
    _profile(vat: false); // settings reloaded later
    final s = localSale(bill);
    expect(s.docKind, 'abb_tax_invoice');
    expect(s.vatAmount, 6.30);
  });

  test('tax invoice mode only on a device with a machine number', () {
    _profile(taxInvoice: true);
    expect(localSale(_printed()).docKind, 'abb_tax_invoice');
    expect(localSale(_printed()).posNo, 'E0123456789');
    expect(localSale(_printed('ZZ-000001')).docKind, 'receipt');
    // queued by an older app version: it printed a receipt
    expect(localSale(_bill()).docKind, 'receipt');
  });

  testWidgets('abbreviated tax invoice shows the tax lines', (t) async {
    _profile(taxInvoice: true);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 300,
              child: ReceiptView(sale: localSale(_printed()), header: me!.receipt),
            ),
          ),
        ),
      ),
    );
    expect(find.text('ใบกำกับภาษีอย่างย่อ'), findsOneWidget);
    expect(find.text('POS# E0123456789'), findsOneWidget);
    expect(find.text('เลขประจำตัวผู้เสียภาษี 0105555123450'), findsOneWidget);
    expect(find.text('ไข่ (ยกเว้น VAT)'), findsOneWidget);
    expect(find.text('VAT 7%'), findsOneWidget);
    expect(find.text('ราคารวมภาษีมูลค่าเพิ่มแล้ว'), findsOneWidget);
  });

  testWidgets('a plain receipt does not show the VAT amount', (t) async {
    _profile();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 300,
              child: ReceiptView(sale: localSale(_printed()), header: me!.receipt),
            ),
          ),
        ),
      ),
    );
    expect(find.text('ใบเสร็จรับเงิน'), findsOneWidget);
    expect(find.text('VAT 7%'), findsNothing);
    expect(find.text('ราคารวมภาษีมูลค่าเพิ่มแล้ว'), findsOneWidget);
  });
}
