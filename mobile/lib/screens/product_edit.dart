// Add or edit one product on a page of its own, in three parts: what it is
// and its price, its stock, and how its button looks on the sell screen.

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../ui.dart';
import 'image_pick.dart';
import 'scan.dart';

/// Opens the page. Returns a message for the list ("บันทึกแล้ว") or null.
Future<String?> openProductEdit(
  BuildContext context, {
  Product? product,
  required List<String> categories,
  String defaultCategory = '',
  String? barcode,
}) => Navigator.of(context).push(
  MaterialPageRoute<String>(
    builder: (_) => ProductEditScreen(
      product: product,
      categories: categories,
      defaultCategory: defaultCategory,
      initialBarcode: barcode,
    ),
  ),
);

class ProductEditScreen extends StatefulWidget {
  final Product? product;
  final List<String> categories;
  final String defaultCategory;

  /// A new product's barcode, when it was just scanned.
  final String? initialBarcode;
  const ProductEditScreen({
    super.key,
    this.product,
    required this.categories,
    this.defaultCategory = '',
    this.initialBarcode,
  });
  @override
  State<ProductEditScreen> createState() => _ProductEditScreenState();
}

class _ProductEditScreenState extends State<ProductEditScreen> {
  Product? get p => widget.product;
  bool get isNew => p == null;

  String num(double v) => qty(v).replaceAll(',', '');

  late final name = TextEditingController(text: p?.name ?? '');
  late final category = TextEditingController(text: p?.category ?? widget.defaultCategory);
  late String unit = p?.unit ?? 'item';
  late final price = TextEditingController(text: p == null ? '' : num(p!.price));
  late final cost = TextEditingController(text: p == null ? '' : num(p!.costPrice));
  late final sku = TextEditingController(text: p?.sku ?? '');
  late final barcode = TextEditingController(text: p?.barcode ?? widget.initialBarcode ?? '');
  late bool vatExempt = p?.vatExempt ?? false;
  late bool track = p?.trackStock ?? true;
  late final stock = TextEditingController(text: p == null ? '' : num(p!.stock));
  late final lowAt = TextEditingController(text: p == null ? '5' : num(p!.lowAt));
  late String mode = p?.tileMode ?? 'color';
  late String? color = p?.tileColor;
  late String shape = p?.tileShape ?? 'square';

  /// Photo: a new one picked here, or the saved one removed. Sent on save.
  Uint8List? photo;
  bool photoRemoved = false;
  bool busy = false;

  String? get photoUrl => photoRemoved ? null : p?.imageUrl;
  bool get hasPhoto => photo != null || photoUrl != null;

  /// Stock can be typed here when adding, or by people who may count stock.
  bool get stockEditable => isNew || me!.canAdjust;

  @override
  void dispose() {
    for (final c in [name, category, price, cost, sku, barcode, stock, lowAt]) {
      c.dispose();
    }
    super.dispose();
  }

  void fail(String msg) => toast(context, msg, error: true);

