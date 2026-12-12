import 'package:flutter_test/flutter_test.dart';
import 'package:stock_app/api.dart';
import 'package:stock_app/models.dart';

Product _p(int id, String name, {String? barcode, String? sku}) => Product.fromJson({
  'product_id': id,
  'name': name,
  'category': 'x',
  'unit': 'item',
  'price': 10,
  'cost_price': 5,
  'stock_quantity': 3,
  'low_stock_at': 1,
  'is_active': true,
  'barcode': barcode,
  'sku': sku,
});

void main() {
  test('a scanned or typed code finds its product by barcode, then by SKU', () {
    final store = ProductStore()
      ..products = [
        _p(1, 'น้ำ', barcode: '8851952350017', sku: 'W1'),
        _p(2, 'โค้ก', sku: '8851952350017x'),
        _p(3, 'ป้ายร้าน', sku: 'ab-12'),
      ];
    expect(store.byCode('8851952350017')!.id, 1);
    expect(store.byCode(' 8851952350017 ')!.id, 1); // scanners may add spaces
    expect(store.byCode('AB-12')!.id, 3); // SKU, any case
    expect(store.byCode('w1')!.id, 1);
    expect(store.byCode('885195235'), isNull); // part of a code is not a match
    expect(store.byCode(''), isNull);
  });
}
