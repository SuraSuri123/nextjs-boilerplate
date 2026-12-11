import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api.dart';
import '../format.dart';
import '../models.dart';
import '../ui.dart';
import 'batch.dart';

/// How much to buy: enough to reach twice the warning level.
double _suggest(Product p) {
  final v = (p.lowAt * 2 - p.stock).clamp(1, double.infinity).toDouble();
  return p.isKg ? (v * 10).round() / 10 : v.ceilToDouble();
}

/// Products that ran out or reached their warning level, with how much to buy.
class BuyTab extends StatefulWidget {
  final ProductStore store;
  const BuyTab({super.key, required this.store});
  @override
  State<BuyTab> createState() => _BuyTabState();
}

class _BuyTabState extends State<BuyTab> {
  final Map<int, TextEditingController> amounts = {};
  final Set<int> skip = {};

  @override
  void dispose() {
    for (final c in amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(Product p) =>
      amounts.putIfAbsent(p.id, () => TextEditingController(text: qty(_suggest(p)).replaceAll(',', '')));

  double _amount(Product p) => parseNum(_ctl(p).text) ?? 0;

  @override
  Widget build(BuildContext context) {
    final list = widget.store.products.where((p) => p.isOut || p.isLow).toList()
      ..sort(
        (a, b) => a.category.compareTo(b.category) != 0 ? a.category.compareTo(b.category) : a.stock.compareTo(b.stock),
      );
    final chosen = list.where((p) => !skip.contains(p.id) && _amount(p) > 0).toList();
    final cost = chosen.fold(0.0, (s, p) => s + _amount(p) * p.costPrice);

    Future<void> share() async {
      final text = [
        'รายการต้องซื้อ',
        for (final p in chosen) '- ${p.name} ${qty(_amount(p))} ${p.unitText}',
        'ทุนโดยประมาณ ${baht(cost)}',
      ].join('\n');
      try {
        await SharePlus.instance.share(ShareParams(text: text));
      } catch (_) {
        await Clipboard.setData(ClipboardData(text: text));
        if (context.mounted) toast(context, 'คัดลอกรายการแล้ว');
      }
    }

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            color: brand,
            onRefresh: widget.store.refresh,
            child: ListView(
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Text(
                    'สินค้าที่หมดหรือเหลือถึงจุดเตือน แนะนำให้ซื้อพอถึง 2 เท่าของจุดเตือน แก้จำนวนได้',
                    style: TextStyle(fontSize: 14, color: muted),
                  ),
                ),
                if (widget.store.loading)
                  const LoadingRows()
                else if (list.isEmpty)
                  const EmptyText('สต็อกพอทุกรายการ ยังไม่ต้องซื้อเพิ่ม')
                else
                  for (var k = 0; k < list.length; k++) ...[
                    if (k == 0 || list[k - 1].category != list[k].category) GroupLabel(list[k].category),
                    _row(list[k]),
                    const Divider(),
                  ],
              ],
            ),
          ),
        ),
        if (list.isNotEmpty)
          Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: line)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text.rich(
                  TextSpan(
                    text: '${chosen.length} รายการ · ทุนโดยประมาณ ',
                    children: [
                      TextSpan(
                        text: baht(cost),
                        style: const TextStyle(color: ink, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 14, color: muted, fontFeatures: tabular),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: chosen.isEmpty ? null : share,
                        icon: const Icon(Icons.share_outlined),
                        label: const Text('ส่ง/คัดลอก'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: chosen.isEmpty
                            ? null
                            : () => openSheet(
                                context,
                                (_) => BatchReceiveSheet(
                                  products: widget.store.products,
                                  initial: [for (final p in chosen) (p, _amount(p))],
                                  onDone: (m) {
                                    setState(() {
                                      for (final c in amounts.values) {
                                        c.dispose();
                                      }
                                      amounts.clear();
                                      skip.clear();
                                    });
                                    toast(context, m);
                                    widget.store.refresh();
                                  },
                                  onError: (m) => toast(context, m, error: true),
                                ),
                              ),
                        icon: const Icon(Icons.move_to_inbox_outlined),
                        label: const Text('ซื้อมาแล้ว'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _row(Product p) {
    final off = skip.contains(p.id);
    return Opacity(
      opacity: off ? 0.4 : 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 16, 6),
        child: Row(
          children: [
            IconButton(
              tooltip: off ? 'เลือก ${p.name}' : 'ไม่ซื้อ ${p.name}',
              onPressed: () => setState(() => off ? skip.remove(p.id) : skip.add(p.id)),
              icon: Icon(Icons.check, size: 26, color: off ? faint : brand, weight: off ? 300 : 700),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, decoration: off ? TextDecoration.lineThrough : null),
                  ),
                  Text(
                    '${p.isOut ? 'หมดแล้ว' : 'เหลือ ${qty(p.stock)}'} · เตือนที่ ${qty(p.lowAt)}',
                    style: TextStyle(fontSize: 14, color: p.isOut ? danger : warn),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 76,
              child: NumField(_ctl(p), enabled: !off, align: TextAlign.end, onChanged: (_) => setState(() {})),
            ),
            SizedBox(
              width: 36,
              child: Text('  ${p.unitText}', style: const TextStyle(fontSize: 14, color: muted)),
            ),
          ],
        ),
      ),
    );
  }
}