  Future<void> save() async {
    final pr = parseNum(price.text);
    if (name.text.trim().isEmpty) return fail('ใส่ชื่อสินค้า');
    if (pr == null) return fail('ใส่ราคาขาย');
    final code = barcode.text.trim();
    if (code.isNotEmpty && !RegExp(r'^[0-9A-Za-z._-]{3,48}$').hasMatch(code)) {
      return fail('บาร์โค้ดต้องเป็นตัวเลขหรือตัวอักษรอังกฤษ 3-48 ตัว');
    }
    final counted = parseNum(stock.text);
    if (mode == 'image' && !hasPhoto) return fail('เลือกรูปสินค้า หรือเปลี่ยนเป็นสีและรูปทรง');
    setState(() => busy = true);
    var note = isNew ? 'เพิ่มสินค้าแล้ว' : 'บันทึกแล้ว';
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
        initialStock: isNew && track ? (counted ?? 0) : 0,
        // only shops with VAT see the switch; others leave it as it is
        vatExempt: me?.receipt.vatRegistered == true ? vatExempt : null,
        extra: {'barcode': code, 'track_stock': track, 'mode': mode, 'color': color ?? '', 'shape': shape},
      );
      // The rest is saved one by one; the product itself is already saved.
      try {
        if (!isNew && track && stockEditable && counted != null && counted != p!.stock) {
          await adjustStock(id, counted, 'แก้ในหน้าสินค้า');
        }
        if (photo != null) {
          await setProductImage(id, photo!, p?.imageUrl);
        } else if (photoRemoved && p?.imageUrl != null) {
          await removeProductImage(id, p!.imageUrl);
        }
      } catch (e) {
        note = 'บันทึกสินค้าแล้ว แต่บางส่วนไม่สำเร็จ: ${errorText(e)}';
      }
      if (mounted) Navigator.pop(context, note);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        fail(errorText(e));
      }
    }
  }

  Future<void> archive() async {
    final ok = await confirm(
      context,
      'ลบ "${p!.name}" ออกจากหน้าขาย? ประวัติการขายยังอยู่ครบ และนำกลับมาได้จากแถบ "เลิกขาย"',
      ok: 'ลบสินค้า',
      destructive: true,
    );
    if (!ok) return;
    setState(() => busy = true);
    try {
      await archiveProduct(p!.id);
      if (mounted) Navigator.pop(context, 'ลบสินค้าแล้ว (อยู่ในแถบเลิกขาย)');
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        fail(errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    Widget two(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b),
      ],
    );
    final pr = parseNum(price.text);
    final c = parseNum(cost.text) ?? 0;
    final margin = pr != null && pr > 0 ? ((pr - c) / pr * 100).round() : null;
    final u = unitLabel(unit);

    final main = _Section(
      children: [
        Labeled(
          'ชื่อสินค้า',
          TextField(
            controller: name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(hintText: 'เช่น น้ำดื่ม 600 มล.'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        gap,
        Labeled(
          'หมวด',
          Autocomplete<String>(
            initialValue: category.value,
            optionsBuilder: (v) => widget.categories.where((x) => x.contains(v.text) && x != v.text),
            onSelected: (v) => category.text = v,
            fieldViewBuilder: (ctx, ctl, focus, onSubmit) => TextField(
              controller: ctl,
              focusNode: focus,
              onChanged: (v) => category.text = v,
              decoration: const InputDecoration(hintText: 'เช่น เครื่องดื่ม (ไม่ใส่ = ทั่วไป)'),
            ),
          ),
        ),
        gap,
        Labeled(
          'ขายเป็น',
          ChoiceGrid<String>(
            columns: 3,
            items: const [('item', 'ชิ้น'), ('pack', 'แพ็ก'), ('kg', 'ชั่งน้ำหนัก')],
            selected: unit,
            color: brand,
            onTap: (v) => setState(() => unit = v),
          ),
        ),
        gap,
        two(
          Labeled('ราคาขาย (บาท/$u)', NumField(price, fontSize: 18, onChanged: (_) => setState(() {}))),
          Labeled('ต้นทุน (บาท/$u)', NumField(cost, fontSize: 18, onChanged: (_) => setState(() {}))),
        ),
        if (margin != null) ...[
          const SizedBox(height: 6),
          Text(
            'กำไร ${baht(pr! - c)} ต่อ$u ($margin%)',
            style: TextStyle(fontSize: 14, color: pr - c < 0 ? danger : muted),
          ),
        ],
        gap,
        Labeled(
          'บาร์โค้ด',
          TextField(
            controller: barcode,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              hintText: 'ไม่บังคับ',
              suffixIcon: TextButton(
                onPressed: () async {
                  final code = await scanOne(context);
                  if (code != null && mounted) setState(() => barcode.text = code);
                },
                child: Text('สแกน', style: TextStyle(color: brand, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
        ),
        gap,
        Labeled(
          'รหัสสินค้า (SKU)',
          TextField(
            controller: sku,
            decoration: const InputDecoration(hintText: 'ไม่บังคับ'),
          ),
        ),
        if (me?.receipt.vatRegistered == true) ...[
          const SizedBox(height: 6),
          _Toggle(
            label: 'สินค้ายกเว้น VAT',
            hint: 'เช่น ผักสด ไข่ ข้าวสาร',
            value: vatExempt,
            onChanged: (v) => setState(() => vatExempt = v),
          ),
        ],
      ],
    );

    final stockPart = _Section(
      title: 'คลังสินค้า',
      children: [
        _Toggle(
          label: 'นับสต็อกสินค้านี้',
          hint: track ? 'ขายแล้วตัดสต็อก เตือนเมื่อใกล้หมด' : 'ขายได้ไม่จำกัด ไม่ตัดสต็อก (เช่น ถุง น้ำแข็ง)',
          value: track,
          onChanged: (v) => setState(() => track = v),
        ),
        if (track) ...[
          gap,
          two(
            Labeled(
              isNew ? 'มีอยู่ตอนนี้ ($u)' : 'คงเหลือ ($u)',
              NumField(stock, hint: '0', enabled: stockEditable, fontSize: 18),
            ),
            Labeled('เตือนเมื่อเหลือ ($u)', NumField(lowAt, fontSize: 18)),
          ),
          if (!stockEditable) ...[
            const SizedBox(height: 6),
            Text('แก้ยอดคงเหลือได้เฉพาะคนที่มีสิทธิ์นับสต็อก', style: TextStyle(fontSize: 13, color: muted)),
          ] else if (!isNew) ...[
            const SizedBox(height: 6),
            Text('แก้ตัวเลขนี้ = บันทึกเป็นการนับสต็อก', style: TextStyle(fontSize: 13, color: muted)),
          ],
        ],
      ],
    );

    final tilePart = _Section(
      title: 'ปุ่มบนหน้าขาย',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 92,
              height: 92,
              child: mode == 'image' && hasPhoto
                  ? (photo != null ? Image.memory(photo!, fit: BoxFit.cover) : ProductThumb(photoUrl, size: 92))
                  : TileFace(
                      name: name.text.trim().isEmpty ? 'ชื่อสินค้า' : name.text.trim(),
                      color: color,
                      shape: shape,
                      fontSize: 13,
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: ChoiceGrid<String>(
                columns: 1,
                items: const [('color', 'สีและรูปทรง'), ('image', 'รูปภาพ')],
                selected: mode,
                color: brand,
                onTap: (v) => setState(() => mode = v),
              ),
            ),
          ],
        ),
        gap,
        if (mode == 'color') ...[
          Text('สี', style: TextStyle(fontSize: 13, color: muted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Swatch(
                fill: panel,
                label: 'ไม่มีสี',
                on: color == null,
                onTap: () => setState(() => color = null),
              ),
              for (final k in tileColors)
                _Swatch(
                  fill: tilePalette[k]!,
                  label: tileColorNames[k]!,
                  on: color == k,
                  onTap: () => setState(() => color = k),
                ),
            ],
          ),
          gap,
          Text('รูปทรง', style: TextStyle(fontSize: 13, color: muted)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in tileShapes)
                _ShapeChoice(
                  shape: k,
                  fill: tilePalette[color] ?? faint,
                  on: shape == k,
                  onTap: () => setState(() => shape = k),
                ),
            ],
          ),
        ] else
          PhotoPicker(
            url: photo == null ? photoUrl : null,
            bytes: photo,
            busy: busy,
            onError: fail,
            onPick: (b) => setState(() {
              photo = b;
              photoRemoved = false;
            }),
            onRemove: () => setState(() {
              photo = null;
              photoRemoved = true;
            }),
          ),
      ],
    );

    return PopScope(
      canPop: !busy,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: line)),
                ),
                padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'กลับ',
                      onPressed: busy ? null : () => Navigator.maybePop(context),
                      icon: const Glyph('‹', size: 32),
                    ),
                    Expanded(
                      child: Text(
                        isNew ? 'เพิ่มสินค้า' : 'แก้ไขสินค้า',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ),
                    TextButton(
                      onPressed: busy ? null : save,
                      child: Text(
                        busy ? 'กำลังบันทึก…' : 'บันทึก',
                        style: TextStyle(fontSize: 17, color: brand, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 680),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          main,
                          stockPart,
                          tilePart,
                          if (!isNew)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: danger,
                                  side: BorderSide(color: danger),
                                ),
                                onPressed: busy ? null : archive,
                                child: const Text('ลบสินค้า'),
                              ),
                            ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One part of the page: a pale band with a green heading.
class _Section extends StatelessWidget {
  final String? title;
  final List<Widget> children;
  const _Section({this.title, required this.children});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
    decoration: BoxDecoration(
      color: panel,
      border: Border.all(color: line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Text(
            title!,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: brand),
          ),
          const SizedBox(height: 10),
        ],
        ...children,
      ],
    ),
  );
}

