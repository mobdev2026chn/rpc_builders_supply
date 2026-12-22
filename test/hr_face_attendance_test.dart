import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:rpc_builders_supply/core/network/api_client.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/features/staff/hr/employee_punch_card.dart';
import 'package:rpc_builders_supply/features/staff/hr/face/face_api.dart';
import 'package:rpc_builders_supply/features/staff/hr/face/face_enrollment.dart';
import 'package:rpc_builders_supply/features/staff/hr/face/face_photo.dart';
import 'package:rpc_builders_supply/features/staff/hr/face/face_scan_rules.dart';
import 'package:rpc_builders_supply/features/staff/hr/hr_repository.dart';

// The live face check before punches and breaks (EktaHR selfie camera checks,
// the EHRMS face API) and the order of the checks on the punch card.

const _good = LivePrimaryFace(count: 1, sizeRatio: 0.3, headYaw: 2, eyesOpen: true, occluded: false, brightness: 120);

/// The server's replies when it has no face API, and when the login has no
/// employee record.
final _routeMissing = ApiException('Route not found: /api/attendance/face/status', statusCode: 404);
final _noEmployee = ApiException('Employee record not found.', statusCode: 404);

LivePrimaryFace _with({
  int count = 1,
  double sizeRatio = 0.3,
  double centerX = 0.5,
  double centerY = 0.5,
  double? headYaw = 2,
  bool? eyesOpen = true,
  bool? occluded = false,
  double? brightness = 120,
}) => LivePrimaryFace(
  count: count,
  sizeRatio: sizeRatio,
  centerX: centerX,
  centerY: centerY,
  headYaw: headYaw,
  eyesOpen: eyesOpen,
  occluded: occluded,
  brightness: brightness,
);

Uint8List _jpg(img.Image im) => Uint8List.fromList(img.encodeJpg(im, quality: 95));

