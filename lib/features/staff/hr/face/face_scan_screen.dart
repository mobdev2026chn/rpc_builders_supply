import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camerawesome/camerawesome_plugin.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../widgets/common.dart' show showSnack;
import 'face_detection.dart';
import 'face_guide_overlay.dart';
import 'face_photo.dart';
import 'face_scan_rules.dart';

// The live selfie scan of EktaHR (screens/attendance/selfie_camera_screen.dart),
// used to register a face and before every punch and break: the front camera
// with a guide oval, live ML Kit guidance, an automatic photo once one
// well-framed face is held, the photo's own checks (one face, not blurry), then
// the server's face check ([FaceCheck], EktaHR's onCaptured) while the camera
// is still open, so a refused face can be retaken at once. The photo file is
// deleted right after.

/// Returned by the scan when the in-app camera can't be used.
const Object _useSystemCamera = Object();

/// The server-side check of the captured photo (upright JPEG, cropped to the
/// guide): null to accept, or the reason to show on the camera and rescan.
typedef FaceCheck = Future<String?> Function(Uint8List jpeg);

/// Opens the live face scan for [title] (e.g. "Punch In"), showing [location]
/// on the camera. True once a live face passed the photo checks and
/// [onCaptured]; false when cancelled or failed.
Future<bool> verifyLiveFace(
  BuildContext context, {
  required String title,
  String? location,
  FaceCheck? onCaptured,
}) async {
  final result = await Navigator.of(context, rootNavigator: true).push<Object?>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => FaceScanScreen(title: title, location: location, onCaptured: onCaptured),
    ),
  );
  if (result == true) return true;
  if (identical(result, _useSystemCamera) && context.mounted) return _systemCameraCheck(context, onCaptured);
  return false;
}

/// EktaHR's fallback: a selfie from the phone's own camera app, held to the
/// same checks.
Future<bool> _systemCameraCheck(BuildContext context, FaceCheck? onCaptured) async {
  final XFile? picked;
  try {
    picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.front,
      imageQuality: 85,
      maxWidth: 1024,
    );
  } catch (_) {
    if (context.mounted) showSnack(context, 'Could not open camera. Please try again.');
    return false;
  }
  if (picked == null) return false;
  final still = await faceStillPhoto(picked.path);
  _deleteQuietly(picked.path);
  var issue = still.issue;
  if (issue == null && onCaptured != null) {
    final jpeg = still.jpeg;
    try {
      issue = jpeg == null ? 'Could not read the photo. Please try again.' : await onCaptured(jpeg);
    } catch (_) {
      issue = 'Could not verify your face. Please try again.';
    }
  }
  if (issue != null && context.mounted) showSnack(context, issue);
  return issue == null;
}

void _deleteQuietly(String path) {
  File(path).delete().then((_) {}, onError: (Object _) {});
}

/// A captured photo after [faceStillPhoto]'s checks.
class FaceStillPhoto {
  const FaceStillPhoto({this.issue, this.jpeg});

  /// Why the photo is refused; null when it passes.
  final String? issue;

  /// The photo upright and cropped to the guide (about 720 px), for the
  /// server; null when it couldn't be read.
  final Uint8List? jpeg;
}