/// A yes/no line with a switch at the end.
class _Toggle extends StatelessWidget {
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _Toggle({required this.label, this.hint, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => onChanged(!value),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                if (hint != null) Text(hint!, style: TextStyle(fontSize: 13, color: muted)),
              ],
            ),
          ),
          Switch(value: value, activeTrackColor: brand, onChanged: onChanged),
        ],
      ),
    ),
  );
}

class _Swatch extends StatelessWidget {
  final Color fill;
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Swatch({required this.fill, required this.label, required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    selected: on,
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: fill,
          border: Border.all(color: on ? ink : line, width: on ? 3 : 1),
        ),
        alignment: Alignment.center,
        child: on ? Glyph('✓', size: 22, color: fill.computeLuminance() > 0.5 ? ink : Colors.white) : null,
      ),
    ),
  );
}

class _ShapeChoice extends StatelessWidget {
  final String shape;
  final Color fill;
  final bool on;
  final VoidCallback onTap;
  const _ShapeChoice({required this.shape, required this.fill, required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
    label: tileShapeNames[shape],
    selected: on,
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          border: Border.all(color: on ? ink : line, width: on ? 3 : 1),
        ),
        child: ClipPath(
          clipper: TileClipper(shape),
          child: Container(color: fill),
        ),
      ),
    ),
  );
}
