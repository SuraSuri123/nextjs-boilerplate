import 'package:flutter_test/flutter_test.dart';
import 'package:stock_app/api.dart';
import 'package:stock_app/models.dart';
import 'package:stock_app/screens/scan.dart';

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

  group('camera reads', () {
    final t0 = DateTime(2026, 12, 12, 10);
    DateTime at(int ms) => t0.add(Duration(milliseconds: ms));
    const ean = '8851952350017', qr = 'PROMO-2026-XYZ';

    test('one item held still counts once; again after it was out of sight', () {
      final f = ScanFilter();
      expect(f.pick([ean], at(0))?.code, ean);
      for (var ms = 400; ms <= 4000; ms += 400) {
        expect(f.pick([ean], at(ms)), isNull);
      }
      expect(f.pick([ean], at(6000))?.code, ean); // moved away for 2 s, scanned again
    });

    test('a promotion QR beside the EAN does not add the item over and over', () {
      final f = ScanFilter();
      var added = 0;
      for (var k = 0; k < 10; k++) {
        final r = f.pick(k.isOdd ? [qr, ean] : [ean], at(k * 400));
        if (r?.code != null) added++;
      }
      expect(added, 1);
    });

    test('two codes in view at first: nothing counted until one is aimed at', () {
      final f = ScanFilter();
      expect(f.pick([qr, ean], at(0))?.many, isTrue);
      expect(f.pick([ean], at(400))?.code, ean);
    });

    test('text that cannot be a product barcode is ignored', () {
      final f = ScanFilter();
      expect(f.pick(['https://shop.example/promo?id=1'], at(0)), isNull);
      expect(f.pick([null, '  '], at(0)), isNull);
      expect(f.pick([' $ean '], at(0))?.code, ean);
    });
  });
}
