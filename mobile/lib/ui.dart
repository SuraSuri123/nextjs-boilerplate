// Look: a shop ledger, not a dashboard. White paper, dark ink, thin rules
// between rows, one green for actions. No cards, no shadows, no pills,
// no icons sitting in boxes, square corners everywhere.

import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'models.dart';

const ink = Color(0xFF17191C);
const line = Color(0xFFE3E3DF);
const brand = Color(0xFF1F6B40);
const brandSoft = Color(0xFFEEF4EF);
const muted = Color(0xFF64748B);
const faint = Color(0xFF94A3B8);
const danger = Color(0xFFDC2626);
const warn = Color(0xFFD97706);

const tabular = [FontFeature.tabularFigures()];
const square = RoundedRectangleBorder(borderRadius: BorderRadius.zero);

ThemeData buildTheme() {
  const border = OutlineInputBorder(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: line),
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: const ColorScheme.light(
      primary: brand,
      onPrimary: Colors.white,
      secondary: ink,
      surface: Colors.white,
      onSurface: ink,
      error: danger,
      outline: line,
      outlineVariant: line,
      surfaceTint: Colors.transparent,
    ),
    scaffoldBackgroundColor: Colors.white,
    splashFactory: NoSplash.splashFactory,
    highlightColor: brandSoft,
    hoverColor: Colors.transparent,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    dividerTheme: const DividerThemeData(color: line, thickness: 1, space: 1),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: ink),
      ),
      hintStyle: TextStyle(color: faint),
      labelStyle: TextStyle(color: muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: brand,
        foregroundColor: Colors.white,
        disabledBackgroundColor: brand.withValues(alpha: 0.35),
        disabledForegroundColor: Colors.white,
        shape: square,
        minimumSize: const Size(0, 50),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: const BorderSide(color: ink),
        shape: square,
        minimumSize: const Size(0, 50),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: square, highlightColor: brandSoft),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: square, foregroundColor: ink),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: square,
      showDragHandle: false,
    ),
    dialogTheme: const DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: square,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: square, backgroundColor: ink),
    checkboxTheme: CheckboxThemeData(
      shape: square,
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? brand : null),
    ),
    popupMenuTheme: const PopupMenuThemeData(color: Colors.white, surfaceTintColor: Colors.transparent, shape: square),
  );
}

/// Short message at the bottom of the screen.
void toast(BuildContext context, String text, {bool error = false}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      content: Text(text),
      backgroundColor: error ? danger : ink,
      duration: Duration(seconds: error ? 5 : 2),
    ),
  );
}

Future<bool> confirm(BuildContext context, String text, {String ok = 'ตกลง', bool destructive = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(text, style: const TextStyle(fontSize: 16)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('ไม่ใช่', style: TextStyle(color: muted)),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(
            ok,
            style: TextStyle(color: destructive ? danger : brand, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Opens a sheet that slides up from the bottom. [builder] usually returns a [SheetFrame].
Future<T?> openSheet<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
      child: builder(c),
    ),
  );
}

/// Title with a close button, a scrolling body, and an optional footer pinned
/// under it (stays above the keyboard).
///
/// With [panel] it fills a fixed side panel instead (tablets): full height
/// and no close button.
class SheetFrame extends StatelessWidget {
  final String title;
  final Widget body;
  final Widget? footer;
  final bool panel;
  final Widget? action;
  const SheetFrame({super.key, required this.title, required this.body, this.footer, this.panel = false, this.action});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: panel ? double.infinity : MediaQuery.of(context).size.height * 0.92),
      child: Column(
        mainAxisSize: panel ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: ink, width: 2),
                bottom: BorderSide(color: line),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                ?action,
                if (!panel)
                  TextButton(
                    // Respects a sheet that may not close right now (saving).
                    onPressed: () => Navigator.maybePop(context),
                    child: const Text('ปิด', style: TextStyle(color: muted)),
                  )
                else if (action == null)
                  const SizedBox(height: 48),
              ],
            ),
          ),
          Flexible(
            fit: panel ? FlexFit.tight : FlexFit.loose,
            child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), child: body),
          ),
          if (footer != null)
            Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: line)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: footer,
            ),
        ],
      ),
    );
  }
}

/// Text tabs: the chosen one is underlined. Scrolls sideways when long.
class TextTabs<T> extends StatelessWidget {
  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onTap;
  final Color? Function(T)? colorOf;
  final bool expand;
  final double fontSize;
  const TextTabs({
    super.key,
    required this.items,
    required this.selected,
    required this.onTap,
    this.colorOf,
    this.expand = false,
    this.fontSize = 14,
  });

