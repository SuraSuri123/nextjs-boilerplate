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

  /// The same code held under the camera counts once, until it has been
  /// away for this long (scan the same item again on purpose: move it away).
  static const _again = Duration(milliseconds: 1500);
  String? _lastCode;
  DateTime _lastAt = DateTime(2000);
  bool _done = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _detect(BarcodeCapture c) {
    if (_done) return;
    final code = c.barcodes.map((b) => b.rawValue?.trim()).firstWhere((v) => v != null && v.isNotEmpty, orElse: () => null);
    if (code == null) return;
    final now = DateTime.now();
    final same = code == _lastCode && now.difference(_lastAt) < _again;
    _lastAt = now;
    if (same) return;
    _lastCode = code;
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

  Widget _error(BuildContext context, MobileScannerException e) {
    final text = switch (e.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'แอพยังไม่ได้รับอนุญาตให้ใช้กล้อง\nเปิดได้ที่ ตั้งค่าเครื่อง › แอพ › สต็อกร้าน › สิทธิ์ › กล้อง',
      MobileScannerErrorCode.unsupported => 'เครื่องนี้สแกนด้วยกล้องไม่ได้',
      _ => 'เปิดกล้องไม่ได้ (${e.errorDetails?.message ?? e.errorCode.name})',
    };
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.5),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = last;
    return Scaffold(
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
                  IconButton(onPressed: () => Navigator.pop(context), icon: Glyph('‹', size: 30), tooltip: 'กลับ'),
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
                  // a wide, low window: barcodes are long and thin
                  final w = (box.maxWidth * 0.8).clamp(200.0, 420.0);
                  final window = Rect.fromCenter(center: box.biggest.center(Offset.zero), width: w, height: w * 0.5);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: controller,
                        onDetect: _detect,
                        scanWindow: window,
                        errorBuilder: _error,
                      ),
                      IgnorePointer(child: CustomPaint(painter: _WindowPainter(window))),
                      Positioned(
                        left: 16,
                        right: 16,
                        top: window.bottom + 16,
                        child: const Text(
                          'เล็งกล้องให้บาร์โค้ดอยู่ในกรอบ',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontSize: 15),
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
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      child: Text(count == 0 ? 'ปิด' : 'เสร็จ (สแกนแล้ว $count ชิ้น)'),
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
