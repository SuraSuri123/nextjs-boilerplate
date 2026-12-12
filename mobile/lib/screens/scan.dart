// Barcode scanning with the phone's camera (mobile_scanner; on Android the
// ML Kit model comes from Google Play services, so the app stays small).
// Two ways to use it:
//  - scanOne: read one code and close (the product page's barcode field);
//  - ScanScreen with onCode: stays open and reads code after code (selling:
//    each code adds the product to the bill), showing what happened.
// Shops with a handheld USB/Bluetooth scanner don't need this: it types the
// code into the search box (see the sell screen).

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../ui.dart';

/// Shop goods: EAN/UPC on packs, Code 128/39 on shelf labels, QR for own labels.
const scanFormats = [
  BarcodeFormat.ean13,
  BarcodeFormat.ean8,
  BarcodeFormat.upcA,
  BarcodeFormat.upcE,
  BarcodeFormat.code128,
  BarcodeFormat.code39,
  BarcodeFormat.qrCode,
];

/// What a product barcode may look like (products_barcode_check in schema.sql).
final barcodePattern = RegExp(r'^[0-9A-Za-z._-]{3,48}$');

/// Decides which camera reads count. The camera reports what it sees a few
/// times a second, so one item held still is seen again and again; a pack
/// can also show two codes (a promotion QR beside the EAN).
///  - a code counts once, then again only after it was out of sight for [again];
///  - two different codes in one read count as neither ("aim at one item");
///  - text that cannot be a product barcode (a web address in a QR) is ignored.
class ScanFilter {
  final Duration again;
  ScanFilter({this.again = const Duration(milliseconds: 1500)});
  final _seen = <String, DateTime>{};

  /// One read: the code to act on, `many` when two codes were in view, or null.
  ({String? code, bool many})? pick(Iterable<String?> raw, DateTime now) {
    final codes = {
      for (final r in raw)
        if (r != null && barcodePattern.hasMatch(r.trim())) r.trim(),
    };
    if (codes.isEmpty) return null;
    bool recent(String c) => _seen[c] != null && now.difference(_seen[c]!) < again;
    if (codes.length > 1) {
      // keep codes already counted in sight; the others are not counted yet
      final fresh = codes.where((c) => !recent(c)).toList();
      for (final c in codes.where(recent)) {
        _seen[c] = now;
      }
      return fresh.isEmpty ? null : (code: null, many: true);
    }
    final c = codes.single;
    final skip = recent(c);
    _seen[c] = now;
    return skip ? null : (code: c, many: false);
  }
}

/// Opens the camera, returns the first code read (or null when closed).
Future<String?> scanOne(BuildContext context, {String title = 'สแกนบาร์โค้ด'}) => Navigator.of(context).push(
  MaterialPageRoute<String>(builder: (_) => ScanScreen(title: title)),
);

/// What a scan did, shown under the camera: [ok] false shows it in red.
typedef ScanResult = ({String text, bool ok});

class ScanScreen extends StatefulWidget {
  final String title;

  /// Null: close with the first code. Otherwise called for each code and the
  /// camera stays open; the answer is shown under the camera.
  final ScanResult Function(String code)? onCode;
  const ScanScreen({super.key, required this.title, this.onCode});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final controller = MobileScannerController(formats: scanFormats, detectionTimeoutMs: 400);
  ScanResult? last;
  int count = 0;
  final filter = ScanFilter();

  /// Closing: reads still arriving during the close animation are dropped.
  bool _done = false;

  /// Reads fail (the ML Kit model not downloaded yet, or no Google Play).
  String? _readError;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _close() {
    _done = true;
    Navigator.pop(context);
  }

  void _detect(BarcodeCapture c) {
    if (_done || !mounted) return;
    if (_readError != null) setState(() => _readError = null);
    final r0 = filter.pick(c.barcodes.map((b) => b.rawValue), DateTime.now());
    if (r0 == null) return;
    if (r0.many) {
      setState(() => last = (text: 'เห็นหลายบาร์โค้ด เล็งทีละชิ้น', ok: false));
      return;
    }
    final code = r0.code!;
    HapticFeedback.mediumImpact();
    final on = widget.onCode;
    if (on == null) {
      _done = true;
      Navigator.pop(context, code);
      return;
    }
    final r = on(code);
    setState(() {
      last = r;
      if (r.ok) count++;
    });
  }

