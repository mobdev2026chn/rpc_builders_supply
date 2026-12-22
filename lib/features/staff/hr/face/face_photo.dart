import 'dart:typed_data';

import 'package:image/image.dart' as img;

// The captured-photo processing of EktaHR (selfie_camera_screen.dart and
// utils/image_sharpness.dart): the 180° flip some front cameras need, the crop
// to the on-screen guide, and the blur check. Top-level so they can run in a
// background isolate with compute().

/// Crops to the guide box (82% wide × 90% tall, centred).
img.Image _cropToGuide(img.Image im) {
  final cw = (im.width * 0.82).round();
  final ch = (im.height * 0.90).round();
  return img.copyCrop(im, x: ((im.width - cw) / 2).round(), y: ((im.height - ch) / 2).round(), width: cw, height: ch);
}

/// The photo cropped to the guide box; [raw] unchanged when it can't be decoded.
Uint8List faceCropOnly(Uint8List raw) {
  try {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return raw;
    return Uint8List.fromList(img.encodeJpg(_cropToGuide(decoded), quality: 92));
  } catch (_) {
    return raw;
  }
}

/// The photo turned 180° then cropped, for front cameras that write it upside
/// down; [raw] unchanged when it can't be decoded.
Uint8List faceRotate180AndCrop(Uint8List raw) {
  try {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return raw;
    return Uint8List.fromList(img.encodeJpg(_cropToGuide(img.copyRotate(decoded, angle: 180)), quality: 92));
  } catch (_) {
    return raw;
  }
}

/// The photo turned 180° (no crop); [raw] unchanged when it can't be decoded.
Uint8List faceFlip180(Uint8List raw) {
  try {
    final decoded = img.decodeImage(raw);
    if (decoded == null) return raw;
    return Uint8List.fromList(img.encodeJpg(img.copyRotate(decoded, angle: 180), quality: 92));
  } catch (_) {
    return raw;
  }
}

/// Blur check: the variance of the Laplacian over the centre 60% of the photo,
/// scaled to 160×160 grey so one threshold fits every camera.
class FaceSharpness {
  FaceSharpness._();

  /// Below this the photo is too blurry.
  static const double minVariance = 45;

  static const String blurryMessage = 'Photo is blurry. Hold the phone steady in good light and try again.';

  /// The variance, or null when the photo can't be decoded (never blocks).
  static double? centerVariance(Uint8List jpegBytes) {
    try {
      final decoded = img.decodeImage(jpegBytes);
      if (decoded == null || decoded.width < 20 || decoded.height < 20) return null;
      final cw = (decoded.width * 0.6).round();
      final ch = (decoded.height * 0.6).round();
      var face = img.copyCrop(
        decoded,
        x: (decoded.width - cw) ~/ 2,
        y: (decoded.height - ch) ~/ 2,
        width: cw,
        height: ch,
      );
      face = img.grayscale(img.copyResize(face, width: 160, height: 160));
      double lum(int x, int y) => face.getPixel(x, y).r.toDouble();
      var sum = 0.0;
      var sumSq = 0.0;
      var n = 0;
      for (var y = 1; y < 159; y++) {
        for (var x = 1; x < 159; x++) {
          final lap = 4 * lum(x, y) - lum(x - 1, y) - lum(x + 1, y) - lum(x, y - 1) - lum(x, y + 1);
          sum += lap;
          sumSq += lap * lap;
          n++;
        }
      }
      final mean = sum / n;
      return sumSq / n - mean * mean;
    } catch (_) {
      return null;
    }
  }
}
