import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../ui.dart';
import 'batch.dart';
import 'buy.dart';
import 'image_pick.dart';
import 'moves.dart';
import 'report.dart';

/// The stock tab: products, movement history, buy list and monthly report.
class StockSection extends StatefulWidget {
  final ProductStore store;
  const StockSection({super.key, required this.store});
  @override
  State<StockSection> createState() => _StockSectionState();
}

class _StockSectionState extends State<StockSection> {
  int sub = 0;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_changed);
  }

  @override
  void dispose() {
    widget.store.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final toBuy = widget.store.products.where((p) => p.isOut || p.isLow).length;
    final tabs = <(int, String)>[
      (0, 'สินค้า'),
      if (me!.canViewHistory) (1, 'ประวัติ'),
      if (me!.canViewHistory) (2, toBuy > 0 ? 'ต้องซื้อ $toBuy' : 'ต้องซื้อ'),
      if (me!.canViewReports) (3, 'รายงาน'),
    ];
    if (!tabs.any((t) => t.$1 == sub)) sub = 0;
    return Column(
      children: [
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          child: TextTabs<int>(
            expand: true,
            fontSize: 15,
            items: tabs,
            selected: sub,
            colorOf: (k) => k == 2 && toBuy > 0 && sub != 2 ? warn : null,
            onTap: (k) => setState(() => sub = k),
          ),
        ),
        Expanded(
          child: switch (sub) {
            0 => ProductsTab(store: widget.store),
            1 => const MovesTab(),
            2 => BuyTab(store: widget.store),
            _ => const ReportTab(),
          },
        ),
      ],
    );
  }
}

enum _Filter { all, low, out, hidden }

enum _Sort { name, least, value }

const _sortLabels = {_Sort.name: 'เรียงตามหมวด', _Sort.least: 'เหลือน้อยก่อน', _Sort.value: 'มูลค่าสูงก่อน'};