  void _detectError(Object error, StackTrace _) {
    if (!mounted || _done) return;
    setState(
      () => _readError = 'เครื่องนี้ยังอ่านบาร์โค้ดไม่ได้: ครั้งแรกต้องต่ออินเทอร์เน็ต (โหลดตัวอ่าน) และเครื่องต้องมี Google Play',
    );
  }

  Widget _error(BuildContext context, MobileScannerException e) {
    final text = switch (e.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'แอปยังไม่ได้รับอนุญาตให้ใช้กล้อง\nเปิดได้ที่ ตั้งค่าเครื่อง › แอป › สต็อกร้าน › สิทธิ์ › กล้อง\nแล้วกด ลองอีกครั้ง',
      MobileScannerErrorCode.unsupported => 'เครื่องนี้สแกนด้วยกล้องไม่ได้',
      _ => 'เปิดกล้องไม่ได้ (${e.errorDetails?.message ?? e.errorCode.name})',
    };
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.5),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => controller.start(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                  minimumSize: const Size(160, 48),
                ),
                child: const Text('ลองอีกครั้ง'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = last;
    final note = _readError ?? (widget.onCode == null ? l?.text : null);
    return PopScope(
      // system back closes too: stop counting reads at once
      onPopInvokedWithResult: (_, _) => _done = true,
      child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: paper,
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
              child: Row(
                children: [
                  IconButton(onPressed: _close, icon: Glyph('‹', size: 30), tooltip: 'กลับ'),
                  Expanded(
                    child: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                  ValueListenableBuilder<MobileScannerState>(
                    valueListenable: controller,
                    builder: (_, s, _) => s.torchState == TorchState.unavailable
                        ? const SizedBox.shrink()
                        : TextButton(
                            onPressed: controller.toggleTorch,
                            child: Text(
                              s.torchState == TorchState.on ? 'ปิดไฟ' : 'เปิดไฟ',
                              style: TextStyle(color: brand, fontWeight: FontWeight.w600),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) {
                  // a wide, low window: barcodes are long and thin; it must
                  // fit a phone held sideways too, with room for the hint
                  final h = (box.maxWidth * 0.8).clamp(200.0, 420.0) * 0.5;
                  final hh = h.clamp(80.0, box.maxHeight * 0.55).toDouble();
                  final w = (hh * 2).clamp(160.0, box.maxWidth * 0.9).toDouble();
                  final window = Rect.fromCenter(
                    center: Offset(box.maxWidth / 2, box.maxHeight * 0.45),
                    width: w,
                    height: hh,
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: controller,
                        onDetect: _detect,
                        onDetectError: _detectError,
                        scanWindow: window,
                        errorBuilder: _error,
                      ),
                      IgnorePointer(child: CustomPaint(painter: _WindowPainter(window))),
                      Positioned(
                        left: 16,
                        right: 16,
                        top: window.bottom + 16,
                        child: Text(
                          note ?? 'เล็งกล้องให้บาร์โค้ดอยู่ในกรอบ',
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: note != null ? const Color(0xFFFFC2C2) : Colors.white,
                            fontSize: 15,
                            fontWeight: note != null ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (widget.onCode != null)
              Container(
                color: paper,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l?.text ?? 'สแกนสินค้าทีละชิ้น ทุกชิ้นจะเข้าบิลเอง',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: l == null ? muted : (l.ok ? brand : danger),
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: _close,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      child: Text(count == 0 ? 'ปิด' : 'เสร็จ (สแกนแล้ว $count ครั้ง)'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}

/// Darkens the camera picture outside the scan window and frames the window.
class _WindowPainter extends CustomPainter {
  final Rect window;
  const _WindowPainter(this.window);

  @override
  void paint(Canvas canvas, Size size) {
    final outside = Path()
      ..addRect(Offset.zero & size)
      ..addRect(window)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(outside, Paint()..color = const Color(0x99000000));
    canvas.drawRect(
      window,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_WindowPainter old) => old.window != window;
}
