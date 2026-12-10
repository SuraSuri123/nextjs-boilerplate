import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../ui.dart';

class _Line {
  final Product product;
  final TextEditingController quantity;
  final TextEditingController cost = TextEditingController();
  _Line(this.product, double q) : quantity = TextEditingController(text: q > 0 ? qty(q).replaceAll(',', '') : '');
}

/// Receive many products in one go: one shopping trip or one delivery.
class BatchReceiveSheet extends StatefulWidget {
  final List<Product> products;
  final List<(Product, double)> initial;
  final ValueChanged<String> onDone;
  final ValueChanged<String> onError;
  const BatchReceiveSheet({
    super.key,
    required this.products,
    this.initial = const [],
    required this.onDone,
    required this.onError,
  });
  @override
  State<BatchReceiveSheet> createState() => _BatchReceiveSheetState();
}

class _BatchReceiveSheetState extends State<BatchReceiveSheet> {
  late final lines = [for (final (p, q) in widget.initial) _Line(p, q)];
  final search = TextEditingController();
  final note = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    for (final l in lines) {
      l.quantity.dispose();
      l.cost.dispose();
    }
    search.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    final taken = {for (final l in lines) l.product.id};
    final matches = q.isEmpty
        ? const <Product>[]
        : widget.products
              .where(
                (p) => !taken.contains(p.id) && (p.name.toLowerCase().contains(q) || (p.sku ?? '').toLowerCase() == q),
              )
              .take(6)
              .toList();
    final valid = lines.where((l) => (parseNum(l.quantity.text) ?? 0) > 0).toList();
    final total = valid.fold(
      0.0,
      (s, l) => s + (parseNum(l.cost.text) ?? l.product.costPrice) * parseNum(l.quantity.text)!,
    );

    return SheetFrame(
      title: 'รับของเข้าหลายรายการ',
      footer: FilledButton(
        onPressed: busy || valid.isEmpty
            ? null
            : () async {
                setState(() => busy = true);
                try {
                  final count = await receiveStockBatch([
                    for (final l in valid)
                      {
                        'product_id': l.product.id,
                        'quantity': parseNum(l.quantity.text),
                        'unit_cost': parseNum(l.cost.text),
                      },
                  ], note.text.trim().isEmpty ? null : note.text.trim());
                  if (!context.mounted) return;
                  Navigator.pop(context);
                  widget.onDone('รับเข้า $count รายการแล้ว');
                } catch (e) {
                  if (mounted) setState(() => busy = false);
                  widget.onError(errorText(e));
                }
              },
        child: Text(valid.isEmpty ? 'รับเข้า' : 'รับเข้า ${valid.length} รายการ · ทุน ${baht(total)}'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'ค้นหาสินค้าที่จะรับเข้า',
              prefixIcon: Icon(Icons.search, color: faint),
            ),
          ),
          for (final p in matches)
            InkWell(
              onTap: () => setState(() {
                lines.add(_Line(p, 0));
                search.clear();
              }),
              child: Container(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: line)),
                ),
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                child: Row(
                  children: [
                    const Icon(Icons.add, color: brand, size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(p.name)),
                    Text('เหลือ ${qty(p.stock)} ${p.unitText}', style: const TextStyle(fontSize: 13, color: muted)),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          if (lines.isEmpty)
            const EmptyText('ค้นหาแล้วแตะสินค้าเพื่อเพิ่มลงรายการ')
          else ...[
            const Row(
              children: [
                Expanded(child: SizedBox()),
                SizedBox(
                  width: 72,
                  child: Text('จำนวน', style: TextStyle(fontSize: 12, color: muted)),
                ),
                SizedBox(width: 6),
                SizedBox(
                  width: 80,
                  child: Text('ทุน/หน่วย', style: TextStyle(fontSize: 12, color: muted)),
                ),
                SizedBox(width: 40),
              ],
            ),
            for (final l in lines)
              Container(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: line)),
                ),
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.product.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'เหลือ ${qty(l.product.stock)} ${l.product.unitText}',
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 72,
                      child: NumField(l.quantity, align: TextAlign.end, onChanged: (_) => setState(() {})),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 80,
                      child: TextField(
                        controller: l.cost,
                        textAlign: TextAlign.end,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(hintText: qty(l.product.costPrice)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'เอาออกจากรายการ',
                      icon: const Icon(Icons.delete_outline, color: faint),
                      onPressed: () => setState(() => lines.remove(l)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            TextField(
              controller: note,
              decoration: const InputDecoration(hintText: 'หมายเหตุ เช่น ซื้อจากแม็คโคร'),
            ),
            const SizedBox(height: 4),
            const Text('ช่องทุนว่าง = ใช้ราคาทุนเดิม', style: TextStyle(fontSize: 12, color: muted)),
          ],
        ],
      ),
    );
  }
}
