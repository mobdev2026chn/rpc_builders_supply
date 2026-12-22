import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:path_provider/path_provider.dart';

import 'face_scan_rules.dart';

// On-device face detection with Google ML Kit, as in EktaHR's
// utils/face_detection_helper.dart: one detector for the live camera frames
// and one for the still photo. Nothing leaves the phone.

/// A still photo's faces: how many, and whether the largest is upside down.
class StillFaceResult {
  const StillFaceResult({required this.faceCount, this.upsideDown = false});
  final int faceCount;
  final bool upsideDown;
}

class FaceDetection {
  FaceDetection._();

  static FaceDetector? _still;
  static FaceDetector? _live;

  static FaceDetector _detector({required bool live}) => FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
      minFaceSize: 0.15,
      enableLandmarks: true,
      enableClassification: true,
      enableTracking: live,
    ),
  );

  static FaceDetector get _stillDetector => _still ??= _detector(live: false);
  static FaceDetector get _liveDetector => _live ??= _detector(live: true);

  static Face _largest(List<Face> faces) => faces.reduce(
    (a, b) => a.boundingBox.width * a.boundingBox.height >= b.boundingBox.width * b.boundingBox.height ? a : b,
  );

  static bool _has(Face f, FaceLandmarkType t) => f.landmarks[t]?.position != null;

  static bool? _occluded(Face f) => FaceScanRules.occluded(
    anyLandmark: f.landmarks.values.any((l) => l != null),
    leftEye: _has(f, FaceLandmarkType.leftEye),
    rightEye: _has(f, FaceLandmarkType.rightEye),
    nose: _has(f, FaceLandmarkType.noseBase),
    mouth:
        _has(f, FaceLandmarkType.bottomMouth) ||
        (_has(f, FaceLandmarkType.leftMouth) && _has(f, FaceLandmarkType.rightMouth)),
    anyCheek: _has(f, FaceLandmarkType.leftCheek) || _has(f, FaceLandmarkType.rightCheek),
  );

  /// Upside down when the eyes sit below the mouth (or nose); the roll angle
  /// only when those landmarks are missing.
  static bool _upsideDown(Face f) {
    final eyes = [
      f.landmarks[FaceLandmarkType.leftEye]?.position,
      f.landmarks[FaceLandmarkType.rightEye]?.position,
    ].whereType<math.Point<int>>().toList();
    final mouth =
        f.landmarks[FaceLandmarkType.bottomMouth]?.position ?? f.landmarks[FaceLandmarkType.noseBase]?.position;
    if (eyes.isNotEmpty && mouth != null) {
      return eyes.map((p) => p.y).reduce((a, b) => a + b) / eyes.length > mouth.y;
    }
    final roll = f.headEulerAngleZ;
    return roll != null && roll.abs() > 90;
  }

  /// Faces in JPEG [bytes] (staged to a temp file: ML Kit's still detector
  /// reads files). Null when detection fails.
  static Future<StillFaceResult?> detectFromBytes(Uint8List bytes) async {
    File? temp;
    try {
      final dir = await getTemporaryDirectory();
      temp = File('${dir.path}/face_probe_${DateTime.now().microsecondsSinceEpoch}.jpg');
      await temp.writeAsBytes(bytes, flush: true);
      final faces = await _stillDetector.processImage(InputImage.fromFile(temp));
      if (faces.isEmpty) return const StillFaceResult(faceCount: 0);
      return StillFaceResult(faceCount: faces.length, upsideDown: _upsideDown(_largest(faces)));
    } catch (_) {
      return null;
    } finally {
      try {
        await temp?.delete();
      } catch (_) {}
    }
  }

  /// The largest face of a live camera frame, or null when the frame can't
  /// be read (the caller skips it).
  static Future<LivePrimaryFace?> detectLive(AnalysisImage image) async {
    final input = _toInputImage(image);
    if (input == null) return null;
    try {
      final faces = await _liveDetector.processImage(input);
      if (faces.isEmpty) return const LivePrimaryFace(count: 0);
      final face = _largest(faces);
      final meta = input.metadata;
      var w = meta?.size.width ?? 0;
      var h = meta?.size.height ?? 0;
      // ML Kit reports the box in the rotated frame.
      if (meta?.rotation == InputImageRotation.rotation90deg || meta?.rotation == InputImageRotation.rotation270deg) {
        final t = w;
        w = h;
        h = t;
      }
      if (w <= 0 || h <= 0) return LivePrimaryFace(count: faces.length);
      final box = face.boundingBox;
      return LivePrimaryFace(
        count: faces.length,
        sizeRatio: math.sqrt((box.width * box.height) / (w * h)).clamp(0.0, 1.0).toDouble(),
        centerX: (box.center.dx / w).clamp(0.0, 1.0).toDouble(),
        centerY: (box.center.dy / h).clamp(0.0, 1.0).toDouble(),
        headYaw: face.headEulerAngleY,
        eyesOpen: FaceScanRules.eyesOpen(face.leftEyeOpenProbability, face.rightEyeOpenProbability),
        occluded: _occluded(face),
        brightness: _brightness(image),
      );
    } catch (_) {
      return null;
    }
  }

  static double? _brightness(AnalysisImage image) {
    try {
      return image.when<double?>(
        nv21: (f) => FaceScanRules.meanLuma(
          f.bytes,
          f.size.width.toInt(),
          f.size.height.toInt(),
          f.planes.first.bytesPerRow,
          bgra: false,
        ),
        bgra8888: (f) => FaceScanRules.meanLuma(
          f.bytes,
          f.size.width.toInt(),
          f.size.height.toInt(),
          f.planes.first.bytesPerRow,
          bgra: true,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  /// nv21 (Android) and bgra8888 (iOS) frames; null for any other format.
  static InputImage? _toInputImage(AnalysisImage image) => image.when(
    nv21: (f) => InputImage.fromBytes(
      bytes: f.bytes,
      metadata: InputImageMetadata(
        rotation: _rotation(f.rotation),
        format: InputImageFormat.nv21,
        size: f.size,
        bytesPerRow: f.planes.first.bytesPerRow,
      ),
    ),
    bgra8888: (f) => InputImage.fromBytes(
      bytes: f.bytes,
      metadata: InputImageMetadata(
        rotation: _rotation(f.rotation),
        format: InputImageFormat.bgra8888,
        size: f.size,
        bytesPerRow: f.planes.first.bytesPerRow,
      ),
    ),
  );

  static InputImageRotation _rotation(InputAnalysisImageRotation r) => switch (r) {
    InputAnalysisImageRotation.rotation0deg => InputImageRotation.rotation0deg,
    InputAnalysisImageRotation.rotation90deg => InputImageRotation.rotation90deg,
    InputAnalysisImageRotation.rotation180deg => InputImageRotation.rotation180deg,
    InputAnalysisImageRotation.rotation270deg => InputImageRotation.rotation270deg,
  };

  /// Frees both detectors.
  static Future<void> close() async {
    await _still?.close();
    await _live?.close();
    _still = null;
    _live = null;
  }
}
