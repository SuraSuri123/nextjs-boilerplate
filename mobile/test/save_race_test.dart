// Saving a bill while the cashier keeps going: taps, closing the cart,
// turning the screen. One customer must give exactly one bill, counted
// once in stock and in the shift. The network here answers nothing for 3
// seconds and then fails, so every bill ends up in the queue on the phone.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_app/api.dart';
import 'package:stock_app/models.dart';
import 'package:stock_app/outbox.dart';
import 'package:stock_app/screens/receipt.dart';
import 'package:stock_app/screens/sell.dart';
import 'package:stock_app/ui.dart';

Map<String, dynamic> _product(int id, String name, double price, double stock) => {
  'product_id': id,
  'name': name,
  'category': 'เครื่องดื่ม',
  'unit': 'piece',
  'price': price,
  'cost_price': price * 0.7,
  'stock_quantity': stock,
  'low_stock_at': 1,
  'is_active': true,
};

class _Store extends ProductStore {
  _Store() {
    products = [_product(1, 'น้ำ', 10, 50), _product(2, 'โค้ก', 17, 50)].map(Product.fromJson).toList();
    loading = false;
  }
  @override
  Future<void> init() async {}
  @override
  Future<void> refresh() async {}
  double stockOf(int id) => products.firstWhere((p) => p.id == id).stock;
}

class _SlowNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _Slow();
}

class _Slow implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #openUrl) {
      return Future<HttpClientRequest>.delayed(const Duration(seconds: 3), () => throw const SocketException('slow'));
    }
    return null;
  }
}

void _screen(WidgetTester t, double w, double h) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<_Store> _start(WidgetTester t, double w, double h, {Map<String, Object> saved = const {}}) async {
  SharedPreferences.setMockInitialValues(saved);
  await Outbox.instance.open('u1');
  addTearDown(Outbox.instance.close);
  _screen(t, w, h);
  final store = _Store();
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: SellScreen(store: store)),
    ),
  );
  await t.pumpAndSettle();
  return store;
}