/// The still photo's checks: exactly one face (trying the photo both ways up,
/// for front cameras that save it upside down), then sharpness. Passes when
/// ML Kit itself fails (a detector problem never blocks; the server checks).
Future<FaceStillPhoto> faceStillPhoto(String path) async {
  Uint8List working;
  try {
    final small = await FlutterImageCompress.compressWithFile(path, minWidth: 720, minHeight: 720, quality: 92);
    working = small != null && small.isNotEmpty ? small : await File(path).readAsBytes();
  } catch (_) {
    try {
      working = await File(path).readAsBytes();
    } catch (_) {
      return const FaceStillPhoto();
    }
  }
  final asIs = await FaceDetection.detectFromBytes(working);
  StillFaceResult? chosen;
  if (asIs != null && asIs.faceCount > 0 && !asIs.upsideDown) {
    chosen = asIs;
  } else {
    final flippedBytes = await compute(faceFlip180, working);
    final flipped = await FaceDetection.detectFromBytes(flippedBytes);
    if (flipped != null && flipped.faceCount > 0 && !flipped.upsideDown) {
      chosen = flipped;
      working = flippedBytes;
    } else if (asIs != null && asIs.faceCount > 0) {
      chosen = asIs;
    } else if ((flipped?.faceCount ?? 0) > 0) {
      chosen = flipped;
      working = flippedBytes;
    } else {
      chosen = asIs;
    }
  }
  if (chosen == null) return FaceStillPhoto(jpeg: working);
  final issue = FaceScanRules.stillPhotoIssue(chosen.faceCount);
  if (issue != null) return FaceStillPhoto(issue: issue);
  // Keep the full frame so backend anti-spoof (4.0x scale) retains background context.
  final sharpness = await compute(FaceSharpness.centerVariance, working);
  if (sharpness != null && sharpness < FaceSharpness.minVariance) {
    return const FaceStillPhoto(issue: FaceSharpness.blurryMessage);
  }
  return FaceStillPhoto(jpeg: working);
}

class FaceScanScreen extends StatefulWidget {
  const FaceScanScreen({super.key, required this.title, this.location, this.onCaptured});
  final String title;
  final String? location;
  final FaceCheck? onCaptured;

  @override
  State<FaceScanScreen> createState() => _FaceScanScreenState();
}

class _FaceScanScreenState extends State<FaceScanScreen> {
  static const _initTimeout = Duration(seconds: 8);
  static const _stuckAfter = Duration(seconds: 20);

  /// After a refused photo no new one is taken for this long, so the reason
  /// on the red banner can be read (it stays until the next photo).
  static const _errorHold = Duration(seconds: 5);

  Timer? _initTimer;
  Timer? _stuckTimer;
  Timer? _holdTimer;
  bool _holding = false;
  bool _cameraReady = false;
  bool _showTimeout = false;
  bool _showStuck = false;
  bool _closing = false;
  CameraState? _cameraState;

  bool _analyzing = false;
  bool _capturing = false;
  bool _checking = false;
  String _busyText = '';
  int _goodFrames = 0;
  int _liveFaces = -1;
  FaceGuidance _guidance = const FaceGuidance(FaceScanRules.alignMessage, FaceTone.idle);
  String? _scanError;

  @override
  void initState() {
    super.initState();
    _armInitTimer();
  }

  @override
  void dispose() {
    _initTimer?.cancel();
    _stuckTimer?.cancel();
    _holdTimer?.cancel();
    super.dispose();
  }

  /// The camera never produced a frame in time (failed to start, or the
  /// permission was refused): offer the phone's camera app instead.
  void _armInitTimer() {
    _initTimer?.cancel();
    _initTimer = Timer(_initTimeout, () {
      if (mounted && !_cameraReady) setState(() => _showTimeout = true);
    });
  }

  void _markCameraReady() {
    if (_cameraReady) return;
    _cameraReady = true;
    _initTimer?.cancel();
    if (mounted && _showTimeout) setState(() => _showTimeout = false);
    _armStuckTimer();
  }

  /// No photo after a while: show a link to the phone's camera app.
  void _armStuckTimer() {
    _stuckTimer?.cancel();
    _stuckTimer = Timer(_stuckAfter, () {
      if (mounted) setState(() => _showStuck = true);
    });
  }

