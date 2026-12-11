// Screen sizes: the cart beside the products on tablets, side tabs from
// 600px, and turning the screen. No network: products come from a stand-in
// store or the phone's cache, and bills go to the queue on the phone.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_app/api.dart';
import 'package:stock_app/main.dart';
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

final _products = [_product(1, 'น้ำ', 10, 50), _product(2, 'โค้ก', 17, 50)];

class _Store extends ProductStore {
  _Store() {
    products = _products.map(Product.fromJson).toList();
    loading = false;
  }
  @override
  Future<void> init() async {}
  @override
  Future<void> refresh() async {}
}

/// No internet: every connection fails the way it does with the phone offline.
class _NoNet extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _Offline();
}

class _Offline implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation i) => throw const SocketException('offline');
}

void _owner() {
  me = Profile.fromJson({
    'user_id': 'u1',
    'username': 'rene',
    'display_name': 'Rene',
    'role': 'owner',
    'store_id': 1,
    'store_name': 'ร้านทดสอบ',
    'can_void': true,
    'can_receive': true,
    'can_adjust': true,
    'can_edit_products': true,
    'can_view_history': true,
    'can_view_reports': true,
  });
}

void _screen(WidgetTester t, double w, double h) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> _sell(WidgetTester t, ProductStore store) async {
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: SellScreen(store: store)),
    ),
  );
  await t.pumpAndSettle();
}

/// The cart's discount box (hint "0").
Finder get _discount => find.widgetWithText(TextField, '0');

void main() {
  setUp(() {
    _owner();
    HttpOverrides.global = _NoNet();
  });

  testWidgets('tablet: a cleared cart starts a new bill (no old discount)', (t) async {
    SharedPreferences.setMockInitialValues({});
    _screen(t, 1024, 768);
    await _sell(t, _Store());

    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.enterText(_discount, '5');
    await t.pump();
    expect(find.text('บันทึกการขาย ฿5.00'), findsOneWidget);

    await t.tap(find.text('ล้าง'));
    await t.pump();
    await t.tap(find.text('น้ำ'));
    await t.pump();
    expect(find.text('บันทึกการขาย ฿10.00'), findsOneWidget);
  });

  testWidgets('tablet: products tapped while a bill saves stay for the next bill', (t) async {
    // Something already waiting to be sent: the new bill joins the queue.
    SharedPreferences.setMockInitialValues({
      'outbox_v1_u1': jsonEncode({
        'pending': [
          OutboxItem('shift_cash', {'client_id': 'x', 'shift_id': 'y', 'kind': 'in', 'amount': 1}).toJson(),
        ],
        'failed': [],
      }),
    });
    await Outbox.instance.open('u1');
    addTearDown(Outbox.instance.close);
    _screen(t, 1024, 768);
    final store = _Store();
    await _sell(t, store);

    await t.tap(find.text('น้ำ'));
    await t.pump();
    await t.tap(find.text('บันทึกการขาย ฿10.00'));
    await t.tap(find.text('โค้ก')); // the next customer, before the save finishes
    await t.pumpAndSettle();

    final sales = Outbox.instance.pending.where((e) => e.kind == 'sale').toList();
    expect(sales, hasLength(1));
    expect([for (final i in sales.single.payload['items'] as List) i['product_id']], [1]);
    expect(store.products.firstWhere((p) => p.id == 1).stock, 49);
    expect(store.products.firstWhere((p) => p.id == 2).stock, 50);

    // Receipt on top; behind it the cart holds only the coke.
    Navigator.of(t.element(find.byType(ReceiptScreen))).pop();
    await t.pumpAndSettle();
    expect(find.text('บันทึกการขาย ฿17.00'), findsOneWidget);
  });

  testWidgets('turning the phone keeps the selling screen and its cart', (t) async {
    SharedPreferences.setMockInitialValues({
      'stock_products_v1': jsonEncode(_products),
      'stock_cart_v1': jsonEncode([
        {'product_id': 1, 'quantity': 2},
      ]),
    });
    _screen(t, 360, 740);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Shell()));
    await t.pumpAndSettle();
    expect(find.text('ตะกร้า 2 ชิ้น'), findsOneWidget);
    final before = t.state(find.byType(SellScreen));

    _screen(t, 740, 360);
    await t.pumpAndSettle();
    expect(identical(t.state(find.byType(SellScreen)), before), isTrue);
    expect(find.text('ตะกร้า 2 ชิ้น'), findsOneWidget);

    // On its side with the keyboard up, the side tabs scroll instead of overflowing.
    t.view.viewInsets = const FakeViewPadding(bottom: 200);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await t.pumpWidget(const SizedBox()); // closes the queue and its timer
  });
}