class ProductsTab extends StatefulWidget {
  final ProductStore store;
  const ProductsTab({super.key, required this.store});
  @override
  State<ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends State<ProductsTab> {
  final search = TextEditingController();
  _Filter filter = _Filter.all;
  String? category;
  _Sort sort = _Sort.name;
  List<Product>? hidden;

  ProductStore get store => widget.store;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _loadHidden() async {
    try {
      final h = await listHiddenProducts();
      if (mounted) setState(() => hidden = h);
    } catch (e) {
      if (mounted) {
        setState(() => hidden = []);
        toast(context, 'โหลดสินค้าที่เลิกขายไม่สำเร็จ: ${errorText(e)}', error: true);
      }
    }
  }

  void _done(String msg) {
    toast(context, msg);
    store.refresh();
    if (hidden != null) _loadHidden();
  }

  void _error(String msg) => toast(context, msg, error: true);

  @override
  Widget build(BuildContext context) {
    final products = store.products;
    final cats = store.categories;
    final low = products.where((p) => p.isLow).length;
    final out = products.where((p) => p.isOut).length;
    final value = products.fold(0.0, (s, p) => s + (p.stock > 0 ? p.stock : 0) * p.costPrice);

    final q = search.text.trim().toLowerCase();
    final base = filter == _Filter.hidden ? (hidden ?? const <Product>[]) : products;
    double val(Product p) => (p.stock > 0 ? p.stock : 0) * p.costPrice;
    final shown =
        base
            .where(
              (p) =>
                  switch (filter) {
                    _Filter.low => p.isLow,
                    _Filter.out => p.isOut,
                    _ => true,
                  } &&
                  (category == null || p.category == category) &&
                  (q.isEmpty || p.name.toLowerCase().contains(q) || (p.sku ?? '').toLowerCase().contains(q)),
            )
            .toList()
          ..sort(
            (a, b) => switch (sort) {
              _Sort.least => (a.stock / (a.lowAt < 1 ? 1 : a.lowAt)).compareTo(b.stock / (b.lowAt < 1 ? 1 : b.lowAt)),
              _Sort.value => val(b).compareTo(val(a)),
              _Sort.name =>
                a.category.compareTo(b.category) != 0 ? a.category.compareTo(b.category) : a.name.compareTo(b.name),
            },
          );
    final grouped = sort == _Sort.name && category == null;
    final withImages = shown.any((p) => p.imageUrl != null);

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
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(hintText: 'ค้นหาชื่อ / รหัส'),
                      ),
                    ),
                    if (me!.canReceive)
                      TextButton(
                        onPressed: () => openSheet(
                          context,
                          (_) => BatchReceiveSheet(products: products, onDone: _done, onError: _error),
                        ),
                        child: const Text(
                          'รับเข้า',
                          style: TextStyle(color: brand, fontWeight: FontWeight.w600),
                        ),
                      ),
                    if (me!.canEditProducts)
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 46),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => openSheet(
                          context,
                          (_) => SheetFrame(
                            title: 'เพิ่มสินค้า',
                            body: ProductForm(
                              categories: cats,
                              defaultCategory: category ?? '',
                              onSaved: () {
                                Navigator.pop(context);
                                _done('เพิ่มสินค้าแล้ว');
                              },
                              onError: _error,
                            ),
                          ),
                        ),
                        child: const Text('เพิ่ม'),
                      ),
                  ],
                ),
              ),
              TextTabs<_Filter>(
                items: [
                  (_Filter.all, 'ทั้งหมด ${products.length}'),
                  (_Filter.low, 'ใกล้หมด $low'),
                  (_Filter.out, 'หมด $out'),
                  if (me!.canEditProducts) (_Filter.hidden, hidden == null ? 'เลิกขาย' : 'เลิกขาย ${hidden!.length}'),
                ],
                selected: filter,
                colorOf: (k) => k == _Filter.out && out > 0 ? danger : (k == _Filter.low && low > 0 ? warn : null),
                onTap: (k) {
                  setState(() => filter = k);
                  if (k == _Filter.hidden && hidden == null) _loadHidden();
                },
              ),
              if (cats.length > 1)
                TextTabs<String?>(
                  items: [(null, 'ทุกหมวด'), for (final c in cats) (c, c)],
                  selected: category,
                  onTap: (c) => setState(() => category = c),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: brand,
            onRefresh: () async {
              await store.refresh();
              if (hidden != null) await _loadHidden();
            },
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 16, right: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: !me!.canSeeCost
                            ? const SizedBox()
                            : Text.rich(
                                TextSpan(
                                  text: 'มูลค่าสต็อก (ทุน) ',
                                  children: [
                                    TextSpan(
                                      text: baht(value),
                                      style: const TextStyle(color: ink, fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                                style: const TextStyle(fontSize: 14, color: muted, fontFeatures: tabular),
                              ),
                      ),
                      if (category != null && me!.canEditProducts)
                        TextButton(
                          child: const Text('แก้ชื่อ', style: TextStyle(color: muted, fontSize: 14)),
                          onPressed: () async {
                            final newName = await openSheet<String>(context, (_) => _RenameCategory(name: category!));
                            if (newName != null) {
                              setState(() => category = newName);
                              _done('ย้ายไปหมวด "$newName" แล้ว');
                            }
                          },
                        ),
                      PopupMenuButton<_Sort>(
                        initialValue: sort,
                        onSelected: (s) => setState(() => sort = s),
                        itemBuilder: (_) => [
                          for (final e in _sortLabels.entries)
                            if (e.key != _Sort.value || me!.canSeeCost)
                              PopupMenuItem(value: e.key, child: Text(e.value)),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                          child: Row(
                            children: [
                              Text(
                                _sortLabels[sort]!,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                              ),
                              const Glyph(' ▾', size: 14, color: muted),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                if (store.loading || (filter == _Filter.hidden && hidden == null))
                  const LoadingRows()
                else if (shown.isEmpty)
                  EmptyText(
                    filter == _Filter.hidden
                        ? 'ไม่มีสินค้าที่เลิกขาย'
                        : products.isEmpty
                        ? 'ยังไม่มีสินค้า กด "เพิ่ม" เพื่อเริ่ม'
                        : 'ไม่พบสินค้า',
                  )
                else
                  for (var k = 0; k < shown.length; k++) ...[
                    if (grouped && (k == 0 || shown[k - 1].category != shown[k].category))
                      GroupLabel(shown[k].category),
                    _row(shown[k], grouped, withImages),
                    const Divider(),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(Product p, bool grouped, bool withImages) {
    final sub = [
      if (!grouped) p.category,
      '${baht(p.price)}/${p.unitText}',
      if (p.sku != null && p.sku!.isNotEmpty) p.sku!,
    ];
    return InkWell(
      onTap: () => openSheet(
        context,
        (_) => ProductSheet(product: p, categories: store.categories, onDone: _done, onError: _error),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (withImages) ...[ProductThumb(p.imageUrl), const SizedBox(width: 12)],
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
                  Text(
                    sub.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, color: muted),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text.rich(
                  TextSpan(
                    text: qty(p.stock),
                    children: [
                      TextSpan(
                        text: ' ${p.unitText}',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: muted),
                      ),
                    ],
                  ),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: stockColor(p),
                    fontFeatures: tabular,
                  ),
                ),
                if (p.isActive && (p.isOut || p.isLow))
                  Text(p.isOut ? 'หมดแล้ว' : 'ใกล้หมด', style: TextStyle(fontSize: 12, color: stockColor(p))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RenameCategory extends StatefulWidget {
  final String name;
  const _RenameCategory({required this.name});
  @override
  State<_RenameCategory> createState() => _RenameCategoryState();
}

class _RenameCategoryState extends State<_RenameCategory> {
  late final c = TextEditingController(text: widget.name);
  bool busy = false;

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = c.text.trim();
    return SheetFrame(
      title: 'แก้ชื่อหมวด "${widget.name}"',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(controller: c, autofocus: true, onChanged: (_) => setState(() {})),
          const SizedBox(height: 8),
          const Text(
            'ใส่ชื่อหมวดที่มีอยู่แล้วเพื่อรวมสองหมวดเข้าด้วยกัน',
            style: TextStyle(fontSize: 14, color: muted),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy || v.isEmpty || v == widget.name
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await renameCategory(widget.name, v);
                      if (context.mounted) Navigator.pop(context, v);
                    } catch (e) {
                      if (!context.mounted) return;
                      setState(() => busy = false);
                      toast(context, errorText(e), error: true);
                    }
                  },
            child: const Text('บันทึก'),
          ),
        ],
      ),
    );
  }
}

enum _Tab { receive, remove, count, history, edit }

const _tabLabels = {
  _Tab.receive: 'รับเข้า',
  _Tab.remove: 'เอาออก',
  _Tab.count: 'นับ',
  _Tab.history: 'ประวัติ',
  _Tab.edit: 'แก้ไข',
};

/// Everything about one product: receive, remove, count, history, edit.
class ProductSheet extends StatefulWidget {
  final Product product;
  final List<String> categories;
  final ValueChanged<String> onDone;
  final ValueChanged<String> onError;
  const ProductSheet({
    super.key,
    required this.product,
    required this.categories,
    required this.onDone,
    required this.onError,
  });
  @override
  State<ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<ProductSheet> {
  /// What this person may do with the product.
  List<_Tab> get allowed => [
    if (p.isActive && me!.canReceive) _Tab.receive,
    if (p.isActive && me!.canAdjust) _Tab.remove,
    if (p.isActive && me!.canAdjust) _Tab.count,
    if (me!.canViewHistory) _Tab.history,
    if (p.isActive && me!.canEditProducts) _Tab.edit,
  ];
  late _Tab? tab = allowed.firstOrNull;
  final amount = TextEditingController();
  final cost = TextEditingController();
  final note = TextEditingController();
  String reason = 'waste';
  bool busy = false;
  late String? imageUrl = widget.product.imageUrl;

  Product get p => widget.product;

  @override
  void dispose() {
    amount.dispose();
    cost.dispose();
    note.dispose();
    super.dispose();
  }

  String? get noteText => note.text.trim().isEmpty ? null : note.text.trim();

  Future<void> run(Future<void> Function() fn, String msg, {bool close = true}) async {
    setState(() => busy = true);
    try {
      await fn();
      if (!mounted) return;
      if (close) Navigator.pop(context);
      widget.onDone(msg);
    } catch (e) {
      widget.onError(errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = p.unitText;
    final tabs = allowed;
    final v = parseNum(amount.text);

    final body = <Widget>[
      Row(
        children: [
          if (imageUrl != null) ...[ProductThumb(imageUrl, size: 56), const SizedBox(width: 12)],
          Expanded(
            child: Text.rich(
              TextSpan(
                text: 'คงเหลือ ',
                children: [
                  TextSpan(
                    text: qty(p.stock),
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: ink),
                  ),
                  TextSpan(text: ' $unit   '),
                  TextSpan(
                    text: me!.canSeeCost
                        ? 'ทุน ${baht(p.costPrice)} · ขาย ${baht(p.price)} · เตือนที่ ${qty(p.lowAt)}'
                        : 'ขาย ${baht(p.price)} · เตือนที่ ${qty(p.lowAt)}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
              style: const TextStyle(color: muted, fontFeatures: tabular),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (!p.isActive && me!.canEditProducts) ...[
        FilledButton(
          onPressed: busy ? null : () => run(() => restoreProduct(p.id), 'นำกลับมาขายแล้ว'),
          child: const Text('นำกลับมาขาย'),
        ),
        const SizedBox(height: 12),
      ],
      if (tabs.length > 1) ...[
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: line)),
          ),
          child: TextTabs<_Tab>(
            expand: true,
            fontSize: 15,
            items: [for (final t in tabs) (t, _tabLabels[t]!)],
            selected: tab!,
            onTap: (t) => setState(() {
              tab = t;
              amount.clear();
              note.clear();
            }),
          ),
        ),
        const SizedBox(height: 14),
      ],
    ];

    switch (tab) {
      case null:
        break;
      case _Tab.receive:
        body.addAll([
          Labeled(
            'จำนวนที่รับเข้า ($unit)',
            NumField(amount, autofocus: true, fontSize: 20, onChanged: (_) => setState(() {})),
          ),
          const SizedBox(height: 10),
          Labeled('ราคาทุนใหม่ต่อ$unit (ไม่ใส่ = ใช้ ${baht(p.costPrice)})', NumField(cost)),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            decoration: const InputDecoration(hintText: 'หมายเหตุ เช่น ซื้อจากแม็คโคร'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy || !(v != null && v > 0)
                ? null
                : () => run(() => receiveStock(p.id, v, parseNum(cost.text), noteText), 'รับเข้า ${qty(v)} $unit แล้ว'),
            child: Text(v != null && v > 0 ? 'รับเข้า · คงเหลือจะเป็น ${qty(p.stock + v)} $unit' : 'รับเข้า'),
          ),
        ]);
      case _Tab.remove:
        final tooMany = v != null && v > p.stock;
        body.addAll([
          ChoiceGrid<String>(
            items: [for (final r in removeReasons) (r, moveLabels[r]!)],
            selected: reason,
            color: danger,
            onTap: (r) => setState(() => reason = r),
          ),
          const SizedBox(height: 10),
          Labeled('จำนวนที่เอาออก ($unit)', NumField(amount, fontSize: 20, onChanged: (_) => setState(() {}))),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            decoration: const InputDecoration(hintText: 'หมายเหตุ เช่น หมดอายุ 5 ธ.ค.'),
          ),
          if (v != null && v > 0) ...[
            const SizedBox(height: 8),
            Text(
              tooMany
                  ? 'มีไม่พอ เหลือแค่ ${qty(p.stock)} $unit'
                  : 'มูลค่าทุน ${baht(v * p.costPrice)} · คงเหลือจะเป็น ${qty(p.stock - v)} $unit',
              style: TextStyle(fontSize: 14, color: tooMany ? danger : muted),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: danger,
              disabledBackgroundColor: danger.withValues(alpha: 0.35),
            ),
            onPressed: busy || !(v != null && v > 0) || tooMany
                ? null
                : () => run(
                    () => removeStock(p.id, v, reason, noteText),
                    'เอาออก ${qty(v)} $unit (${moveLabels[reason]}) แล้ว',
                  ),
            child: Text('เอาออก · ${moveLabels[reason]}'),
          ),
        ]);
      case _Tab.count:
        body.addAll([
          Labeled(
            'นับได้จริง ($unit)',
            NumField(amount, autofocus: true, fontSize: 20, onChanged: (_) => setState(() {})),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: note,
            decoration: const InputDecoration(hintText: 'หมายเหตุ เช่น นับประจำเดือน'),
          ),
          if (v != null && v >= 0) ...[
            const SizedBox(height: 8),
            Text(
              v == p.stock ? 'ตรงกับในระบบ' : '${v < p.stock ? 'ขาด' : 'เกิน'} ${qty((v - p.stock).abs())} $unit',
              style: TextStyle(fontSize: 14, color: v < p.stock ? danger : brand),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy || !(v != null && v >= 0)
                ? null
                : () => run(() => adjustStock(p.id, v, noteText), 'บันทึกยอดนับแล้ว'),
            child: const Text('บันทึกยอดนับ'),
          ),
        ]);
      case _Tab.history:
        body.add(_History(product: p, onError: widget.onError));
      case _Tab.edit:
        body.addAll([
          PhotoPicker(
            url: imageUrl,
            busy: busy,
            onError: widget.onError,
            onPick: (b) => run(
              () async {
                final u = await setProductImage(p.id, b, imageUrl);
                if (mounted) setState(() => imageUrl = u);
              },
              'บันทึกรูปแล้ว',
              close: false,
            ),
            onRemove: () => run(
              () async {
                await removeProductImage(p.id, imageUrl);
                if (mounted) setState(() => imageUrl = null);
              },
              'ลบรูปแล้ว',
              close: false,
            ),
          ),
          const SizedBox(height: 14),
          ProductForm(
            product: p,
            categories: widget.categories,
            onSaved: () {
              Navigator.pop(context);
              widget.onDone('บันทึกแล้ว');
            },
            onError: widget.onError,
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    final ok = await confirm(
                      context,
                      'เลิกขาย "${p.name}"? ประวัติยังอยู่ครบ และนำกลับมาขายได้จากแถบ "เลิกขาย"',
                      ok: 'เลิกขาย',
                      destructive: true,
                    );
                    if (ok) run(() => archiveProduct(p.id), 'ย้ายไปเลิกขายแล้ว');
                  },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'เลิกขายสินค้านี้',
                style: TextStyle(color: danger, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ]);
    }

    return SheetFrame(
      title: p.name,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
    );
  }
}

class _History extends StatefulWidget {
  final Product product;
  final ValueChanged<String> onError;
  const _History({required this.product, required this.onError});
  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  List<StockMove>? moves;

  @override
  void initState() {
    super.initState();
    productMoves(widget.product.id)
        .then((m) {
          if (mounted) setState(() => moves = m);
        })
        .catchError((Object e) {
          if (mounted) setState(() => moves = []);
          widget.onError(errorText(e));
        });
  }

  @override
  Widget build(BuildContext context) {
    final m = moves;
    if (m == null) return const LoadingRows(count: 4);
    if (m.isEmpty) return const EmptyText('ยังไม่มีความเคลื่อนไหว');
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: -16),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      child: Column(
        children: [
          for (final x in m) ...[MoveTile(x, unit: widget.product.unitText), const Divider()],
        ],
      ),
    );
  }
}

/// Add a new product or edit one.
class ProductForm extends StatefulWidget {
  final Product? product;
  final List<String> categories;
  final String defaultCategory;
  final VoidCallback onSaved;
  final ValueChanged<String> onError;
  const ProductForm({
    super.key,
    this.product,
    required this.categories,
    this.defaultCategory = '',
    required this.onSaved,
    required this.onError,
  });
  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  Product? get p => widget.product;
  late final name = TextEditingController(text: p?.name ?? '');
  late final category = TextEditingController(text: p?.category ?? widget.defaultCategory);
  late String unit = p?.unit ?? 'item';
  late final price = TextEditingController(text: p == null ? '' : qty(p!.price).replaceAll(',', ''));
  late final cost = TextEditingController(text: p == null ? '' : qty(p!.costPrice).replaceAll(',', ''));
  late final lowAt = TextEditingController(text: p == null ? '5' : qty(p!.lowAt).replaceAll(',', ''));
  late final sku = TextEditingController(text: p?.sku ?? '');
  final initial = TextEditingController();
  late bool vatExempt = p?.vatExempt ?? false;
  Uint8List? photo;
  bool busy = false;

  @override
  void dispose() {
    for (final c in [name, category, price, cost, lowAt, sku, initial]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    final pr = parseNum(price.text);
    if (name.text.trim().isEmpty || pr == null) {
      widget.onError('ใส่ชื่อสินค้าและราคาขาย');
      return;
    }
    setState(() => busy = true);
    try {
      final id = await saveProduct(
        id: p?.id,
        name: name.text.trim(),
        category: category.text.trim(),
        unit: unit,
        price: pr,
        cost: parseNum(cost.text) ?? 0,
        lowAt: parseNum(lowAt.text) ?? 0,
        sku: sku.text.trim().isEmpty ? null : sku.text.trim(),
        initialStock: parseNum(initial.text) ?? 0,
        // only shops with VAT see the switch; others leave it as it is
        vatExempt: me?.receipt.vatRegistered == true ? vatExempt : null,
      );
      if (photo != null) {
        try {
          await setProductImage(id, photo!, null);
        } catch (e) {
          widget.onError('บันทึกสินค้าแล้ว แต่อัปโหลดรูปไม่สำเร็จ: ${errorText(e)}');
        }
      }
      widget.onSaved();
    } catch (e) {
      widget.onError(errorText(e));
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pr = parseNum(price.text);
    final c = parseNum(cost.text) ?? 0;
    final margin = pr != null && pr > 0 ? ((pr - c) / pr * 100).round() : null;
    const gap = SizedBox(height: 10);
    Widget two(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 8),
        Expanded(child: b),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p == null) ...[
          PhotoPicker(
            bytes: photo,
            onPick: (b) => setState(() => photo = b),
            onRemove: () => setState(() => photo = null),
            onError: widget.onError,
          ),
          gap,
        ],
        TextField(
          controller: name,
          decoration: const InputDecoration(hintText: 'ชื่อสินค้า'),
        ),
        gap,
        two(
          Autocomplete<String>(
            initialValue: category.value,
            optionsBuilder: (v) => widget.categories.where((x) => x.contains(v.text) && x != v.text),
            onSelected: (v) => category.text = v,
            fieldViewBuilder: (ctx, ctl, focus, onSubmit) => TextField(
              controller: ctl,
              focusNode: focus,
              onChanged: (v) => category.text = v,
              decoration: const InputDecoration(hintText: 'หมวด เช่น เครื่องดื่ม'),
            ),
          ),
          DropdownButtonFormField<String>(
            icon: const Glyph('▾', size: 14, color: muted),
            initialValue: unit,
            decoration: const InputDecoration(),
            items: [
              for (final e in unitLabels.entries) DropdownMenuItem(value: e.key, child: Text('ขายเป็น${e.value}')),
            ],
            onChanged: (v) => setState(() => unit = v ?? unit),
          ),
        ),
        gap,
        two(
          Labeled('ราคาขาย', NumField(price, onChanged: (_) => setState(() {}))),
          Labeled('ราคาทุน', NumField(cost, onChanged: (_) => setState(() {}))),
        ),
        if (margin != null) ...[
          const SizedBox(height: 6),
          Text('กำไรต่อหน่วย ${baht(pr! - c)} ($margin%)', style: const TextStyle(fontSize: 14, color: muted)),
        ],
        gap,
        if (p == null) ...[
          two(Labeled('สต็อกตอนนี้', NumField(initial, hint: '0')), Labeled('เตือนเมื่อเหลือ', NumField(lowAt))),
          gap,
          Labeled(
            'รหัส/บาร์โค้ด',
            TextField(
              controller: sku,
              decoration: const InputDecoration(hintText: 'ไม่บังคับ'),
            ),
          ),
        ] else
          two(
            Labeled('เตือนเมื่อเหลือ', NumField(lowAt)),
            Labeled(
              'รหัส/บาร์โค้ด',
              TextField(
                controller: sku,
                decoration: const InputDecoration(hintText: 'ไม่บังคับ'),
              ),
            ),
          ),
        if (me?.receipt.vatRegistered == true) ...[
          gap,
          InkWell(
            onTap: () => setState(() => vatExempt = !vatExempt),
            child: Row(
              children: [
                Checkbox(value: vatExempt, onChanged: (v) => setState(() => vatExempt = v ?? false)),
                const Expanded(child: Text('สินค้ายกเว้น VAT (เช่น ผักสด ไข่ ข้าวสาร)')),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'กำลังบันทึก…' : 'บันทึก')),
      ],
    );
  }
}
