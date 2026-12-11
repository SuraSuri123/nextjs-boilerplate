import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../ui.dart';

const _cartKey = 'stock_cart_v1';
const _all = 'ทั้งหมด';

double _step(Product p) => p.isKg ? 0.1 : 1;
double _roundQty(Product p, double v) => p.isKg ? (v * 1000).round() / 1000 : v.roundToDouble();

/// Point of sale: tap products into the cart, then save the bill.
class SellScreen extends StatefulWidget {
  final ProductStore store;
  const SellScreen({super.key, required this.store});
  @override
  State<SellScreen> createState() => _SellScreenState();
}

class _SellScreenState extends State<SellScreen> {
  final search = TextEditingController();
  String category = _all;

  /// product_id -> quantity, in the order they were added
  final Map<int, double> cart = {};

  ProductStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    store.addListener(_changed);
    _loadCart();
  }

  @override
  void dispose() {
    store.removeListener(_changed);
    search.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _loadCart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cartKey);
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      setState(() {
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
      jsonEncode([
        for (final e in cart.entries) {'product_id': e.key, 'quantity': e.value},
      ]),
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

  void setQty(Product p, double v) {
    final q = _roundQty(p, v).clamp(double.negativeInfinity, p.stock).toDouble();
    setState(() {
      if (q <= 0) {
        cart.remove(p.id);
      } else {
        cart[p.id] = q;
      }
    });
    _saveCart();
    if (v > p.stock) toast(context, '${p.name} เหลือ ${qty(p.stock)} ${p.unitText}', error: true);
  }

  void tapProduct(Product p) {
    if (p.isOut) return;
    if (p.isKg) {
      _weigh(p);
    } else {
      setQty(p, (cart[p.id] ?? 0) + 1);
    }
  }

  Future<void> _weigh(Product p) async {
    final v = await openSheet<double>(context, (_) => _WeightSheet(product: p, current: cart[p.id] ?? 0));
    if (v != null) setQty(p, v);
  }

  Future<void> _openCart() async {
    await openSheet<void>(
      context,
      (_) => _CartSheet(
        lines: () => lines,
        onRemove: (p) => setQty(p, 0),
        onSaved: (total) {
          setState(cart.clear);
          _saveCart();
          toast(context, 'บันทึกการขายแล้ว ${baht(total)}');
          store.refresh();
        },
        onFailed: store.refresh,
      ),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final products = store.products;
    final cats = [_all, ...store.categories];
    if (!cats.contains(category)) category = _all;
    final q = search.text.trim().toLowerCase();
    final shown = products
        .where(
          (p) =>
              (category == _all || p.category == category) &&
              (q.isEmpty || p.name.toLowerCase().contains(q) || (p.sku ?? '').toLowerCase().contains(q)),
        )
        .toList();
    final withImages = shown.any((p) => p.imageUrl != null);
    final ls = lines;

    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'ค้นหาสินค้า',
                    prefixIcon: const Icon(Icons.search, color: faint),
                    suffixIcon: search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, color: faint),
                            onPressed: () => setState(search.clear),
                          ),
                  ),
                ),
              ),
              if (cats.length > 2)
                TextTabs<String>(
                  items: [for (final c in cats) (c, c)],
                  selected: category,
                  onTap: (c) => setState(() => category = c),
                )
              else
                const SizedBox(height: 8),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: brand,
            onRefresh: store.refresh,
            child: ListView(
              padding: EdgeInsets.only(bottom: ls.isEmpty ? 16 : 80),
              children: [
                if (store.error != null) ErrorLine('โหลดสินค้าไม่สำเร็จ: ${store.error}'),
                if (store.loading)
                  const LoadingRows()
                else if (shown.isEmpty)
                  EmptyText(products.isEmpty ? 'ยังไม่มีสินค้า เพิ่มได้ที่แท็บ "สต็อก"' : 'ไม่พบสินค้า')
                else
                  for (final p in shown) ...[_row(p, withImages), const Divider()],
              ],
            ),
          ),
        ),
        if (ls.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Material(
              color: brand,
              child: InkWell(
                onTap: _openCart,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  child: Row(
                    children: [
                      Text(
                        '${ls.length} รายการ',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16),
                      ),
                      const Spacer(),
                      Text(
                        baht(subtotal),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 18,
                          fontFeatures: tabular,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(Product p, bool withImages) {
    final inCart = cart[p.id];
    final out = p.isOut;
    final info = Opacity(
      opacity: out ? 0.5 : 1,
      child: Row(
        children: [
          if (withImages) ...[ProductThumb(p.imageUrl, size: 48), const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: baht(p.price),
                        style: const TextStyle(fontWeight: FontWeight.w700, color: ink),
                      ),
                      TextSpan(text: '/${p.unitText}  '),
                      TextSpan(
                        text: out ? 'หมด' : 'เหลือ ${qty(p.stock)}',
                        style: TextStyle(color: out ? danger : (p.isLow ? warn : muted)),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 14, color: muted, fontFeatures: tabular),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Container(
      color: inCart != null ? brandSoft : null,
      padding: const EdgeInsets.only(left: 16, right: 4),
      constraints: const BoxConstraints(minHeight: 60),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: out ? null : () => tapProduct(p),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: info),
            ),
          ),
          if (inCart != null) ...[
            IconButton(
              onPressed: () => setQty(p, inCart - _step(p)),
              icon: const Icon(Icons.remove, color: brand),
              tooltip: 'ลด',
            ),
            InkWell(
              onTap: p.isKg ? () => _weigh(p) : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 32),
                child: Text(
                  qty(inCart),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: tabular),
                ),
              ),
            ),
            IconButton(
              onPressed: () => setQty(p, inCart + _step(p)),
              icon: const Icon(Icons.add, color: brand),
              tooltip: 'เพิ่ม',
            ),
          ] else
            IconButton(
              onPressed: out ? null : () => tapProduct(p),
              icon: Icon(Icons.add, size: 30, color: out ? line : brand),
              tooltip: 'เพิ่ม ${p.name}',
            ),
        ],
      ),
    );
  }
}

