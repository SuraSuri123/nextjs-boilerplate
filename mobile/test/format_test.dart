import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:stock_app/format.dart';
import 'package:stock_app/models.dart';
import 'package:stock_app/screens/image_pick.dart';

void main() {
  test('money and quantities read like the website', () {
    expect(baht(1234.5), '฿1,234.50');
    expect(baht(0), '฿0.00');
    expect(baht(-2), '-฿2.00');
    expect(baht(1000000), '฿1,000,000.00');
    expect(qty(1.25), '1.25');
    expect(qty(1.2), '1.2');
    expect(qty(48), '48');
    expect(qty(12345.678), '12,345.678');
    expect(qty(0.1 + 0.2), '0.3');
  });

  test('line totals round like the database', () {
    expect(lineTotal(38, 1.25), 47.5);
    expect(lineTotal(19.99, 3), 59.97);
    expect(lineTotal(163.70, 2.25), 368.33); // 368.325 rounds up, like PostgreSQL
    expect(lineTotal(0.1, 0.005), 0.0);
    expect(lineTotal(33.33, 0.333), 11.1);
  });

  test('Thai dates', () {
    expect(addDays('2026-12-31', 1), '2027-01-01');
    expect(addDays('2026-03-01', -1), '2026-02-28');
    expect(addMonths('2026-01', -1), '2025-12');
    expect(addMonths('2026-12', 1), '2027-01');
    expect(monthEnd('2028-02'), '2028-02-29');
    expect(monthLabel('2026-12'), 'ธันวาคม 2569');
    expect(dayLabel('2026-12-10'), 'พฤ. 10 ธ.ค.');
    expect(timeLabel('2026-12-10T23:05:00+00:00'), '06:05');
    expect(dateTimeLabel('2026-12-10T23:05:00Z'), '11 ธ.ค. 06:05');
  });

  test('typed numbers', () {
    expect(parseNum(''), isNull);
    expect(parseNum(' 1,250.5 '), 1250.5);
    expect(parseNum('abc'), isNull);
  });

  test('database numbers arrive as numbers or strings', () {
    final p = Product.fromJson({
      'product_id': 3,
      'name': 'ข้าว',
      'category': 'ของแห้ง',
      'unit': 'kg',
      'price': '38.00',
      'cost_price': 30,
      'stock_quantity': '2.500',
      'low_stock_at': 5,
      'is_active': true,
    });
    expect(p.stock, 2.5);
    expect(p.isLow, isTrue);
    expect(p.isOut, isFalse);
    expect(p.unitText, 'กก.');
  });

  testWidgets('photos become small JPEGs on white', (tester) async {
    final png = img.Image(width: 1200, height: 900, numChannels: 4); // fully transparent
    final out = (await tester.runAsync(() => toJpeg(img.encodePng(png))))!;
    expect(out[0], 0xFF);
    expect(out[1], 0xD8);
    final back = img.decodeJpg(out)!;
    expect(back.width, 480);
    expect(back.height, 360);
    expect(back.getPixel(10, 10).r, greaterThan(240)); // white, not black
  });

  test('a bill reads as a receipt: number, split payment, change', () {
    final s = Sale.fromJson({
      'sale_id': 9,
      'sale_date': '2026-12-11T06:39:00+00:00',
      'receipt_no': 'K7Q2-000012',
      'payment_method': 'mixed',
      'subtotal': '130.00',
      'discount_amount': 2,
      'total_amount': '128.00',
      'cash_amount': 78,
      'transfer_amount': '50.00',
      'cash_received': 100,
      'sale_items': [
        {
          'sale_item_id': 1,
          'product_name': 'ข้าวสาร',
          'unit': 'kg',
          'quantity': '1.5',
          'unit_price': 42,
          'subtotal': 63,
        },
      ],
    });
    expect(s.number, 'K7Q2-000012');
    expect(s.cash + s.transfer, s.total);
    expect(s.change, 22);
    expect(s.items.single.unitPrice, 42);
    expect(Sale.fromJson({'sale_id': 3, 'sale_date': '2026-12-11T06:39:00Z'}).number, '#3');
  });
}
