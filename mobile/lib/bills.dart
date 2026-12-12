// Bills made on this phone: what goes on the receipt, the receipt of a bill
// that is still waiting to be sent, and the merge of the phone's own bills
// into the lists from the database, so they show without internet.

import 'api.dart';
import 'format.dart';
import 'local_copies.dart';
import 'models.dart';
import 'outbox.dart';

/// Receipt numbers of bills still waiting to be sent.
Set<String> pendingReceiptNos() => {
  for (final e in Outbox.instance.pending)
    if (e.kind == 'sale' && e.payload['receipt_no'] is String) e.payload['receipt_no'] as String,
};

/// A day's bills for the receipts list, newest first: those from the
/// database (or the phone's copy of them, [f].fromPhone), plus the bills this
/// phone made that the list does not have yet. Bills not sent yet are marked
/// queued ("ยังไม่ซิงค์").
List<Sale> mergeOwnBills(String day, Fetched<Sale> f) {
  final waiting = pendingReceiptNos();
  final out = <String, Sale>{};
  final unnumbered = <Sale>[];
  for (final s in f.rows) {
    if (s.receiptNo == null) {
      unnumbered.add(s);
    } else {
      out[s.receiptNo!] = s;
    }
  }
  final savedMs = f.savedAt?.millisecondsSinceEpoch;
  for (final j in LocalCopies.instance.billsOf(day)) {
    final no = j['receipt_no'] as String?;
    if (no == null) continue;
    final queued = waiting.contains(no);
    // kept before sending and no longer waiting: refused by the database
    // (it sits with the owner under ส่งไม่ได้), so it is not a sale
    if (!queued && ((j['sale_id'] as num?) ?? 0) == 0) continue;
    final mine = Sale.fromJson({...j, '_queued': queued});
    if (!out.containsKey(no)) {
      out[no] = mine;
    } else if (savedMs != null && !queued && ((j['_at'] as num?) ?? 0) > savedMs) {
      out[no] = mine; // the phone's copy is newer than the kept list (e.g. a refund since)
    }
  }
  // Waiting bills from an app version that did not keep them yet.
  for (final e in Outbox.instance.pending) {
    if (e.kind != 'sale') continue;
    final no = e.payload['receipt_no'] as String?;
    final at = e.payload['sold_at'] as String?;
    if (no == null || out.containsKey(no) || (at != null && thaiDayOf(at) != day)) continue;
    out[no] = localSale(e.payload);
  }
  return [...out.values, ...unnumbered]..sort((a, b) => b.date.compareTo(a.date));
}

/// Stock taken out by bills not sent yet, newest first, as history lines
/// marked "ยังไม่ซิงค์". [from]/[to] are Thai days (inclusive); [productId]
/// keeps one product only. Products not counted in stock leave no line.
/// With [sentAfter] (the time of a list kept on the phone), bills this phone
/// sent after that time are added too, since that list does not have them.
List<StockMove> waitingMoves({String? from, String? to, int? productId, DateTime? sentAfter}) {
  final out = <StockMove>[], sent = <StockMove>[];
  if (sentAfter != null) {
    for (final j in LocalCopies.instance.billsKeptAfter(sentAfter).reversed) {
      if (((j['sale_id'] as num?) ?? 0) == 0) continue; // not sent: comes from the queue below
      final at = j['sale_date'] as String;
      final day = thaiDayOf(at);
      if ((from != null && day.compareTo(from) < 0) || (to != null && day.compareTo(to) > 0)) continue;
      for (final it in ((j['sale_items'] as List?) ?? []).cast<Map>()) {
        final id = (it['product_id'] as num?)?.toInt();
        if (id == null || (productId != null && id != productId)) continue;
        sent.add(
          StockMove.fromJson({
            'movement_id': 0,
            'product_id': id,
            'change': -n(it['quantity']),
            'reason': 'sale',
            'sale_id': j['sale_id'],
            'created_at': at,
            'products': {'name': it['product_name'], 'unit': it['unit']},
          }),
        );
      }
    }
  }
  for (final e in Outbox.instance.pending.reversed) {
    if (e.kind != 'sale') continue;
    final at = (e.payload['sold_at'] as String?) ?? e.at;
    final day = thaiDayOf(at);
    if ((from != null && day.compareTo(from) < 0) || (to != null && day.compareTo(to) > 0)) continue;
    for (final it in (e.payload['items'] as List).cast<Map>()) {
      if (it['track_stock'] == false) continue;
      final id = (it['product_id'] as num).toInt();
      if (productId != null && id != productId) continue;
      out.add(
        StockMove.fromJson({
          'movement_id': 0,
          'product_id': id,
          'change': -n(it['quantity']),
          'reason': 'sale',
          'note': 'บิล ${e.payload['receipt_no'] ?? ''} · ยังไม่ซิงค์',
          'created_at': at,
          'products': {'name': it['name'], 'unit': it['unit']},
        }),
      );
    }
  }
  return [...out, ...sent];
}