class _CartSheet extends StatefulWidget {
  final List<(Product, double)> Function() lines;
  final void Function(Product) onRemove;
  final void Function(double total) onSaved;
  final VoidCallback onFailed;
  const _CartSheet({required this.lines, required this.onRemove, required this.onSaved, required this.onFailed});
  @override
  State<_CartSheet> createState() => _CartSheetState();
}

class _CartSheetState extends State<_CartSheet> {
  String payment = 'cash';
  final discount = TextEditingController();
  final received = TextEditingController();
  bool saving = false;

  @override
  void dispose() {
    discount.dispose();
    received.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.lines();
    final subtotal = lines.fold(0.0, (s, l) => s + lineTotal(l.$1.price, l.$2));
    final disc = round2((parseNum(discount.text) ?? 0).clamp(0, double.infinity));
    final total = round2((subtotal - disc).clamp(0, double.infinity));
    final got = parseNum(received.text) ?? 0;
    final change = round2(got - total);

    Widget sumRow(String l, String v, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: DefaultTextStyle.merge(
        style: (style ?? const TextStyle(color: muted)).copyWith(fontFeatures: tabular),
        child: Row(children: [Text(l), const Spacer(), Text(v)]),
      ),
    );

    return SheetFrame(
      title: 'รายการขาย',
      footer: FilledButton(
        onPressed: saving || lines.isEmpty
            ? null
            : () async {
                setState(() => saving = true);
                try {
                  final t = await checkout(
                    [
                      for (final (p, q) in lines) {'product_id': p.id, 'quantity': q},
                    ],
                    payment,
                    disc,
                  );
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  widget.onSaved(t);
                } catch (e) {
                  if (!context.mounted) return;
                  setState(() => saving = false);
                  toast(context, 'บันทึกไม่สำเร็จ: ${errorText(e)}', error: true);
                  widget.onFailed();
                }
              },
        style: FilledButton.styleFrom(textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        child: Text(saving ? 'กำลังบันทึก…' : 'บันทึกการขาย ${baht(total)}'),
      ),
      body: lines.isEmpty
          ? const EmptyText('ยังไม่มีสินค้า')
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
                              '${qty(q)} ${p.unitText} × ${baht(p.price)}',
                              style: const TextStyle(fontSize: 14, color: muted),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        baht(lineTotal(p.price, q)),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: tabular),
                      ),
                      IconButton(
                        onPressed: () {
                          widget.onRemove(p);
                          setState(() {});
                        },
                        icon: const Icon(Icons.delete_outline, color: faint),
                        tooltip: 'ลบ ${p.name}',
                      ),
                    ],
                  ),
                  const Divider(),
                ],
                const SizedBox(height: 14),
                ChoiceGrid<String>(
                  items: [for (final e in paymentLabels.entries) (e.key, e.value)],
                  selected: payment,
                  onTap: (v) => setState(() => payment = v),
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Labeled('ส่วนลด (บาท)', NumField(discount, hint: '0', onChanged: (_) => setState(() {}))),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: payment == 'cash'
                          ? Labeled('รับเงินมา (บาท)', NumField(received, hint: '0', onChanged: (_) => setState(() {})))
                          : const SizedBox(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.only(top: 10),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: ink, width: 2)),
                  ),
                  child: Column(
                    children: [
                      sumRow('รวม', baht(subtotal)),
                      if (disc > 0) sumRow('ส่วนลด', '-${baht(disc)}'),
                      sumRow(
                        'ยอดสุทธิ',
                        baht(total),
                        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: ink),
                      ),
                      if (payment == 'cash' && got > 0)
                        sumRow(
                          change < 0 ? 'ยังขาด' : 'เงินทอน',
                          baht(change.abs()),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: change < 0 ? danger : brand,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _WeightSheet extends StatefulWidget {
  final Product product;
  final double current;
  const _WeightSheet({required this.product, required this.current});
  @override
  State<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends State<_WeightSheet> {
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
    return SheetFrame(
      title: p.name,
      footer: FilledButton(
        onPressed: v < 0 ? null : () => Navigator.pop(context, v),
        child: Text(v > 0 ? 'ใส่ ${qty(v)} กก. · ${baht(lineTotal(p.price, v))}' : 'เอาออก'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${baht(p.price)}/กก. · เหลือ ${qty(p.stock)} กก.', style: const TextStyle(color: muted, fontSize: 14)),
          const SizedBox(height: 10),
          NumField(c, hint: 'น้ำหนัก (กก.)', autofocus: true, fontSize: 24, onChanged: (_) => setState(() {})),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final w in [0.25, 0.5, 1.0, 2.0])
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: w == 0.25 ? 0 : 6),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: line),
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
