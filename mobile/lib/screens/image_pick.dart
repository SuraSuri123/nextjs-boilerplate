import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../ui.dart';

/// Take or choose a photo, shrunk on the phone to at most 480px so a
/// 4 MB camera photo becomes a few dozen KB and lists stay fast.
/// The photo bucket only takes JPEG or WebP, so anything else is re-encoded.
Future<Uint8List?> pickPhoto(ImageSource source) async {
  final f = await ImagePicker().pickImage(source: source, maxWidth: 480, maxHeight: 480, imageQuality: 78);
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  final isJpeg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
  return isJpeg ? bytes : compute(toJpeg, bytes);
}

/// Re-encode any picture as JPEG, at most 480px, on a white background.
Uint8List toJpeg(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw Exception('เปิดไฟล์รูปไม่ได้');
  var image = decoded;
  if (image.width > 480 || image.height > 480) {
    image = image.width >= image.height ? img.copyResize(image, width: 480) : img.copyResize(image, height: 480);
  }
  // Transparent PNGs get a white background, like the website.
  final flat = img.Image(width: image.width, height: image.height)..clear(img.ColorRgb8(255, 255, 255));
  img.compositeImage(flat, image);
  return img.encodeJpg(flat, quality: 78);
}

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
              TextButton.icon(
                onPressed: busy ? null : () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, color: brand),
                label: const Text(
                  'ถ่ายรูป',
                  style: TextStyle(color: brand, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton.icon(
                onPressed: busy ? null : () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.image_outlined, color: brand),
                label: const Text(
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