Future<void> _wait(WidgetTester t, int ms) async {
  for (var k = 0; k < ms ~/ 100; k++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

List<OutboxItem> get _sales => Outbox.instance.pending.where((e) => e.kind == 'sale').toList();

List<Object?> _items(OutboxItem s) => [
  for (final i in s.payload['items'] as List) [i['product_id'], i['quantity']],
];

/// The save finishes, the receipt shows; back to selling.
Future<void> _finish(WidgetTester t) async {
  await _wait(t, 6000);
  await t.pumpAndSettle();
  expect(find.byType(ReceiptScreen), findsOneWidget);
  Navigator.of(t.element(find.byType(ReceiptScreen))).pop();
  await t.pumpAndSettle();
}

void main() {
  setUp(() {
    me = Profile.fromJson({
      'user_id': 'u1',
      'username': 'rene',
      'display_name': 'Rene',
      'role': 'owner',
      'store_id': 1,
      'store_name': 'ร้าน',
      'can_view_reports': true,
    });
    HttpOverrides.global = _SlowNet();
  });

  testWidgets('tablet: products cannot be added while a bill saves', (t) async {
    final store = await _start(t, 1024, 768);
    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.tap(find.text('บันทึกการขาย ฿10.00'));
    await _wait(t, 500);
    expect(find.text('กำลังบันทึก…'), findsOneWidget);
    await t.tap(find.text('โค้ก'));
    await t.pump();
    expect(find.text('กำลังบันทึกบิล รอสักครู่'), findsOneWidget);
    await _finish(t);

    expect(_sales, hasLength(1));
    expect(_items(_sales.single), [
      [1, 1.0],
    ]);
    expect(store.stockOf(1), 49);
    expect(store.stockOf(2), 50);
    expect(find.text('แตะสินค้าทางซ้ายเพื่อใส่ตะกร้า'), findsOneWidget);
  });

  testWidgets('phone: the cart cannot be closed or changed while a bill saves', (t) async {
    final store = await _start(t, 360, 740);
    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.tap(find.text('ตะกร้า 2 ชิ้น'));
    await t.pumpAndSettle();
    await t.tap(find.text('บันทึกการขาย ฿20.00'));
    await _wait(t, 500);
    await t.tap(find.byTooltip('เพิ่ม'));
    await t.tap(find.text('ปิด'));
    await _wait(t, 500);
    expect(find.text('กำลังบันทึก…'), findsOneWidget, reason: 'sheet still open, still saving');
    await _finish(t);

    expect(_sales, hasLength(1));
    expect(_items(_sales.single), [
      [1, 2.0],
    ]);
    expect(store.stockOf(1), 48);
    expect(find.textContaining('ตะกร้า'), findsNothing, reason: 'cart empty after the sale');
  });

  testWidgets('tablet turned to portrait while saving: the cart shows the same bill saving', (t) async {
    await _start(t, 1024, 768);
    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.tap(find.text('บันทึกการขาย ฿10.00'));
    await _wait(t, 500);
    _screen(t, 768, 1024);
    await _wait(t, 300);
    await t.tap(find.text('ตะกร้า 1 ชิ้น'));
    await _wait(t, 500);
    expect(find.text('กำลังบันทึก…'), findsOneWidget);
    await t.tap(find.text('กำลังบันทึก…')); // disabled: nothing happens
    await _finish(t);
    expect(_sales, hasLength(1));
    expect(find.text('ตะกร้า 1 ชิ้น'), findsNothing);
  });

  testWidgets('tablet turned and back while saving: one bill', (t) async {
    await _start(t, 1024, 768);
    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.tap(find.text('บันทึกการขาย ฿10.00'));
    await _wait(t, 500);
    _screen(t, 768, 1024);
    await _wait(t, 300);
    _screen(t, 1024, 768);
    await _wait(t, 300);
    expect(find.text('บันทึกการขาย ฿10.00'), findsNothing);
    expect(find.text('กำลังบันทึก…'), findsOneWidget);
    await _finish(t);
    expect(_sales, hasLength(1));
  });

  testWidgets('each customer gets a new bill id and receipt number', (t) async {
    await _start(t, 1024, 768);
    for (final total in ['฿10.00', '฿10.00']) {
      await t.tap(find.text('น้ำ'));
      await t.pump();
      await t.tap(find.text('บันทึกการขาย $total'));
      await _finish(t);
    }
    expect(_sales, hasLength(2));
    expect(_sales[0].payload['client_id'], isNot(_sales[1].payload['client_id']));
    expect(_sales[0].payload['receipt_no'], isNot(_sales[1].payload['receipt_no']));
  });

  testWidgets('a cart saved with its bill id keeps that id after the app restarts', (t) async {
    await _start(
      t,
      1024,
      768,
      saved: {
        'stock_cart_v1': jsonEncode({
          'bill_id': '11111111-2222-4333-8444-555555555555',
          'receipt_no': 'AB12-000009',
          'lines': [
            {'product_id': 1, 'quantity': 1},
          ],
        }),
      },
    );
    await t.tap(find.text('บันทึกการขาย ฿10.00'));
    await _finish(t);
    expect(_sales.single.payload['client_id'], '11111111-2222-4333-8444-555555555555');
    expect(_sales.single.payload['receipt_no'], 'AB12-000009');
  });

  testWidgets('long press on a product does nothing while a bill saves', (t) async {
    await _start(t, 1024, 768);
    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.tap(find.text('บันทึกการขาย ฿10.00'));
    await _wait(t, 500);
    await t.longPress(find.text('โค้ก'));
    await t.pump();
    expect(find.text('กำลังบันทึกบิล รอสักครู่'), findsOneWidget);
    await _finish(t);
    expect(_sales, hasLength(1));
  });
}
