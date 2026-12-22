import 'dart:math' as math;
import 'dart:typed_data';

// The live-selfie checks of the EktaHR app (utils/face_detection_helper.dart and
// screens/attendance/selfie_camera_screen.dart), kept free of the camera and
// ML Kit plugins so they can be unit tested. Only the face checks are ported:
// RPC's attendance rules stay those of the web and the backend.

/// One camera frame's largest face, as ratios of the upright frame (0..1).
class LivePrimaryFace {
  const LivePrimaryFace({
    required this.count,
    this.sizeRatio = 0,
    this.centerX = 0.5,
    this.centerY = 0.5,
    this.headYaw,
    this.eyesOpen,
    this.occluded,
    this.brightness,
  });

  /// Faces in the frame.
  final int count;

  /// sqrt(face area / frame area): about how much of the frame the face fills.
  final double sizeRatio;

  /// The face's centre (0.5 = middle of the frame).
  final double centerX;
  final double centerY;

  /// Head turn in degrees (0 = facing the camera); null when unknown.
  final double? headYaw;

  /// Null when ML Kit gave no eye estimate.
  final bool? eyesOpen;

  /// Null when ML Kit gave no landmarks.
  final bool? occluded;

  /// Mean brightness (0-255) of the middle of the frame; null when unreadable.
  final double? brightness;
}

/// How the guide oval looks while the face is framed.
enum FaceTone { idle, adjust, ready }

/// What the scanner tells the employee about the current frame.
class FaceGuidance {
  const FaceGuidance(this.message, this.tone);
  final String message;
  final FaceTone tone;
  bool get ready => tone == FaceTone.ready;

  @override
  bool operator ==(Object other) => other is FaceGuidance && other.message == message && other.tone == tone;

  @override
  int get hashCode => Object.hash(message, tone);
}

/// EktaHR's live-scan thresholds.
class FaceScanRules {
  FaceScanRules._();

  /// Smaller than this and the face is too far away.
  static const double tooFar = 0.10;

  /// Larger than this and the face is too close.
  static const double tooClose = 0.45;

  /// Middle-of-frame brightness below which the frame is too dark.
  static const double tooDark = 45;

  /// How far the face centre may sit from the middle of the frame.
  static const double centerTolerance = 0.35;

  /// Head turn (degrees) beyond which the face is not facing the camera.
  static const double maxYaw = 35;

  /// Good frames in a row before the photo is taken.
  static const int goodFramesToCapture = 1;

  static const String alignMessage = 'Align Face Inside Guide';
  static const String noFaceMessage = 'No face detected. Center your face in the guide and try again.';
  static const String multipleFacesMessage = 'Multiple faces detected. Keep only your face in frame.';

  /// The guidance for one frame, checked in EktaHR's order. The eyes-open
  /// check is the "liveness-lite" signal EktaHR computes on every frame.
  static FaceGuidance guidance(LivePrimaryFace face) {
    if (face.count == 0) return const FaceGuidance(alignMessage, FaceTone.idle);
    if (face.count > 1) return const FaceGuidance('Ensure Only 1 Face Visible', FaceTone.adjust);
    if (face.sizeRatio < tooFar) return const FaceGuidance('Come Closer', FaceTone.adjust);
    if (face.sizeRatio > tooClose) return const FaceGuidance('Move Back a Little', FaceTone.adjust);
    final light = face.brightness;
    if (light != null && light < tooDark) return const FaceGuidance('Too Dark – Find Better Light', FaceTone.adjust);
    if ((face.centerX - 0.5).abs() > centerTolerance || (face.centerY - 0.5).abs() > centerTolerance) {
      return const FaceGuidance('Center Your Face', FaceTone.adjust);
    }
    if (face.occluded == true) return const FaceGuidance('Face Covered! Remove Cover', FaceTone.adjust);
    final yaw = face.headYaw;
    if (yaw != null && yaw.abs() > maxYaw) return const FaceGuidance('Look Straight at Camera', FaceTone.adjust);
    if (face.eyesOpen == false) return const FaceGuidance('Keep Your Eyes Open', FaceTone.adjust);
    return const FaceGuidance('Hold Still…', FaceTone.ready);
  }

  /// The still photo's verdict: null when it shows exactly one face.
  static String? stillPhotoIssue(int faceCount) {
    if (faceCount == 0) return noFaceMessage;
    if (faceCount > 1) return multipleFacesMessage;
    return null;
  }

  /// Eyes open when either eye reads clearly open (≥ 0.4); null when ML Kit
  /// gave no estimate for either eye.
  static bool? eyesOpen(double? left, double? right) {
    if (left == null && right == null) return null;
    return math.max(left ?? 0, right ?? 0) >= 0.4;
  }

  /// A hand, mask or other cover hides part of the face when the eyes, nose
  /// or mouth landmarks drop out, or both cheeks do. Null when ML Kit gave no
  /// landmarks at all (can't judge, so never block).
  static bool? occluded({
    required bool anyLandmark,
    required bool leftEye,
    required bool rightEye,
    required bool nose,
    required bool mouth,
    required bool anyCheek,
  }) {
    if (!anyLandmark) return null;
    if (!leftEye || !rightEye || !nose || !mouth) return true;
    return !anyCheek;
  }

  /// Mean luma of the middle half of a frame, every 8th pixel: an NV21 Y
  /// plane, or BGRA weighted RGB.
  static double? meanLuma(Uint8List bytes, int width, int height, int stride, {required bool bgra}) {
    if (width <= 0 || height <= 0 || stride <= 0) return null;
    double sum = 0;
    var n = 0;
    for (var y = height ~/ 4; y < height * 3 ~/ 4; y += 8) {
      for (var x = width ~/ 4; x < width * 3 ~/ 4; x += 8) {
        final i = y * stride + (bgra ? x * 4 : x);
        if (i + (bgra ? 2 : 0) >= bytes.length) continue;
        sum += bgra ? 0.114 * bytes[i] + 0.587 * bytes[i + 1] + 0.299 * bytes[i + 2] : bytes[i].toDouble();
        n++;
      }
    }
    return n == 0 ? null : sum / n;
  }
}
