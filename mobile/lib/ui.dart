// Look: a shop ledger, not a dashboard. White paper, dark ink, thin rules
// between rows, one green for actions. No cards, no shadows, no pills,
// no icons sitting in boxes, square corners everywhere.

import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'models.dart';

/// The colours of one look: light (white paper) or dark (for dim shops and
/// night shifts). Screens read the colours below, which follow the chosen look.
class Palette {
  final Brightness brightness;
  final Color paper, panel, ink, inkSoft, line, brand, brandSoft, muted, faint, danger, warn, warnSoft, warnInk;

  /// Behind white writing (buttons, badges): darker than [brand]/[danger] in the dark look.
  final Color brandFill, dangerFill;
  const Palette({
    required this.brightness,
    required this.paper,
    required this.panel,
    required this.ink,
    required this.inkSoft,
    required this.line,
    required this.brand,
    required this.brandSoft,
    required this.muted,
    required this.faint,
    required this.danger,
    required this.warn,
    required this.warnSoft,
    required this.warnInk,
    required this.brandFill,
    required this.dangerFill,
  });

  static const light = Palette(
    brightness: Brightness.light,
    paper: Color(0xFFFFFFFF),
    panel: Color(0xFFF6F6F3),
    ink: Color(0xFF17191C),
    inkSoft: Color(0xFF3B4552),
    line: Color(0xFFE3E3DF),
    brand: Color(0xFF1F6B40),
    brandSoft: Color(0xFFEEF4EF),
    muted: Color(0xFF5F6B7A),
    faint: Color(0xFF94A3B8),
    danger: Color(0xFFD12C2C),
    warn: Color(0xFFC26A00),
    warnSoft: Color(0xFFFFF7E6),
    warnInk: Color(0xFF92400E),
    brandFill: Color(0xFF1F6B40),
    dangerFill: Color(0xFFD12C2C),
  );

  static const dark = Palette(
    brightness: Brightness.dark,
    paper: Color(0xFF131517),
    panel: Color(0xFF1C1F23),
    ink: Color(0xFFECEEF1),
    inkSoft: Color(0xFFC9CED6),
    line: Color(0xFF30353B),
    brand: Color(0xFF3E9E66),
    brandSoft: Color(0xFF1B3325),
    muted: Color(0xFF9DA6B2),
    faint: Color(0xFF6C7682),
    danger: Color(0xFFF06A6A),
    warn: Color(0xFFF0A440),
    warnSoft: Color(0xFF392C14),
    warnInk: Color(0xFFF6C870),
    brandFill: Color(0xFF2B7A4E),
    dangerFill: Color(0xFFB93636),
  );
}

/// The look in use. Set by [Looks] before the app is drawn.
Palette pal = Palette.light;

bool get isDark => pal.brightness == Brightness.dark;
Color get paper => pal.paper;
Color get panel => pal.panel;
Color get ink => pal.ink;
Color get inkSoft => pal.inkSoft;
Color get line => pal.line;
Color get brand => pal.brand;
Color get brandSoft => pal.brandSoft;
Color get muted => pal.muted;
Color get faint => pal.faint;
Color get danger => pal.danger;
Color get warn => pal.warn;
Color get warnSoft => pal.warnSoft;
Color get warnInk => pal.warnInk;
Color get brandFill => pal.brandFill;
Color get dangerFill => pal.dangerFill;

final tabular = [FontFeature.tabularFigures()];
final square = RoundedRectangleBorder(borderRadius: BorderRadius.zero);

