import 'package:flutter_test/flutter_test.dart';
import 'package:stock_app/models.dart';

Map<String, dynamic> bill({List<Map<String, dynamic>> refunds = const []}) => {
  'sale_id': 7,
  'sale_date': '2026-12-12T02:00:00Z',
  'payment_method': 'cash',
  'subtotal': 124,
  'discount_amount': 24,
  'total_amount': 100,
  'refunded_amount': refunds.fold<double>(0, (s, r) => s + (r['amount'] as num)),
  'refunds': refunds,
  'sale_items': [
    {'sale_item_id': 1, 'product_name': 'น้ำ', 'unit': 'item', 'quantity': 4, 'unit_price': 10, 'subtotal': 40},
    {'sale_item_id': 2, 'product_name': 'ข้าว', 'unit': 'kg', 'quantity': 2, 'unit_price': 42, 'subtotal': 84},
  ],
};

void main() {
  test('a bill with no refunds can be given back whole', () {
    final s = Sale.fromJson(bill());
    expect(s.refundLabel, isNull);
    expect(s.refundable(s.items.first), 4);
    expect(s.kept, 100);
  });

  test('part refund: what is left and the label', () {
    final s = Sale.fromJson(
      bill(
        refunds: [
          {
            'refund_id': 1,
            'refunded_at': '2026-12-12T03:00:00Z',
            'amount': 8.06,
            'items': [
              {'sale_item_id': 1, 'quantity': 1},
            ],
          },
        ],
      ),
    );
    expect(s.refundable(s.items.first), 3);
    expect(s.partlyRefunded, isTrue);
    expect(s.refundLabel, 'คืนเงินบางส่วน');
    expect(s.kept, closeTo(91.94, 0.001));
  });

  test('every line given back = fully refunded', () {
    final s = Sale.fromJson(
      bill(
        refunds: [
          {
            'refund_id': 1,
            'refunded_at': '2026-12-12T03:00:00Z',
            'amount': 100,
            'items': [
              {'sale_item_id': 1, 'quantity': 4},
              {'sale_item_id': 2, 'quantity': 2},
            ],
          },
        ],
      ),
    );
    expect(s.fullyRefunded, isTrue);
    expect(s.refundLabel, 'คืนเงินแล้ว');
  });

  test('products from before v9 keep their photo on the sell screen', () {
    final p = Product.fromJson({'product_id': 1, 'name': 'x', 'price': 1, 'image_url': 'https://e/x.jpg'});
    expect(p.showsImage, isTrue);
    final q = Product.fromJson({'product_id': 2, 'name': 'y', 'price': 1, 'track_stock': false, 'stock_quantity': 0});
    expect(q.isOut, isFalse);
    expect(q.sellable, double.infinity);
  });
}