  @override
  Widget build(BuildContext context) {
    final tabs = [
      for (final (key, label) in items)
        InkWell(
          onTap: () => onTap(key),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: expand ? 0 : 2, vertical: expand ? 11 : 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: key == selected ? ink : Colors.transparent, width: 2)),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: key == selected ? FontWeight.w700 : FontWeight.w500,
                color: colorOf?.call(key) ?? (key == selected ? ink : muted),
              ),
            ),
          ),
        ),
    ];
    if (expand) return Row(children: [for (final t in tabs) Expanded(child: t)]);
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (var k = 0; k < tabs.length; k++) ...[if (k > 0) const SizedBox(width: 16), tabs[k]],
          ],
        ),
      ),
    );
  }
}

/// ‹ label › for stepping through days or months.
class PeriodStepper extends StatelessWidget {
  final String label;
  final VoidCallback onPrev;
  final VoidCallback? onNext;
  const PeriodStepper({super.key, required this.label, required this.onPrev, this.onNext});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(onPressed: onPrev, icon: const Glyph('‹', size: 30), tooltip: 'ก่อนหน้า'),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ),
        IconButton(
          onPressed: onNext,
          icon: Glyph('›', size: 30, color: onNext == null ? line : null),
          tooltip: 'ถัดไป',
        ),
      ],
    );
  }
}

/// Small square product photo; an empty pale square when there is none.
class ProductThumb extends StatelessWidget {
  final String? url;
  final double size;
  const ProductThumb(this.url, {super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final empty = Container(width: size, height: size, color: const Color(0xFFF4F4F1));
    if (url == null) return empty;
    final px = (size * MediaQuery.of(context).devicePixelRatio).round();
    return Image.network(
      url!,
      width: size,
      height: size,
      fit: BoxFit.cover,
      cacheWidth: px,
      errorBuilder: (_, _, _) => empty,
      frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : empty,
    );
  }
}

/// Section label inside a list, e.g. a category name.
class GroupLabel extends StatelessWidget {
  final String text;
  const GroupLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted, letterSpacing: 0.4),
    ),
  );
}

class ErrorLine extends StatelessWidget {
  final String text;
  const ErrorLine(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    padding: const EdgeInsets.only(left: 10),
    decoration: const BoxDecoration(
      border: Border(left: BorderSide(color: danger, width: 2)),
    ),
    child: Text(text, style: const TextStyle(color: danger, fontSize: 14)),
  );
}

class EmptyText extends StatelessWidget {
  final String text;
  const EmptyText(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 16),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: muted),
    ),
  );
}

/// Grey bars while the first data loads.
class LoadingRows extends StatelessWidget {
  final int count;
  final double height;
  const LoadingRows({super.key, this.count = 8, this.height = 56});
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var k = 0; k < count; k++)
        Container(
          height: height,
          decoration: const BoxDecoration(
            color: Color(0xFFF8F8F6),
            border: Border(bottom: BorderSide(color: line)),
          ),
        ),
    ],
  );
}

/// A label above an input, like the website's forms.
class Labeled extends StatelessWidget {
  final String label;
  final Widget child;
  const Labeled(this.label, this.child, {super.key});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 13, color: muted)),
      const SizedBox(height: 4),
      child,
    ],
  );
}

/// Number input with the decimal keyboard.
class NumField extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final bool autofocus;
  final double fontSize;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final TextAlign align;
  const NumField(
    this.controller, {
    super.key,
    this.hint,
    this.autofocus = false,
    this.fontSize = 16,
    this.onChanged,
    this.enabled = true,
    this.align = TextAlign.start,
  });
  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    enabled: enabled,
    textAlign: align,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    style: TextStyle(fontSize: fontSize, fontFeatures: tabular),
    decoration: InputDecoration(hintText: hint),
    onChanged: onChanged,
  );
}

/// Choice buttons in a grid: the chosen one has a heavy border.
class ChoiceGrid<T> extends StatelessWidget {
  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onTap;
  final Color color;
  final int columns;
  const ChoiceGrid({
    super.key,
    required this.items,
    required this.selected,
    required this.onTap,
    this.color = ink,
    this.columns = 2,
  });
  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var k = 0; k < items.length; k += columns) {
      rows.add(
        Row(
          children: [
            for (var j = k; j < k + columns; j++)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: j == k ? 0 : 6, top: k == 0 ? 0 : 6),
                  child: j < items.length ? _choice(items[j]) : const SizedBox(),
                ),
              ),
          ],
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _choice((T, String) item) {
    final on = item.$1 == selected;
    return InkWell(
      onTap: () => onTap(item.$1),
      child: Container(
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: on ? color : line, width: on ? 2 : 1),
        ),
        child: Text(
          item.$2,
          style: TextStyle(color: on ? color : muted, fontWeight: on ? FontWeight.w700 : FontWeight.w500),
        ),
      ),
    );
  }
}

Color stockColor(Product p) => p.isOut ? danger : (p.isLow ? warn : ink);

