import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../ui.dart';

/// Take or choose a photo, shrunk by Android itself to at most 480px so a
/// 4 MB camera photo becomes a few dozen KB and lists stay fast.
/// The photo bucket only takes JPEG or WebP, so anything else (a PNG
/// screenshot, say) is decoded by the phone and re-encoded as JPEG.
Future<Uint8List?> pickPhoto(ImageSource source) async {
  final f = await ImagePicker().pickImage(source: source, maxWidth: 480, maxHeight: 480, imageQuality: 78);
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  final isJpeg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
  return isJpeg ? bytes : toJpeg(bytes);
}

/// Any picture the phone can open → JPEG, at most 480px, on a white background.
/// Only the image package's JPEG encoder is used; decoding is the phone's.
Future<Uint8List> toJpeg(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = (await codec.getNextFrame()).image;
  final scale = 480 / (frame.width > frame.height ? frame.width : frame.height);
  final w = scale < 1 ? (frame.width * scale).round() : frame.width;
  final h = scale < 1 ? (frame.height * scale).round() : frame.height;
  final rec = ui.PictureRecorder();
  ui.Canvas(rec)
    ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
    ..drawImageRect(
      frame,
      Rect.fromLTWH(0, 0, frame.width.toDouble(), frame.height.toDouble()),
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
  final flat = await rec.endRecording().toImage(w, h);
  final rgba = (await flat.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  frame.dispose();
  flat.dispose();
  return compute(_encode, (w, h, rgba.buffer.asUint8List()));
}

Uint8List _encode((int, int, Uint8List) r) =>
    img.encodeJpg(img.Image.fromBytes(width: r.$1, height: r.$2, bytes: r.$3.buffer, numChannels: 4), quality: 78);

/// Photo with "ถ่ายรูป / เลือกรูป / ลบรูป" beside it.
class PhotoPicker extends StatelessWidget {
  final String? url;
  final Uint8List? bytes;
  final bool busy;
  final ValueChanged<Uint8List> onPick;
  final VoidCallback onRemove;
  final ValueChanged<String> onError;
  const PhotoPicker({
    super.key,
    this.url,
    this.bytes,
    this.busy = false,
    required this.onPick,
    required this.onRemove,
    required this.onError,
  });

  Future<void> _pick(ImageSource s) async {
    try {
      final b = await pickPhoto(s);
      if (b != null) onPick(b);
    } catch (e) {
      onError('เปิดรูปไม่ได้: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final has = bytes != null || url != null;
    return Row(
      children: [
        bytes != null ? Image.memory(bytes!, width: 72, height: 72, fit: BoxFit.cover) : ProductThumb(url, size: 72),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: busy ? null : () => _pick(ImageSource.camera),
                child: const Text(
                  'ถ่ายรูป',
                  style: TextStyle(color: brand, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: busy ? null : () => _pick(ImageSource.gallery),
                child: const Text(
                  'เลือกรูป',
                  style: TextStyle(color: brand, fontWeight: FontWeight.w600),
                ),
              ),
              if (has)
                TextButton(
                  onPressed: busy ? null : onRemove,
                  child: const Text('ลบรูป', style: TextStyle(color: danger)),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
