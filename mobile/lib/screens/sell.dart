import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../bills.dart';
import '../format.dart';
import '../layout.dart';
import '../models.dart';
import '../outbox.dart';
import '../shift.dart';
import '../ui.dart';
import 'receipt.dart';
import 'scan.dart';
import 'shift_sheet.dart';

const _cartKey = 'stock_cart_v1';

/// How the customer pays, as the cart showed it when save was pressed.
typedef _Pay = ({String pay, double discount, double total, double cashPart, double? got});
final _all = 'ทั้งหมด';

double _step(Product p) => p.isKg ? 0.1 : 1;
double _roundQty(Product p, double v) => p.isKg ? (v * 1000).round() / 1000 : v.roundToDouble();
double _roundQty1000(double v) => (v * 1000).round() / 1000;

/// Point of sale: a grid of product buttons by category. Tap to add one,
/// press and hold to type an amount. Pay, then the receipt shows.
class SellScreen extends StatefulWidget {
  final ProductStore store;
  const SellScreen({super.key, required this.store});
  @override
  State<SellScreen> createState() => _SellScreenState();
}

class _SellScreenState extends State<SellScreen> {
  final search = TextEditingController();
  final searchFocus = FocusNode();
  String category = _all;

  /// product_id -> quantity, in the order they were added
  final Map<int, double> cart = {};

  /// Bills started since this screen opened: a new number gives the cart
  /// panel (tablets) fresh discount and cash fields.
  int saved = 0;

  /// The bill being put together and saved. Its id and receipt number stay
  /// the same until it is saved or the cart is emptied, whichever cart view
  /// (sheet or panel, before or after the screen turned) sends it, so
  /// sending it again is saved once by the database.
  String billId = newClientId();
  String? receiptNo;

  /// True while a bill is on its way: every cart view shows it and nothing in
  /// the cart can change until it is done.
  final saving = ValueNotifier<bool>(false);

  ProductStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    store.addListener(_changed);
    Outbox.instance.addListener(_changed);
    ShiftStore.instance.addListener(_changed);
    _loadCart();
  }

  @override
  void dispose() {
    store.removeListener(_changed);
    Outbox.instance.removeListener(_changed);
    ShiftStore.instance.removeListener(_changed);
    search.dispose();
    searchFocus.dispose();
    saving.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _loadCart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cartKey);
      if (raw == null) return;
      // Saved with the bill's id and receipt number (an older version saved
      // the lines alone), so a bill saved just before the app closed is not
      // sent again under a new id.
      final saved = jsonDecode(raw);
      final list = (saved is Map ? saved['lines'] : saved) as List;
      setState(() {
        if (saved is Map && saved['bill_id'] is String) {
          billId = saved['bill_id'] as String;
          receiptNo = saved['receipt_no'] as String?;
        }
        for (final l in list) {
          cart[i(l['product_id'])] = n(l['quantity']);
        }
      });
    } catch (_) {
      // ignore a broken saved cart
    }
  }

  Future<void> _saveCart() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cartKey,
      jsonEncode({
        'bill_id': billId,
        'receipt_no': receiptNo,
        'lines': [
          for (final e in cart.entries) {'product_id': e.key, 'quantity': e.value},
        ],
      }),
    );
  }

  Map<int, Product> get byId => {for (final p in store.products) p.id: p};

  List<(Product, double)> get lines {
    final m = byId;
    return [
      for (final e in cart.entries)
        if (m[e.key] != null) (m[e.key]!, e.value),
    ];
  }

  double get subtotal => lines.fold(0.0, (s, l) => s + lineTotal(l.$1.price, l.$2));

  /// A new customer: new bill id and receipt number, empty cart fields.
  void _newBill() {
    saved++;
    billId = newClientId();
    receiptNo = null;
  }

  bool _busy() {
    if (!saving.value) return false;
    toast(context, 'กำลังบันทึกบิล รอสักครู่');
    return true;
  }

  /// [quiet]: no warning toast (the scan screen shows its own message).
  void setQty(Product p, double v, {bool quiet = false}) {
    if (_busy()) return;
    // Offline the stock on this phone may be out of date, so selling more is
    // allowed (with a warning); the database flags it for a stock count.
    final offline = !Outbox.instance.online;
    final q = _roundQty(p, v).clamp(double.negativeInfinity, offline ? double.infinity : p.sellable).toDouble();
    setState(() {
      if (q <= 0) {
        cart.remove(p.id);
        // An emptied cart is a new customer: the cart panel starts over too.
        if (cart.isEmpty) _newBill();
      } else {
        cart[p.id] = q;
      }
    });
    _saveCart();
    if (!quiet && p.trackStock && v > p.stock) {
      toast(context, '${p.name} เหลือ ${qty(p.stock)} ${p.unitText}', error: true);
    }
  }

  /// A handheld scanner was used: after each bill the search box takes the
  /// focus back, so the next customer's first item is not lost.
  bool _scannerUsed = false;

  /// Enter in the search box: a handheld barcode scanner types the code and
  /// presses Enter. A product's barcode (or an SKU when it is the only match)
  /// goes into the bill and the box is emptied for the next one. The box
  /// keeps the focus in every case (onEditingComplete does nothing).
  void _codeTyped(String text) {
    final code = text.trim();
    if (code.isEmpty) return; // a scanner sending CR+LF: the second Enter
    final q = code.toLowerCase();
    var p = store.products.where((x) => (x.barcode ?? '').toLowerCase() == q).firstOrNull;
    if (p == null) {
      final hits = store.products
          .where((x) => x.name.toLowerCase().contains(q) || (x.sku ?? '').toLowerCase() == q)
          .toList();
      if (hits.length == 1 && (hits.single.sku ?? '').toLowerCase() == q) p = hits.single;
    }
    _refocus();
    if (p == null) {
      // looks like a scanned code: say so, and select it so the next scan replaces it
      if (!code.contains(' ') && code.length >= 6) {
        toast(context, 'ไม่พบสินค้า รหัส $code', error: true);
        search.selection = TextSelection(baseOffset: 0, extentOffset: search.text.length);
      }
      return;
    }
    _scannerUsed = true;
    if (_busy()) return; // keep the code in the box; Enter again once saved
    setState(search.clear);
    tapProduct(p);
  }

  /// Puts the focus back in the search box after Enter. Some platforms close
  /// the text input on Enter even when the box keeps the focus (the web
  /// does), so it is let go and taken again, a frame apart.
  void _refocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      searchFocus.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) searchFocus.requestFocus();
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  /// Camera scanning: each code read adds one to the bill; the camera stays
  /// open until "เสร็จ". Products sold by weight ask for the weight afterwards.
  Future<void> _scan() async {
    final byWeight = <Product>[];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ScanScreen(
          title: 'สแกนขาย',
          onCode: (code) {
            final p = store.byCode(code);
            if (p == null) return (text: 'ไม่พบสินค้า บาร์โค้ด $code', ok: false);
            if (saving.value) return (text: 'กำลังบันทึกบิล รอสักครู่', ok: false);
            final online = Outbox.instance.online;
            if (p.isOut && online) return (text: '${p.name} หมดแล้ว', ok: false);
            if (p.isKg) {
              if (!byWeight.contains(p)) byWeight.add(p);
              return (text: '${p.name} ขายเป็นน้ำหนัก ใส่น้ำหนักหลังกดเสร็จ', ok: true);
            }
            final before = cart[p.id] ?? 0;
            // adding never lowers what is in the bill (offline it may be above the stock)
            if (online && before >= p.sellable) {
              return (text: '${p.name} เหลือแค่ ${qty(p.stock)} ${p.unitText} อยู่ในบิลครบแล้ว', ok: false);
            }
            setQty(p, before + 1, quiet: true);
            final now = cart[p.id] ?? 0;
            final short = p.trackStock && now > p.stock ? ' (ในเครื่องเหลือ ${qty(p.stock)})' : '';
            return (text: '${p.name} · ในบิล ${qty(now)} ${p.unitText}$short', ok: true);
          },
        ),
      ),
    );
    for (final p in [...byWeight]) {
      if (!mounted) return;
      await _amount(p);
    }
  }

  void tapProduct(Product p) {
    if (_busy()) return;
    if (p.isOut && Outbox.instance.online) {
      toast(context, '${p.name} หมดแล้ว', error: true);
      return;
    }
    if (p.isKg) {
      _amount(p);
    } else {
      setQty(p, (cart[p.id] ?? 0) + 1);
    }
  }

  Future<void> _amount(Product p) async {
    if (_busy()) return;
    final v = await openSheet<double>(context, (_) => _AmountSheet(product: p, current: cart[p.id] ?? 0));
    if (v != null) setQty(p, v);
  }

  /// The cart sheet while it is open (phones), so a saved bill closes it and
  /// nothing else.
  Route<dynamic>? _cartRoute;

  Future<void> _openCart() async {
    await openSheet<void>(context, (c) {
      _cartRoute = ModalRoute.of(c);
      return _CartSheet(lines: () => lines, onQty: setQty, saving: saving, onSave: _saveBill);
    });
    _cartRoute = null;
    if (mounted) setState(() {});
  }

  void _clearCart() {
    if (_busy()) return;
    setState(() {
      cart.clear();
      _newBill();
    });
    _saveCart();
  }

  /// Saves straight to the database when there is internet. Without it (or
  /// while older work is still waiting to be sent) the bill is kept on the
  /// phone and sent later; the receipt shows it as waiting.
  Future<void> _saveBill(_Pay f) async {
    if (saving.value) return;
    final ls = lines;
    if (ls.isEmpty) return;
    final sold = <int, double>{for (final (p, q) in ls) p.id: q};
    saving.value = true;
    Outbox.instance.salesInFlight++;
    setState(() {});
    try {
      if (receiptNo == null) {
        receiptNo = await nextReceiptNo();
        await _saveCart(); // keeps the bill id and number if the app closes now
      }
      final payload = <String, dynamic>{
        'items': [
          for (final (p, q) in ls)
            {
              'product_id': p.id,
              'quantity': q,
              'unit_price': p.price,
              'name': p.name,
              'unit': p.unit,
              'vat_exempt': p.vatExempt,
              'track_stock': p.trackStock,
            },
        ],
        'pay': f.pay,
        'discount': f.discount,
        if (f.pay == 'mixed') 'transfer': round2(f.total - f.cashPart),
        if (f.cashPart > 0 && f.got != null) 'cash_received': f.got,
        'client_id': billId,
        'receipt_no': receiptNo,
        'shift_id': ?ShiftStore.instance.id,
        'sold_at': DateTime.now().toUtc().toIso8601String(),
        ...printedTax(receiptNo),
      };
      final ob = Outbox.instance;
      Sale sale;
      try {
        if (ob.pending.isNotEmpty) throw _KeepOnPhone();
        sale = await sendSale(payload).timeout(Duration(seconds: 8));
        ob.online = true;
      } catch (e) {
        if (Outbox.isRefusal(e)) {
          // The cart stays as it is; fix it and save again (same bill id).
          store.refresh();
          if (mounted) toast(context, 'บันทึกไม่สำเร็จ: ${errorText(e)}', error: true);
          return;
        }
        if (isConnectionError(e)) ob.online = false;
        final offline = {...payload, 'offline': true};
        await ob.add('sale', offline);
        final receipt = localSaleJson(offline);
        keepBill(receipt);
        sale = Sale.fromJson(receipt);
      }
      await _afterSale(sale, sold);
    } catch (e) {
      if (mounted) toast(context, 'บันทึกไม่สำเร็จ: ${errorText(e)}', error: true);
    } finally {
      Outbox.instance.salesInFlight--;
      if (mounted) {
        saving.value = false;
        setState(() {});
      }
    }
  }

  /// The bill is saved (or kept on the phone): take what was sold out of the
  /// cart, start the next bill, update stock and the shift, show the receipt.
  Future<void> _afterSale(Sale sale, Map<int, double> sold) async {
    for (final e in sold.entries) {
      final left = _roundQty1000((cart[e.key] ?? 0) - e.value);
      if (left <= 0) {
        cart.remove(e.key);
      } else {
        cart[e.key] = left;
      }
    }
    _newBill();
    if (mounted) setState(() {});
    await _saveCart();
    if (sale.queued) {
      await store.applyLocalSale(sold);
    } else {
      store.refresh();
    }
    await ShiftStore.instance.addSale(sale.cash, sale.transfer);
    if (!mounted) return;
    // Close the cart sheet (phones) if it is open, then show the receipt.
    final nav = Navigator.of(context);
    final sheet = _cartRoute;
    if (sheet != null && sheet.isActive) nav.removeRoute(sheet);
    // not waited for: saving ends now, while the receipt shows
    nav.push(MaterialPageRoute<void>(builder: (_) => ReceiptScreen(sale: sale, justSold: true))).then((_) {
      if (mounted && _scannerUsed) _refocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final products = store.products;
    final cats = [_all, ...store.categories];
    if (!cats.contains(category)) category = _all;
    final q = search.text.trim().toLowerCase();
    final matching = products
        .where(
          (p) =>
              (q.isNotEmpty || category == _all || p.category == category) &&
              (q.isEmpty ||
                  p.name.toLowerCase().contains(q) ||
                  (p.sku ?? '').toLowerCase() == q ||
                  (p.barcode ?? '').toLowerCase() == q),
        )
        .toList();
    // Sold-out products go to the end of the grid.
    final shown = [...matching.where((p) => !p.isOut), ...matching.where((p) => p.isOut)];
    final ls = lines;
    final count = ls.fold(0.0, (s, l) => s + (l.$1.isKg ? 1 : l.$2));

    return LayoutBuilder(
      builder: (context, box) {
        // Tablets: the cart stays open beside the products.
        if (MediaQuery.sizeOf(context).width >= splitFrom) {
          return Row(
            children: [
              Expanded(child: _products(cats, q, shown, products, panel: true)),
              Container(
                width: (box.maxWidth * 0.38).clamp(340.0, 440.0),
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: line)),
                ),
                child: _CartSheet(
                  key: ValueKey(saved),
                  panel: true,
                  lines: () => lines,
                  onQty: setQty,
                  saving: saving,
                  onSave: _saveBill,
                  onClear: ls.isEmpty ? null : _clearCart,
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: _products(cats, q, shown, products, panel: false)),
            // Hidden only while the keyboard leaves almost no room.
            if (ls.isNotEmpty && box.maxHeight >= 200) _cartBar(count),
          ],
        );
      },
    );
  }

  /// Search, categories and the product grid.
  Widget _products(List<String> cats, String q, List<Product> shown, List<Product> products, {required bool panel}) {
    final wide = MediaQuery.sizeOf(context).width >= railFrom;
    return LayoutBuilder(
      builder: (context, box) {
        // Very little height (a phone on its side with the keyboard up): keep
        // only the search box over the products.
        final short = box.maxHeight < 260;
        return Column(
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: line)),
              ),
              child: Column(
                children: [
                  if (!short) _statusBar(),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: search,
                      focusNode: searchFocus,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: _codeTyped,
                      onEditingComplete: () {},
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'ค้นหาสินค้า / รหัส / บาร์โค้ด',
                        suffixIcon: search.text.isEmpty
                            ? TextButton(
                                onPressed: saving.value ? null : _scan,
                                child: Text('สแกน', style: TextStyle(color: brand, fontWeight: FontWeight.w600)),
                              )
                            : TextButton(
                                onPressed: () => setState(search.clear),
                                child: Text('ล้าง', style: TextStyle(color: muted)),
                              ),
                      ),
                    ),
                  ),
                  if (short)
                    SizedBox(height: 4)
                  else if (cats.length > 2 && q.isEmpty)
                    TextTabs<String>(
                      items: [for (final c in cats) (c, c)],
                      selected: category,
                      onTap: (c) => setState(() => category = c),
                      fontSize: 15,
                    )
                  else
                    SizedBox(height: 8),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: brand,
                onRefresh: store.refresh,
                child: store.loading
                    ? ListView(children: [LoadingRows()])
                    : shown.isEmpty
                    ? ListView(
                        children: [
                          if (store.error != null) ErrorLine('โหลดสินค้าไม่สำเร็จ: ${store.error}'),
                          EmptyText(products.isEmpty ? 'ยังไม่มีสินค้า เพิ่มได้ที่แท็บ "สต็อก"' : 'ไม่พบสินค้า'),
                        ],
                      )
                    : CustomScrollView(
                        slivers: [
                          if (store.error != null)
                            SliverToBoxAdapter(child: ErrorLine('โหลดสินค้าไม่สำเร็จ: ${store.error}')),
                          SliverPadding(
                            padding: EdgeInsets.only(bottom: 16),
                            sliver: SliverGrid(
                              // Bigger buttons on tablets, where there is room.
                              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: wide ? 156 : 132,
                                childAspectRatio: 0.74,
                              ),
                              delegate: SliverChildBuilderDelegate(
                                (_, k) => _ProductTile(
                                  product: shown[k],
                                  inCart: cart[shown[k].id],
                                  onTap: () => tapProduct(shown[k]),
                                  onHold: shown[k].isOut ? null : () => _amount(shown[k]),
                                ),
                                childCount: shown.length,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Phones: the cart is one bar under the products; tap it to pay.
  Widget _cartBar(double count) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: brandFill,
        child: InkWell(
          onTap: _openCart,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'ตะกร้า ${qty(count)} ชิ้น',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ),
                // A big total on a narrow phone shrinks rather than spill over.
                Flexible(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      'ชำระเงิน ${baht(subtotal)}',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        fontFeatures: tabular,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

extension on _SellScreenState {
  /// Unsent work, the shift and today's bills, above the search.
  Widget _statusBar() {
    final ob = Outbox.instance;
    final shift = ShiftStore.instance;
    final link = TextStyle(color: brand, fontWeight: FontWeight.w600, fontSize: 14);
    return Column(
      children: [
        if (ob.pending.isNotEmpty || ob.failed.isNotEmpty)
          Container(
            color: warnSoft,
            padding: EdgeInsets.only(left: 16, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      if (ob.pending.isNotEmpty)
                        'รอส่ง ${ob.pending.length} รายการ'
                            '${ob.sending ? ' · กำลังส่ง…' : ''}',
                      if (ob.failed.isNotEmpty) 'ส่งไม่ได้ ${ob.failed.length}',
                    ].join(' · '),
                    style: TextStyle(fontSize: 14, color: warnInk, fontWeight: FontWeight.w600),
                  ),
                ),
                if (ob.failed.isNotEmpty)
                  TextButton(
                    onPressed: () => openSheet<void>(context, (_) => FailedSheet()),
                    child: Text('ดู', style: link),
                  ),
                if (ob.pending.isNotEmpty)
                  TextButton(
                    onPressed: ob.sending ? null : ob.send,
                    child: Text('ส่งเลย', style: link),
                  ),
              ],
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: _topButton(
                  shift.isOpen ? 'กะเปิด ${timeLabel(shift.current!['opened_at'] as String)}' : 'เปิดกะ',
                  saving.value ? null : () => openSheet<void>(context, (_) => ShiftSheet()),
                  strong: !shift.isOpen,
                ),
              ),
              SizedBox(width: 8),
              Expanded(
                child: _topButton(
                  'ใบเสร็จ',
                  saving.value ? null : () => openReceipts(context),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A plain framed button for the bar above the products.
Widget _topButton(String label, VoidCallback? onTap, {bool strong = false}) => OutlinedButton(
  onPressed: onTap,
  style: OutlinedButton.styleFrom(
    minimumSize: const Size(0, 48),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    foregroundColor: brand,
    side: BorderSide(color: strong ? brand : line, width: strong ? 2 : 1),
    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
  ),
  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
);

/// One product button: photo (or the first letters of its name), name, price.
/// The amount already in the cart sits in the corner.
class _ProductTile extends StatelessWidget {
  final Product product;
  final double? inCart;
  final VoidCallback onTap;
  final VoidCallback? onHold;
  const _ProductTile({required this.product, required this.inCart, required this.onTap, this.onHold});

  @override
  Widget build(BuildContext context) {
    final p = product;
    final out = p.isOut;
    final picked = inCart != null;
    return InkWell(
      onTap: onTap,
      onLongPress: onHold,
      child: Container(
        decoration: BoxDecoration(
          color: picked ? brandSoft : paper,
          border: Border(
            right: BorderSide(color: line),
            bottom: BorderSide(color: line),
          ),
        ),
        padding: const EdgeInsets.all(6),
        child: Opacity(
          opacity: out ? 0.4 : 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LayoutBuilder(
                      builder: (_, c) {
                        final face = TileFace(name: p.name, color: p.tileColor, shape: p.tileShape);
                        return !p.showsImage
                            ? face
                            : Image.network(
                                p.imageUrl!,
                                fit: BoxFit.cover,
                                cacheWidth: (c.maxWidth * MediaQuery.of(context).devicePixelRatio).round(),
                                // offline without the photo cached: the colour face instead
                                errorBuilder: (_, _, _) => TileFace(name: p.name),
                              );
                      },
                    ),
                    if (picked)
                      Positioned(
                        top: 0,
                        right: 0,
                        child: Container(
                          color: brandFill,
                          constraints: const BoxConstraints(minWidth: 28),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            qty(inCart!),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              fontFeatures: tabular,
                            ),
                          ),
                        ),
                      ),
                    if (out)
                      Positioned(
                        left: 0,
                        bottom: 0,
                        child: Container(
                          color: dangerFill,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          child: const Text(
                            'หมด',
                            style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              // Without a photo the name is already written in the square.
              Expanded(
                child: !p.showsImage
                    ? const SizedBox()
                    : Text(
                        p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w500),
                      ),
              ),
              Text(
                p.isKg ? '${baht(p.price)}/กก.' : baht(p.price),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, fontFeatures: tabular),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The cart, the discount, how the customer pays, then save. Saving itself
/// (and the bill's id) belongs to the selling screen: closing this sheet or
/// turning the screen does not lose or repeat a bill.
///
/// As a [panel] (tablets) it stays on screen beside the products.
class _CartSheet extends StatefulWidget {
  final List<(Product, double)> Function() lines;
  final void Function(Product, double) onQty;
  final ValueListenable<bool> saving;
  final void Function(_Pay) onSave;
  final bool panel;
  final VoidCallback? onClear;
  const _CartSheet({
    super.key,
    required this.lines,
    required this.onQty,
    required this.saving,
    required this.onSave,
    this.panel = false,
    this.onClear,
  });
  @override
  State<_CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends State<_CartSheet> {
  String pay = 'cash';
  final discount = TextEditingController();
  final received = TextEditingController();
  final transfer = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.saving.addListener(_changed);
  }

  @override
  void dispose() {
    widget.saving.removeListener(_changed);
    discount.dispose();
    received.dispose();
    transfer.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final saving = widget.saving.value;
    final lines = widget.lines();
    final subtotal = lines.fold(0.0, (s, l) => s + lineTotal(l.$1.price, l.$2));
    final disc = round2((parseNum(discount.text) ?? 0).clamp(0, double.infinity));
    final total = round2((subtotal - disc).clamp(0, double.infinity));
    final tr = round2((parseNum(transfer.text) ?? 0).clamp(0, total));
    final cashPart = switch (pay) {
      'cash' => total,
      'transfer' => 0.0,
      _ => round2(total - tr),
    };
    final gotText = parseNum(received.text);
    final got = gotText == null || gotText <= 0 ? null : round2(gotText);
    final change = got == null ? null : round2(got - cashPart);
    final short = change != null && change < 0;
    final mixedBad = pay == 'mixed' && (tr <= 0 || tr >= total);

    Widget sumRow(String l, String v, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: DefaultTextStyle.merge(
        style: (style ?? TextStyle(color: muted)).copyWith(fontFeatures: tabular),
        child: Row(children: [Text(l), const Spacer(), Text(v)]),
      ),
    );

    // Notes a customer is likely to hand over for this total.
    final quick = <double>{
      cashPart,
      for (final note in [20.0, 50.0, 100.0, 500.0, 1000.0])
        if (note > cashPart) note,
      if (cashPart > 100) ((cashPart / 100).ceil() * 100).toDouble(),
    }.toList()..sort();

    // While a bill is being saved the sheet stays open (back button and tap
    // outside do nothing).
    return PopScope(
      canPop: widget.panel || !saving,
      child: SheetFrame(
        title: 'ตะกร้า',
        panel: widget.panel,
        action: widget.panel && widget.onClear != null
            ? TextButton(
                onPressed: saving ? null : widget.onClear,
                child: Text('ล้าง', style: TextStyle(color: muted)),
              )
            : null,
        footer: FilledButton(
          onPressed: saving || lines.isEmpty || short || mixedBad
              ? null
              : () => widget.onSave((pay: pay, discount: disc, total: total, cashPart: cashPart, got: got)),
          style: FilledButton.styleFrom(textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          child: Text(saving ? 'กำลังบันทึก…' : 'บันทึกการขาย ${baht(total)}'),
        ),
        body: lines.isEmpty
            ? EmptyText(widget.panel ? 'แตะสินค้าทางซ้ายเพื่อใส่ตะกร้า' : 'ยังไม่มีสินค้า')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (p, q) in lines) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              Text(
                                '${baht(p.price)}/${p.unitText} · รวม ${baht(lineTotal(p.price, q))}',
                                style: TextStyle(fontSize: 14, color: muted, fontFeatures: tabular),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: saving
                              ? null
                              : () {
                                  widget.onQty(p, q - _step(p));
                                  setState(() {});
                                },
                          icon: Glyph('−', size: 26, color: brand),
                          tooltip: 'ลด',
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 36),
                          child: Text(
                            qty(q),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: tabular),
                          ),
                        ),
                        IconButton(
                          onPressed: saving
                              ? null
                              : () {
                                  widget.onQty(p, q + _step(p));
                                  setState(() {});
                                },
                          icon: Glyph('+', size: 26, color: brand),
                          tooltip: 'เพิ่ม',
                        ),
                      ],
                    ),
                    const Divider(),
                  ],
                  const SizedBox(height: 10),
                  Labeled(
                    'ส่วนลดทั้งบิล (บาท)',
                    NumField(discount, hint: '0', enabled: !saving, onChanged: (_) => setState(() {})),
                  ),
                  const SizedBox(height: 14),
                  ChoiceGrid<String>(
                    items: [for (final e in paymentLabels.entries) (e.key, e.value)],
                    columns: 3,
                    selected: pay,
                    onTap: (v) => saving ? null : setState(() => pay = v),
                  ),
                  const SizedBox(height: 14),
                  if (pay == 'mixed') ...[
                    Labeled(
                      'ส่วนที่โอน (บาท)',
                      NumField(transfer, hint: '0', enabled: !saving, onChanged: (_) => setState(() {})),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      mixedBad ? 'ใส่ยอดโอนที่น้อยกว่ายอดสุทธิ' : 'ส่วนที่เป็นเงินสด ${baht(cashPart)}',
                      style: TextStyle(fontSize: 14, color: mixedBad ? danger : muted),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (cashPart > 0) ...[
                    Labeled(
                      'รับเงินสดมา (บาท)',
                      NumField(
                        received,
                        hint: 'ไม่ใส่ก็ได้',
                        fontSize: 20,
                        enabled: !saving,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final v in quick)
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: got == v ? ink : line, width: got == v ? 2 : 1),
                              minimumSize: const Size(64, 44),
                            ),
                            onPressed: saving ? null : () => setState(() => received.text = qty(v)),
                            child: Text(v == cashPart ? 'พอดี' : qty(v), style: TextStyle(fontFeatures: tabular)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                  Container(
                    padding: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: ink, width: 2)),
                    ),
                    child: Column(
                      children: [
                        sumRow('รวม', baht(subtotal)),
                        if (disc > 0) sumRow('ส่วนลด', '-${baht(disc)}'),
                        sumRow(
                          'ยอดสุทธิ',
                          baht(total),
                          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink),
                        ),
                        if (change != null)
                          sumRow(
                            short ? 'ยังขาด' : 'เงินทอน',
                            baht(change.abs()),
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: short ? danger : brand),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _KeepOnPhone implements Exception {
  const _KeepOnPhone();
}

/// Type an amount: a weight for products sold by the kilo, a count otherwise.
class _AmountSheet extends StatefulWidget {
  final Product product;
  final double current;
  const _AmountSheet({required this.product, required this.current});
  @override
  State<_AmountSheet> createState() => _AmountSheetState();
}

class _AmountSheetState extends State<_AmountSheet> {
  late final c = TextEditingController(text: widget.current > 0 ? qty(widget.current) : '');

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final v = parseNum(c.text) ?? 0;
    final presets = p.isKg ? [0.25, 0.5, 1.0, 2.0] : [1.0, 2.0, 5.0, 10.0];
    return SheetFrame(
      title: p.name,
      footer: FilledButton(
        onPressed: v < 0 ? null : () => Navigator.pop(context, v),
        child: Text(v > 0 ? 'ใส่ ${qty(v)} ${p.unitText} · ${baht(lineTotal(p.price, v))}' : 'เอาออกจากตะกร้า'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            p.trackStock ? '${baht(p.price)}/${p.unitText} · เหลือ ${qty(p.stock)} ${p.unitText}' : '${baht(p.price)}/${p.unitText}',
            style: TextStyle(color: muted, fontSize: 14),
          ),
          const SizedBox(height: 10),
          NumField(
            c,
            hint: p.isKg ? 'น้ำหนัก (กก.)' : 'จำนวน',
            autofocus: true,
            fontSize: 24,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final w in presets)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: w == presets.first ? 0 : 6),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: line),
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: () => setState(() => c.text = qty(w)),
                      child: Text(qty(w)),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