/// One line of the stock ledger: what happened, how much, and what was left.
class MoveTile extends StatelessWidget {
  final StockMove m;
  final String unit;
  final String? name;
  const MoveTile(this.m, {super.key, required this.unit, this.name});
  @override
  Widget build(BuildContext context) {
    final detail = [if (m.saleId != null) 'บิล #${m.saleId}', if (m.note != null && m.note!.isNotEmpty) m.note!];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (name != null)
                  Text(
                    name!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: moveLabels[m.reason] ?? m.reason,
                        style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF334155)),
                      ),
                      if (detail.isNotEmpty)
                        TextSpan(
                          text: ' · ${detail.join(' · ')}',
                          style: const TextStyle(color: muted),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
                Text(dateTimeLabel(m.createdAt), style: const TextStyle(fontSize: 12, color: faint)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${m.change > 0 ? '+' : ''}${qty(m.change)}',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: m.change < 0 ? danger : brand,
                  fontFeatures: tabular,
                ),
              ),
              if (m.balance != null)
                Text(
                  'เหลือ ${qty(m.balance!)} $unit',
                  style: const TextStyle(fontSize: 12, color: muted, fontFeatures: tabular),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A plain text mark used where apps usually put an icon. The app ships no
/// icon font, so buttons are words or simple characters.
class Glyph extends StatelessWidget {
  final String text;
  final double size;
  final Color? color;
  final FontWeight weight;
  const Glyph(this.text, {super.key, this.size = 22, this.color, this.weight = FontWeight.w600});

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: TextStyle(fontSize: size, height: 1, color: color ?? ink, fontWeight: weight),
  );
}

/// Colours of product buttons on the sell screen (v9), by tile_color.
const tilePalette = {
  'grey': Color(0xFF8A8F98),
  'red': Color(0xFFD64545),
  'orange': Color(0xFFE07B39),
  'amber': Color(0xFFD9A521),
  'green': Color(0xFF3E9B5A),
  'teal': Color(0xFF2A9D8F),
  'blue': Color(0xFF3B7DD8),
  'violet': Color(0xFF8B5CC7),
};

const tileColorNames = {
  'grey': 'เทา',
  'red': 'แดง',
  'orange': 'ส้ม',
  'amber': 'เหลือง',
  'green': 'เขียว',
  'teal': 'เขียวน้ำทะเล',
  'blue': 'น้ำเงิน',
  'violet': 'ม่วง',
};

const tileShapeNames = {'square': 'สี่เหลี่ยม', 'circle': 'วงกลม', 'diamond': 'ข้าวหลามตัด', 'hexagon': 'หกเหลี่ยม'};

/// Clips a product button to its shape.
class TileClipper extends CustomClipper<Path> {
  final String shape;
  const TileClipper(this.shape);

  @override
  Path getClip(Size s) {
    final w = s.width, h = s.height;
    switch (shape) {
      case 'circle':
        return Path()..addOval(Offset.zero & s);
      case 'diamond':
        return Path()
          ..moveTo(w / 2, 0)
          ..lineTo(w, h / 2)
          ..lineTo(w / 2, h)
          ..lineTo(0, h / 2)
          ..close();
      case 'hexagon':
        return Path()
          ..moveTo(w * 0.25, 0)
          ..lineTo(w * 0.75, 0)
          ..lineTo(w, h / 2)
          ..lineTo(w * 0.75, h)
          ..lineTo(w * 0.25, h)
          ..lineTo(0, h / 2)
          ..close();
      default:
        return Path()..addRect(Offset.zero & s);
    }
  }

  @override
  bool shouldReclip(TileClipper old) => old.shape != shape;
}

/// The face of a product button: its colour and shape with the name written
/// on it. With no colour chosen, a pale square with dark writing.
class TileFace extends StatelessWidget {
  final String name;
  final String? color;
  final String shape;
  final double fontSize;
  const TileFace({super.key, required this.name, this.color, this.shape = 'square', this.fontSize = 15});

  @override
  Widget build(BuildContext context) {
    final fill = tilePalette[color];
    // narrow shapes leave less room for the words
    final inset = switch (shape) {
      'diamond' => 0.22,
      'circle' => 0.12,
      'hexagon' => 0.14,
      _ => 0.04,
    };
    return LayoutBuilder(
      builder: (_, c) => ClipPath(
        clipper: TileClipper(shape),
        child: Container(
          color: fill ?? const Color(0xFFF4F4F1),
          alignment: Alignment.center,
          padding: EdgeInsets.all(c.maxWidth * inset),
          child: Text(
            name,
            maxLines: shape == 'diamond' ? 3 : 4,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: fontSize,
              height: 1.25,
              fontWeight: FontWeight.w700,
              color: fill == null ? ink : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
