// Receipts and history without internet: the phone's own bills merge into
// the list from the database (or the copy kept on the phone).

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_app/api.dart';
import 'package:stock_app/bills.dart';
import 'package:stock_app/local_copies.dart';
import 'package:stock_app/models.dart';
import 'package:stock_app/net.dart' show ApiError;
import 'package:stock_app/outbox.dart';

Map<String, dynamic> _bill(String no, String at, {int id = 0, double price = 10, List<Map>? refunds}) => {
  'sale_id': id,
  'sale_date': at,
  'receipt_no': no,
  'payment_method': 'cash',
  'subtotal': price,
  'total_amount': price,
  'cash_amount': price,
  'sale_items': [
    {'sale_item_id': id * 10, 'product_name': 'น้ำ', 'unit': 'piece', 'quantity': 1, 'unit_price': price, 'subtotal': price},
  ],
  'refunded_amount': refunds == null ? 0 : price,
  'refunds': ?refunds,
};

Map<String, dynamic> _payload(String no, String at, {bool track = true}) => {
  'receipt_no': no,
  'sold_at': at,
  'pay': 'cash',
  'discount': 0,
  'items': [
    {'product_id': 7, 'name': 'น้ำ', 'unit': 'piece', 'quantity': 2, 'unit_price': 10, 'track_stock': track},
  ],
};

void main() {
  const day = '2026-12-12';
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocalCopies.instance.open('u1');
    Outbox.instance.pending.clear();
  });
  tearDown(() => Outbox.instance.pending.clear());

  test('a bill sold offline shows as not synced, then as sent', () async {
    final p = _payload('AB12-000001', '2026-12-12T03:00:00Z');
    Outbox.instance.pending.add(OutboxItem('sale', p));
    await keepBill(localSaleJson(p));
    var list = mergeOwnBills(day, const Fetched<Sale>([]));
    expect(list.single.number, 'AB12-000001');
    expect(list.single.queued, isTrue);

    // sent: the queue is empty and the phone keeps the database's copy
    Outbox.instance.pending.clear();
    await keepBill(_bill('AB12-000001', '2026-12-12T03:00:00Z', id: 41));
    list = mergeOwnBills(day, const Fetched<Sale>([]));
    expect(list.single.queued, isFalse);
    expect(list.single.id, 41);
  });

  test('the database list wins, the phone adds what it lacks, newest first', () {
    final server = Fetched<Sale>([Sale.fromJson(_bill('X-000009', '2026-12-12T05:00:00Z', id: 9))]);
    Outbox.instance.pending.add(OutboxItem('sale', _payload('AB12-000002', '2026-12-12T06:00:00Z')));
    // another day's waiting bill stays out
    Outbox.instance.pending.add(OutboxItem('sale', _payload('AB12-000003', '2026-12-11T06:00:00Z')));
    final list = mergeOwnBills(day, server);
    expect(list.map((s) => s.number), ['AB12-000002', 'X-000009']);
  });

  test('offline: a newer copy on the phone (a refund) replaces the kept list', () async {
    final keptAt = DateTime.now().subtract(const Duration(minutes: 5));
    final old = Fetched<Sale>([Sale.fromJson(_bill('AB12-000004', '2026-12-12T02:00:00Z', id: 4))], keptAt);
    await keepBill(
      _bill(
        'AB12-000004',
        '2026-12-12T02:00:00Z',
        id: 4,
        refunds: [
          {'refund_id': 1, 'refunded_at': '2026-12-12T04:00:00Z', 'amount': 10, 'items': []},
        ],
      ),
    );
    expect(mergeOwnBills(day, old).single.refunded, 10);
    // online the database's answer is the truth
    final live = Fetched<Sale>([Sale.fromJson(_bill('AB12-000004', '2026-12-12T02:00:00Z', id: 4))]);
    expect(mergeOwnBills(day, live).single.refunded, 0);
  });

  test('own bills older than the kept days are dropped', () async {
    await LocalCopies.instance.keepBill(_bill('OLD-1', '2026-12-01T02:00:00Z'), day: '2026-12-01', oldestDay: '2026-12-01');
    await LocalCopies.instance.keepBill(_bill('NEW-1', '2026-12-12T02:00:00Z'), day: day, oldestDay: '2026-12-10');
    expect(LocalCopies.instance.billsOf('2026-12-01'), isEmpty);
    expect(LocalCopies.instance.billsOf(day).single['receipt_no'], 'NEW-1');
  });

  test('kept answers: newest kept, oldest dropped past the limit, per person', () async {
    for (var k = 0; k < LocalCopies.answersMax + 2; k++) {
      await LocalCopies.instance.put('k$k', [k]);
    }
    expect(LocalCopies.instance.get('k0'), isNull);
    expect(LocalCopies.instance.get('k${LocalCopies.answersMax + 1}')!.data, [LocalCopies.answersMax + 1]);
    await LocalCopies.instance.open('u2');
    expect(LocalCopies.instance.get('k${LocalCopies.answersMax + 1}'), isNull);
    await LocalCopies.instance.forget('u1');
    await LocalCopies.instance.open('u1');
    expect(LocalCopies.instance.get('k${LocalCopies.answersMax + 1}'), isNull);
  });

  test('history shows stock taken by bills not sent yet', () {
    Outbox.instance.pending.add(OutboxItem('sale', _payload('AB12-000005', '2026-12-12T03:00:00Z')));
    Outbox.instance.pending.add(OutboxItem('sale', _payload('AB12-000006', '2026-12-12T04:00:00Z', track: false)));
    final m = waitingMoves(from: day, to: day);
    expect(m.single.change, -2);
    expect(m.single.reason, 'sale');
    expect(m.single.note, contains('ยังไม่ซิงค์'));
    expect(waitingMoves(from: '2026-12-13', to: '2026-12-13'), isEmpty);
    expect(waitingMoves(productId: 8), isEmpty);
  });

  test('a call that never got an answer counts as offline', () {
    expect(isConnectionError(const ApiError(503, 'x')), isTrue);
    expect(isConnectionError(const ApiError(400, 'x')), isFalse);
  });
}