  /// Takes the live camera out of the tree before popping, so its surface is
  /// not torn down mid-transition (a black flash on some phones).
  void _close(Object? result) {
    if (!mounted || _closing) return;
    setState(() => _closing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(result);
    });
  }

  Future<void> _analyzeFrame(AnalysisImage image) async {
    _markCameraReady();
    if (_analyzing || _capturing || _checking || _closing || !mounted) return;
    _analyzing = true;
    try {
      final face = await FaceDetection.detectLive(image);
      if (face == null || !mounted) return;
      final guidance = FaceScanRules.guidance(face);
      _goodFrames = guidance.ready && !_holding ? _goodFrames + 1 : 0;
      if (guidance != _guidance || face.count != _liveFaces) {
        setState(() {
          _guidance = guidance;
          _liveFaces = face.count;
        });
      }
      if (guidance.ready && _goodFrames >= FaceScanRules.goodFramesToCapture) _takePhoto();
    } finally {
      _analyzing = false;
    }
  }

  void _takePhoto() {
    if (_capturing || _liveFaces > 1) return;
    _cameraState?.when(
      onPhotoMode: (photo) {
        setState(() {
          _capturing = true;
          _scanError = null;
        });
        photo.takePhoto();
      },
      onPreparingCamera: (_) {},
      onVideoMode: (_) {},
      onVideoRecordingMode: (_) {},
      onPreviewMode: (_) {},
      onAnalysisOnlyMode: (_) {},
    );
  }

  Future<void> _checkPhoto(String path) async {
    setState(() {
      _checking = true;
      _busyText = 'Checking your face…';
    });
    FaceStillPhoto still;
    try {
      still = await faceStillPhoto(path);
    } catch (_) {
      still = const FaceStillPhoto();
    }
    _deleteQuietly(path);
    var issue = still.issue;
    final check = widget.onCaptured;
    if (issue == null && check != null && mounted) {
      setState(() => _busyText = 'Verifying your face…');
      final jpeg = still.jpeg;
      try {
        issue = jpeg == null ? 'Could not read the photo. Please try again.' : await check(jpeg);
      } catch (_) {
        issue = 'Could not verify your face. Please try again.';
      }
    }
    if (!mounted) return;
    if (issue == null) return _close(true);
    setState(() {
      _checking = false;
      _scanError = issue;
      _resetScan();
    });
    _holdCapture();
  }

  /// Live guidance carries on, but no photo is taken for [_errorHold].
  void _holdCapture() {
    _holding = true;
    _holdTimer?.cancel();
    _holdTimer = Timer(_errorHold, () => _holding = false);
  }

  void _resetScan() {
    _capturing = false;
    _goodFrames = 0;
    _guidance = const FaceGuidance(FaceScanRules.alignMessage, FaceTone.idle);
    _showStuck = false;
    if (_cameraReady) _armStuckTimer();
  }

  Color _toneColor(PanelColors c) => switch (_guidance.tone) {
    FaceTone.idle => c.action,
    FaceTone.adjust => c.danger,
    FaceTone.ready => c.success,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(null);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => _close(null),
          ),
          title: Text(
            widget.title,
            style: AppFonts.panel(size: 17, weight: FontWeight.w600, color: Colors.white),
          ),
        ),
        body: _closing
            ? const SizedBox.shrink()
            : Stack(
                fit: StackFit.expand,
                children: [
                  CameraAwesomeBuilder.awesome(
                    topActionsBuilder: (_) => const SizedBox.shrink(),
                    bottomActionsBuilder: (state) {
                      _cameraState = state;
                      return const SizedBox.shrink();
                    },
                    progressIndicator: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: c.action),
                          const SizedBox(height: 16),
                          Text('Opening camera…', style: AppFonts.panel(size: 14, color: Colors.white70)),
                        ],
                      ),
                    ),
                    saveConfig: SaveConfig.photo(
                      pathBuilder: (sensors) async {
                        final dir = await getTemporaryDirectory();
                        return SingleCaptureRequest(
                          '${dir.path}/face_scan_${DateTime.now().millisecondsSinceEpoch}.jpg',
                          sensors.first,
                        );
                      },
                      mirrorFrontCamera: true,
                    ),
                    sensorConfig: SensorConfig.single(
                      sensor: Sensor.position(SensorPosition.front),
                      aspectRatio: CameraAspectRatios.ratio_4_3,
                    ),
                    previewFit: CameraPreviewFit.contain,
                    availableFilters: const [],
                    imageAnalysisConfig: AnalysisConfig(
                      androidOptions: const AndroidAnalysisOptions.nv21(width: 350),
                      cupertinoOptions: const CupertinoAnalysisOptions.bgra8888(),
                      autoStart: true,
                      maxFramesPerSecond: 4,
                    ),
                    onImageForAnalysis: _analyzeFrame,
                    onMediaCaptureEvent: (event) {
                      _markCameraReady();
                      if (event.status == MediaCaptureStatus.failure) {
                        if (mounted) setState(_resetScan);
                        return;
                      }
                      if (event.status != MediaCaptureStatus.success || !event.isPicture) return;
                      event.captureRequest.when(
                        single: (single) {
                          final path = single.file?.path;
                          if (path != null && mounted) _checkPhoto(path);
                        },
                        multiple: (_) {},
                      );
                    },
                  ),
                  _overlay(c),
                  if (_checking) _busyOverlay(_busyText),
                  if (_showTimeout) _timeoutOverlay(c),
                ],
              ),
      ),
    );
  }

  Widget _overlay(PanelColors c) {
    final color = _toneColor(c);
    final location = (widget.location ?? '').trim();
    return SafeArea(
      child: Column(
        children: [
          const SizedBox(height: 12),
          _statusPill(c),
          if (location.isNotEmpty) ...[const SizedBox(height: 8), _locationPill(location)],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    _guidance.message,
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(
                      size: 16,
                      weight: FontWeight.w700,
                      color: color,
                      letterSpacing: 0.3,
                    ).copyWith(shadows: const [Shadow(color: Colors.black54, blurRadius: 6)]),
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: FittedBox(
                    child: FaceGuideOverlay(color: color, showSuccessTick: _capturing),
                  ),
                ),
              ],
            ),
          ),
          if (_scanError != null) _errorBanner(c, _scanError!),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            child: _showStuck
                ? TextButton.icon(
                    onPressed: () => _close(_useSystemCamera),
                    icon: const Icon(Icons.camera_alt_outlined, color: Colors.white70),
                    label: Text(
                      'Trouble scanning? Use device camera',
                      style: AppFonts.panel(size: 14, color: Colors.white70),
                    ),
                  )
                : const SizedBox(height: 40),
          ),
        ],
      ),
    );
  }

  Widget _statusPill(PanelColors c) {
    final warn = _liveFaces > 1;
    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: warn ? c.danger.withValues(alpha: 0.92) : Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: warn ? Colors.white30 : c.action.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          warn
              ? const Icon(Icons.error_outline_rounded, color: Colors.white, size: 16)
              : Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: c.action),
                ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              warn ? 'Keep only your face in frame' : 'READY TO SCAN',
              textAlign: TextAlign.center,
              style: AppFonts.panel(size: 11, weight: FontWeight.w700, color: Colors.white, letterSpacing: 1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _locationPill(String location) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.location_on_outlined, color: Colors.white70, size: 14),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              location,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 12, color: Colors.white),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _errorBanner(PanelColors c, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: c.danger.withValues(alpha: 0.92), borderRadius: BorderRadius.circular(14)),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: Colors.white, height: 1.3),
      ),
    ),
  );

  Widget _busyOverlay(String text) => Positioned.fill(
    child: ColoredBox(
      color: Colors.black.withValues(alpha: 0.55),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 16),
            Text(
              text,
              style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: Colors.white),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _timeoutOverlay(PanelColors c) => Material(
    color: Colors.black87,
    child: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.camera_alt_outlined, size: 48, color: Colors.white54),
              const SizedBox(height: 16),
              Text(
                'Camera is taking too long',
                textAlign: TextAlign.center,
                style: AppFonts.panel(size: 18, weight: FontWeight.w600, color: Colors.white),
              ),
              const SizedBox(height: 8),
              Text(
                'Allow camera access, or use your device camera to take the selfie.',
                textAlign: TextAlign.center,
                style: AppFonts.panel(size: 14, color: Colors.white70),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () {
                      setState(() => _showTimeout = false);
                      _armInitTimer();
                    },
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: const Text('Retry'),
                  ),
                  const SizedBox(width: 16),
                  FilledButton(
                    onPressed: () => _close(_useSystemCamera),
                    style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                    child: const Text('Use device camera'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