void main() {
  group('live scan guidance (EktaHR selfie_camera_screen.dart)', () {
    test('a well-framed single face is ready to capture', () {
      final g = FaceScanRules.guidance(_good);
      expect(g.ready, isTrue);
      expect(g.message, 'Hold Still…');
    });

    test('each problem gets its own prompt, in EktaHR order', () {
      String m(LivePrimaryFace f) => FaceScanRules.guidance(f).message;
      expect(FaceScanRules.guidance(_with(count: 0)).tone, FaceTone.idle);
      expect(m(_with(count: 0)), 'Align Face Inside Guide');
      expect(m(_with(count: 2)), 'Ensure Only 1 Face Visible');
      expect(m(_with(sizeRatio: 0.05)), 'Come Closer');
      expect(m(_with(sizeRatio: 0.6)), 'Move Back a Little');
      expect(m(_with(brightness: 20)), 'Too Dark – Find Better Light');
      expect(m(_with(centerX: 0.9)), 'Center Your Face');
      expect(m(_with(centerY: 0.1)), 'Center Your Face');
      expect(m(_with(occluded: true)), 'Face Covered! Remove Cover');
      expect(m(_with(headYaw: -40)), 'Look Straight at Camera');
      expect(m(_with(eyesOpen: false)), 'Keep Your Eyes Open');
      // Several problems at once: the first in the list wins.
      expect(m(_with(count: 2, sizeRatio: 0.05, eyesOpen: false)), 'Ensure Only 1 Face Visible');
    });

    test('unknown signals never block', () {
      expect(
        FaceScanRules.guidance(_with(headYaw: null, eyesOpen: null, occluded: null, brightness: null)).ready,
        isTrue,
      );
    });

    test('limits sit exactly on EktaHR thresholds', () {
      expect(FaceScanRules.guidance(_with(sizeRatio: 0.10)).ready, isTrue);
      expect(FaceScanRules.guidance(_with(sizeRatio: 0.45)).ready, isTrue);
      expect(FaceScanRules.guidance(_with(headYaw: 35)).ready, isTrue);
      expect(FaceScanRules.guidance(_with(brightness: 45)).ready, isTrue);
      expect(FaceScanRules.guidance(_with(centerX: 0.85)).ready, isTrue);
    });
  });

  group('face signals', () {
    test('eyes open when either eye reads at least 0.4', () {
      expect(FaceScanRules.eyesOpen(null, null), isNull);
      expect(FaceScanRules.eyesOpen(0.1, 0.45), isTrue);
      expect(FaceScanRules.eyesOpen(0.4, null), isTrue);
      expect(FaceScanRules.eyesOpen(0.1, 0.2), isFalse);
    });

    test('occluded when a central landmark or both cheeks are missing', () {
      bool? occ({
        bool any = true,
        bool l = true,
        bool r = true,
        bool nose = true,
        bool mouth = true,
        bool cheek = true,
      }) =>
          FaceScanRules.occluded(anyLandmark: any, leftEye: l, rightEye: r, nose: nose, mouth: mouth, anyCheek: cheek);
      expect(occ(), isFalse);
      expect(occ(any: false, l: false), isNull);
      expect(occ(l: false), isTrue);
      expect(occ(nose: false), isTrue);
      expect(occ(mouth: false), isTrue);
      expect(occ(cheek: false), isTrue);
    });

    test('the still photo needs exactly one face', () {
      expect(FaceScanRules.stillPhotoIssue(0), FaceScanRules.noFaceMessage);
      expect(FaceScanRules.stillPhotoIssue(2), FaceScanRules.multipleFacesMessage);
      expect(FaceScanRules.stillPhotoIssue(1), isNull);
    });

    test('frame brightness reads the middle of NV21 and BGRA frames', () {
      final nv21 = Uint8List(64 * 64)..fillRange(0, 64 * 64, 200);
      expect(FaceScanRules.meanLuma(nv21, 64, 64, 64, bgra: false), 200);
      final bgra = Uint8List(32 * 32 * 4);
      for (var i = 0; i < bgra.length; i += 4) {
        bgra[i] = 10; // B
        bgra[i + 1] = 100; // G
        bgra[i + 2] = 200; // R
      }
      expect(
        FaceScanRules.meanLuma(bgra, 32, 32, 32 * 4, bgra: true),
        closeTo(0.114 * 10 + 0.587 * 100 + 0.299 * 200, 1e-9),
      );
      expect(FaceScanRules.meanLuma(nv21, 0, 64, 64, bgra: false), isNull);
    });
  });

  group('photo processing (EktaHR image_sharpness.dart)', () {
    test('a detailed photo is sharp, a flat one is blurry', () {
      final sharp = img.Image(width: 200, height: 200);
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 200; x++) {
          final on = ((x ~/ 4) + (y ~/ 4)).isEven;
          sharp.setPixelRgb(x, y, on ? 255 : 0, on ? 255 : 0, on ? 255 : 0);
        }
      }
      final flat = img.Image(width: 200, height: 200)..clear(img.ColorRgb8(128, 128, 128));
      expect(FaceSharpness.centerVariance(_jpg(sharp))!, greaterThan(FaceSharpness.minVariance));
      expect(FaceSharpness.centerVariance(_jpg(flat))!, lessThan(FaceSharpness.minVariance));
      expect(FaceSharpness.centerVariance(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('crop keeps the guide box; the flip turns the photo over', () {
      final im = img.Image(width: 100, height: 200)..clear(img.ColorRgb8(0, 0, 0));
      im.setPixelRgb(0, 0, 255, 255, 255);
      final cropped = img.decodeJpg(faceCropOnly(_jpg(im)))!;
      expect((cropped.width, cropped.height), (82, 180));
      final turned = img.decodeJpg(faceRotate180AndCrop(_jpg(im)))!;
      expect((turned.width, turned.height), (82, 180));
      final flipped = img.decodeJpg(faceFlip180(_jpg(im)))!;
      expect((flipped.width, flipped.height), (100, 200));
      expect(flipped.getPixel(99, 199).r, greaterThan(150));
      final junk = Uint8List.fromList([9, 9, 9]);
      expect(faceCropOnly(junk), same(junk));
    });
  });

  group('punch and break checks: location, geofence, then the face check', () {
    const inside = HrGeofence(valid: true, distanceMeters: 12, allowedRadiusMeters: 250);
    const outside = HrGeofence(valid: false, error: 'Outside permitted radius');

    Future<(HrAttendanceFix?, List<String>)> run({
      bool locate = true,
      bool checkGeofence = true,
      bool face = true,
      Object? locationError,
      HrGeofence geo = inside,
      String? facePass = 'pass-1',
    }) async {
      final steps = <String>[];
      final fix = await hrVerifyAttendance(
        locate: locate,
        checkGeofence: checkGeofence,
        position: () async {
          steps.add('locate');
          if (locationError != null) throw locationError;
          return (lat: 11.66, lng: 78.14);
        },
        addressOf: (lat, lng) async {
          steps.add('address');
          return 'Salem, Tamil Nadu';
        },
        geofence: (lat, lng) {
          steps.add('geofence');
          return geo;
        },
        faceCheck: face
            ? (address) async {
                steps.add('face:$address');
                return facePass;
              }
            : null,
        onLocationError: (e) => steps.add('locationError'),
        onBlocked: (m) => steps.add('blocked:$m'),
        onAddress: (a) => steps.add('shown:$a'),
      );
      return (fix, steps);
    }

    test('all on: location, geofence, face; the pass goes with the punch', () async {
      final (fix, steps) = await run();
      expect(steps, ['locate', 'address', 'shown:Salem, Tamil Nadu', 'geofence', 'face:Salem, Tamil Nadu']);
      expect((fix!.lat, fix.lng, fix.address, fix.facePass), (11.66, 78.14, 'Salem, Tamil Nadu', 'pass-1'));
      expect(fix.geofence!.distanceMeters, 12);
    });

    test('Allow Selfie off: no face check, no pass (the plain API is used)', () async {
      final (fix, steps) = await run(face: false);
      expect(steps, ['locate', 'address', 'shown:Salem, Tamil Nadu', 'geofence']);
      expect(fix!.facePass, isNull);
    });

    test('Allow Geolocation off on a punch: located but not geofenced', () async {
      final (fix, steps) = await run(checkGeofence: false);
      expect(steps, ['locate', 'address', 'shown:Salem, Tamil Nadu', 'face:Salem, Tamil Nadu']);
      expect(fix!.geofence, isNull);
      expect(fix.lat, 11.66);
    });

    test('Allow Geolocation off on a break: straight to the face check', () async {
      final (fix, steps) = await run(locate: false, checkGeofence: false);
      expect(steps, ['face:']);
      expect((fix!.lat, fix.address, fix.facePass), (null, '', 'pass-1'));
    });

    test('no location: no geofence and no face check', () async {
      final (fix, steps) = await run(locationError: const LocationServiceDisabledException());
      expect(fix, isNull);
      expect(steps, ['locate', 'locationError']);
    });

    test('outside the branch: blocked before the camera opens', () async {
      final (fix, steps) = await run(geo: outside);
      expect(fix, isNull);
      expect(steps.last, 'blocked:Outside permitted radius');
      expect(steps.where((s) => s.startsWith('face:')), isEmpty);
    });

    test('a cancelled or refused face check stops the punch quietly', () async {
      final (fix, steps) = await run(facePass: null);
      expect(fix, isNull);
      expect(steps.last, startsWith('face:'));
      expect(steps.where((s) => s.startsWith('blocked')), isEmpty);
    });

    test('EktaHR location prompts, else the web message', () {
      expect(
        hrLocationError(const LocationServiceDisabledException(), 'Punch In'),
        'Location services are disabled. Turn on location to Punch In.',
      );
      expect(
        hrLocationError(const PermissionDeniedException('denied'), 'Start Break'),
        'Location permission is required to Start Break.',
      );
      expect(hrLocationError(Exception('timeout'), 'Punch Out'), 'Please turn on location services to Punch Out.');
    });
  });

  group('face API (Backend /attendance/face, as EHRMS)', () {
    test('the shift switches default to selfie off (on for now), geolocation on', () {
      final none = ShiftAttendanceRules.of(const {});
      expect((none.allowSelfie, none.allowGeolocation), (forceSelfieTemporarily, true));
      expect(FaceStatus(const {}).allowSelfie, forceSelfieTemporarily);
      final set = ShiftAttendanceRules.of(const {
        'shift': {'allowSelfie': true, 'allowGeolocation': false},
      });
      expect((set.allowSelfie, set.allowGeolocation), (true, false));
    });

    test('status and verify replies', () {
      final status = FaceStatus(const {'enrolled': true, 'allowSelfie': true});
      expect((status.enrolled, status.allowSelfie, status.allowGeolocation), (true, true, true));
      final ok = FaceVerifyResult(const {'match': true, 'facePass': 'abc', 'message': 'Face verified'});
      expect((ok.match, ok.facePass, ok.issue), (true, 'abc', null));
      final no = FaceVerifyResult(const {'match': false, 'message': 'Spoof Alert! Digital screens are not allowed.'});
      expect(no.issue, 'Spoof Alert! Digital screens are not allowed.');
      expect(FaceVerifyResult(const {'match': true}).match, isFalse, reason: 'a match without a pass is no match');
      expect(FaceVerifyResult(const {'match': false}).issue, 'Face not matching. Please try again.');
      expect(FaceVerifyResult(const {'match': false, 'enrolled': false}).enrolled, isFalse);
    });

    test('a registered face is recognised from the 409 reply', () {
      expect(
        faceAlreadyRegistered(
          ApiException(
            'Your face is already registered.',
            statusCode: 409,
            data: {
              'code': 'FACE_ALREADY_ENROLLED',
              'details': {'alreadyEnrolled': true},
            },
          ),
        ),
        isTrue,
      );
      expect(
        faceAlreadyRegistered(ApiException('This face is already registered to another employee', statusCode: 409)),
        isFalse,
      );
      expect(faceAlreadyRegistered(Exception('x')), isFalse);
    });

    test('the selfie goes as a JPEG data URL', () {
      expect(faceDataUrl(Uint8List.fromList([1, 2, 3])), 'data:image/jpeg;base64,AQID');
    });

    test('a server without the face API says so', () {
      expect(hrFaceApiError(_routeMissing), contains('not set up on the server'));
      expect(hrFaceApiError(_noEmployee), 'Employee record not found.');
      expect(hrFaceApiError(ApiException('Face service is down', statusCode: 503)), 'Face service is down');
      expect(hrFaceApiError(Exception('x')), contains('not available'));
    });

    group('which face check runs', () {
      Future<(String?, List<String>)> run(Future<FaceStatus> Function() status, {bool scanned = true}) async {
        final calls = <String>[];
        final pass = await hrFaceCheck(
          status: status,
          serverCheck: (s) async {
            calls.add('server');
            return 'PASS';
          },
          phoneScan: () async {
            calls.add('phone');
            return scanned;
          },
          onError: (e) => calls.add('error'),
        );
        return (pass, calls);
      }

      test('with the face API: the server match, and the pass goes with the punch', () async {
        final (pass, calls) = await run(() async => FaceStatus(const {'enrolled': true}));
        expect(pass, 'PASS');
        expect(calls, ['server']);
        expect(const HrAttendanceFix(facePass: 'PASS').serverFacePass, isTrue);
      });

      test('no face API on the server (404): the live scan still opens, then the plain API', () async {
        final (pass, calls) = await run(() async => throw _routeMissing);
        expect(pass, hrPhoneOnlyFaceCheck);
        expect(calls, ['phone']);
        expect(const HrAttendanceFix(facePass: hrPhoneOnlyFaceCheck).serverFacePass, isFalse);
        expect(const HrAttendanceFix().serverFacePass, isFalse);
      });

      test('a cancelled phone-only scan stops the punch quietly', () async {
        final (pass, calls) = await run(() async => throw _routeMissing, scanned: false);
        expect(pass, isNull);
        expect(calls, ['phone']);
      });

      test('any other failure is shown, with no camera', () async {
        final (pass, calls) = await run(() async => throw ApiException('Face service is down', statusCode: 503));
        expect(pass, isNull);
        expect(calls, ['error']);
      });

      test('no employee record is not a missing face API: shown, with no camera', () async {
        final (pass, calls) = await run(() async => throw _noEmployee);
        expect(pass, isNull);
        expect(calls, ['error']);
      });
    });

    group('no face saved against the employee (EktaHR FaceEnrollmentGate)', () {
      Future<bool?> ask(WidgetTester tester, {required bool enrolled}) async {
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.panel(dark: false),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await ensureFaceRegistered(
                  context,
                  HrRepository(ApiClient()),
                  enrolled: enrolled,
                  actionLabel: 'punch in',
                ),
                child: const Text('Punch In'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Punch In'));
        await tester.pumpAndSettle();
        return result;
      }

      testWidgets('Punch In asks to register the face first', (tester) async {
        await ask(tester, enrolled: false);
        expect(find.text('Register Your Face'), findsOneWidget);
        expect(
          find.text(
            'Your face is not registered yet. Please register your face once before punch in '
            'so your attendance can be verified.',
          ),
          findsOneWidget,
        );
        expect(find.text('Register Face'), findsOneWidget);
      });

      testWidgets('declining stops the punch', (tester) async {
        await ask(tester, enrolled: false);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Register Your Face'), findsNothing);
      });

      testWidgets('a registered employee goes straight to the face check', (tester) async {
        expect(await ask(tester, enrolled: true), isTrue);
        expect(find.text('Register Your Face'), findsNothing);
      });
    });
  });
}
