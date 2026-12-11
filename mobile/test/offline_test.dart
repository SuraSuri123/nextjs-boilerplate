import 'package:flutter_test/flutter_test.dart';
import 'package:stock_app/screens/receipt.dart';

void main() {
  test('a bill kept on the phone adds up like the database', () {
    final s = localSale({
      'receipt_no': 'AB12-000007',
      'sold_at': '2026-12-11T13:54:00+07:00',
      'pay': 'mixed',
      'discount': 4,
      'transfer': 100,
      'cash_received': null,
      'items': [
        {'name': 'โค้ก', 'unit': 'piece', 'quantity': 2, 'unit_price': 17},
        {'name': 'ข้าว', 'unit': 'kg', 'quantity': 1.5, 'unit_price': 42},
      ],
    });
    expect(s.queued, isTrue);
    expect(s.number, 'AB12-000007');
    expect(s.total, 93); // 34 + 63 - 4
    expect(s.transfer, 93); // transfer above the total is capped
    expect(s.cash, 0);
  });

  test('a discount larger than the bill is capped', () {
    final s = localSale({
      'receipt_no': 'AB12-000008',
      'sold_at': '2026-12-11T13:54:00+07:00',
      'pay': 'cash',
      'discount': 500,
      'items': [
        {'name': 'น้ำ', 'unit': 'piece', 'quantity': 1, 'unit_price': 10},
      ],
    });
    expect(s.total, 0);
    expect(s.cash, 0);
  });
}