ThemeData buildTheme() {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: line),
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: pal.brightness,
    colorScheme: ColorScheme(
      brightness: pal.brightness,
      primary: brandFill,
      onPrimary: Colors.white,
      secondary: ink,
      onSecondary: paper,
      surface: paper,
      onSurface: ink,
      error: danger,
      onError: Colors.white,
      outline: line,
      outlineVariant: line,
      surfaceTint: Colors.transparent,
    ),
    scaffoldBackgroundColor: paper,
    splashFactory: NoSplash.splashFactory,
    highlightColor: brandSoft,
    hoverColor: Colors.transparent,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    dividerTheme: DividerThemeData(color: line, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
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
        backgroundColor: brandFill,
        foregroundColor: Colors.white,
        disabledBackgroundColor: brandFill.withValues(alpha: 0.35),
        disabledForegroundColor: Colors.white,
        shape: square,
        minimumSize: Size(0, 50),
        textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: BorderSide(color: ink),
        shape: square,
        minimumSize: Size(0, 50),
        textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(shape: square, highlightColor: brandSoft),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: square, foregroundColor: ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
      shape: square,
      showDragHandle: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: paper,
      surfaceTintColor: Colors.transparent,
      shape: square,
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: square, backgroundColor: ink),
    checkboxTheme: CheckboxThemeData(
      shape: square,
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? brand : null),
    ),
    popupMenuTheme: PopupMenuThemeData(color: paper, surfaceTintColor: Colors.transparent, shape: square),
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
      content: Text(text, style: TextStyle(fontSize: 16)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text('ไม่ใช่', style: TextStyle(color: muted)),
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
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: ink, width: 2),
                bottom: BorderSide(color: line),
              ),
            ),
            padding: EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                ?action,
                if (!panel)
                  TextButton(
                    // Respects a sheet that may not close right now (saving).
                    onPressed: () => Navigator.maybePop(context),
                    child: Text('ปิด', style: TextStyle(color: muted)),
                  )
                else if (action == null)
                  SizedBox(height: 48),
              ],
            ),
          ),
          Flexible(
            fit: panel ? FlexFit.tight : FlexFit.loose,
            child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(16, 12, 16, 16), child: body),
          ),
          if (footer != null)
            Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: line)),
              ),
              padding: EdgeInsets.fromLTRB(16, 10, 16, 10),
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
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (var k = 0; k < tabs.length; k++) ...[if (k > 0) SizedBox(width: 16), tabs[k]],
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
        IconButton(onPressed: onPrev, icon: Glyph('‹', size: 30), tooltip: 'ก่อนหน้า'),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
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
    final empty = Container(width: size, height: size, color: panel);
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
    padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: muted, letterSpacing: 0.4),
    ),
  );
}

class ErrorLine extends StatelessWidget {
  final String text;
  const ErrorLine(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    padding: EdgeInsets.only(left: 10),
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: danger, width: 2)),
    ),
    child: Text(text, style: TextStyle(color: danger, fontSize: 14)),
  );
}

/// Shown above a list that came from the phone's own copy because the
/// internet is gone: when that copy was loaded.
class SavedNote extends StatelessWidget {
  final DateTime savedAt;
  const SavedNote(this.savedAt, {super.key});
  @override
  Widget build(BuildContext context) {
    final iso = savedAt.toUtc().toIso8601String();
    final when = thaiDayOf(iso) == todayTH() ? 'วันนี้ ${timeLabel(iso)}' : dateTimeLabel(iso);
    return Container(
      color: warnSoft,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        'ไม่มีอินเทอร์เน็ต · แสดงข้อมูลที่เก็บในเครื่องเมื่อ $when',
        style: TextStyle(fontSize: 13, color: warnInk, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class EmptyText extends StatelessWidget {
  final String text;
  const EmptyText(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(vertical: 48, horizontal: 16),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: muted),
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
          decoration: BoxDecoration(
            color: panel,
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
      Text(label, style: TextStyle(fontSize: 13, color: muted)),
      SizedBox(height: 4),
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
    keyboardType: TextInputType.numberWithOptions(decimal: true),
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
  final Color? _color;
  final int columns;
  Color get color => _color ?? ink;
  const ChoiceGrid({
    super.key,
    required this.items,
    required this.selected,
    required this.onTap,
    Color? color,
    this.columns = 2,
    // ignore: prefer_initializing_formals
  }) : _color = color;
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
                        style: TextStyle(fontWeight: FontWeight.w600, color: inkSoft),
                      ),
                      if (detail.isNotEmpty)
                        TextSpan(
                          text: ' · ${detail.join(' · ')}',
                          style: TextStyle(color: muted),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
                Text(dateTimeLabel(m.createdAt), style: TextStyle(fontSize: 12, color: faint)),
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
                  style: TextStyle(fontSize: 12, color: muted, fontFeatures: tabular),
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
          color: fill ?? panel,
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