/// What this phone prints for receipt [receiptNo], from the shop settings it
/// loaded: VAT rate (null = no VAT), receipt or abbreviated tax invoice, and
/// its machine number. Sent with the bill so the database records the same.
Map<String, dynamic> printedTax(String? receiptNo) {
  final h = me?.receipt;
  final rate = h != null && h.vatRegistered ? h.vatRate : null;
  final machine = h?.machineFor(receiptNo);
  final abb = rate != null && h!.taxInvoice && h.taxId != null && machine != null;
  return {'vat_rate': rate, 'doc_kind': abb ? 'abb_tax_invoice' : 'receipt', 'pos_no': abb ? machine : null};
}

/// A receipt for a bill kept on the phone, built from what will be sent.
Sale localSale(Map<String, dynamic> p) => Sale.fromJson(localSaleJson(p));

/// Receipt JSON (as receipts_of_day gives it) of a bill kept on the phone.
Map<String, dynamic> localSaleJson(Map<String, dynamic> p) {
  final items = (p['items'] as List).cast<Map>();
  final subtotal = items.fold(0.0, (s, e) => s + lineTotal(n(e['unit_price']), n(e['quantity'])));
  final discount = n(p['discount']).clamp(0, subtotal).toDouble();
  final total = round2(subtotal - discount);
  final transfer = switch (p['pay']) {
    'transfer' => total,
    'mixed' => n(p['transfer']).clamp(0, total).toDouble(),
    _ => 0.0,
  };
  // What the phone printed (sent with the bill); older queued bills lack it.
  // Bills queued by an older app version say nothing: they printed a receipt.
  final tax = p.containsKey('doc_kind')
      ? p
      : {...printedTax(p['receipt_no'] as String?), 'doc_kind': 'receipt', 'pos_no': null};
  final rate = nOrNull(tax['vat_rate']);
  final vat = rate != null
      ? vatSplit(
          subtotal: subtotal,
          exemptSubtotal: items
              .where((e) => e['vat_exempt'] == true)
              .fold(0.0, (s, e) => s + lineTotal(n(e['unit_price']), n(e['quantity']))),
          discount: discount,
          total: total,
          rate: rate,
        )
      : null;
  return {
    'sale_id': 0,
    'sale_date': p['sold_at'],
    'receipt_no': p['receipt_no'],
    'payment_method': p['pay'],
    'subtotal': subtotal,
    'discount_amount': discount,
    'total_amount': total,
    'cash_amount': round2(total - transfer),
    'transfer_amount': transfer,
    'cash_received': p['cash_received'],
    'created_by_name': me?.displayName,
    '_queued': true,
    if (vat != null) ...{'vat_rate': rate, 'vat_base': vat.base, 'vat_amount': vat.vat, 'exempt_amount': vat.exempt},
    'doc_kind': tax['doc_kind'],
    'pos_no': tax['pos_no'],
    'sale_items': [
      for (final e in items)
        {
          'product_name': e['name'],
          'unit': e['unit'],
          'quantity': e['quantity'],
          'unit_price': e['unit_price'],
          'subtotal': lineTotal(n(e['unit_price']), n(e['quantity'])),
          'vat_exempt': e['vat_exempt'] == true,
        },
    ],
  };
}
