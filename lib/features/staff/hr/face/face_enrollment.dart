import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../widgets/common.dart' show showSnack;
import '../../widgets/panel_form.dart' show confirmAction;
import '../hr_repository.dart';
import 'face_api.dart';
import 'face_scan_screen.dart';

// EktaHR's FaceEnrollmentGate (utils/face_enrollment_gate.dart) and
// FaceEnrollScreen: before the first face check the employee registers their
// face once, with the same live scan; the server keeps it as the face every
// later punch and break is matched against.

/// Whether a failed enroll call means the face was registered already.
bool faceAlreadyRegistered(Object error) {
  if (error is! ApiException) return false;
  final data = error.data;
  if (data is! Map) return false;
  final details = data['details'];
  return data['code'] == 'FACE_ALREADY_ENROLLED' || (details is Map && details['alreadyEnrolled'] == true);
}

/// True when the face is registered, already ([enrolled]) or just now; asks
/// first, as EktaHR does, before [actionLabel] ("punch in", "start your break").
Future<bool> ensureFaceRegistered(
  BuildContext context,
  HrRepository repo, {
  required bool enrolled,
  required String actionLabel,
}) async {
  if (enrolled) return true;
  final proceed = await confirmAction(
    context,
    title: 'Register Your Face',
    message:
        'Your face is not registered yet. Please register your face once before $actionLabel '
        'so your attendance can be verified.',
    confirmLabel: 'Register Face',
  );
  if (!proceed || !context.mounted) return false;
  return registerFace(context, repo);
}

/// The registration scan itself: true once the face is registered.
Future<bool> registerFace(BuildContext context, HrRepository repo) async {
  var already = false;
  final done = await verifyLiveFace(
    context,
    title: 'Register Face',
    onCaptured: (jpeg) async {
      try {
        await repo.enrollFace(jpeg);
        return null;
      } catch (e) {
        if (faceAlreadyRegistered(e)) {
          already = true;
          return null;
        }
        return e is ApiException ? e.message : 'Could not register your face. Please try again.';
      }
    },
  );
  if (done && context.mounted) {
    showSnack(context, already ? 'Your face is already registered.' : 'Face registered successfully.');
  }
  return done;
}
