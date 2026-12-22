import 'dart:convert';
import 'dart:typed_data';

import '../../../../core/utils/json.dart';
import '../hr_repository.dart';

// The live face attendance API (Backend routes/faceAttendance.route.js, ported
// from EHRMS): register the face once, match a live selfie before each punch or
// break for a one-time face pass, then punch / break with that pass.

/// TEMPORARY: every punch and break asks for the live selfie, whatever the
/// shift's Allow Selfie switch in HR Settings says. Set to false to follow
/// the switch again.
const bool forceSelfieTemporarily = true;

/// The punch card actions, as the face API names them.
class FaceAction {
  FaceAction._();
  static const punchIn = 'punch-in';
  static const punchOut = 'punch-out';
  static const breakStart = 'break-start';
  static const breakEnd = 'break-end';
}

/// GET /attendance/face/status.
class FaceStatus {
  FaceStatus(this.raw);
  final Json raw;

  bool get enrolled => raw['enrolled'] == true;
  bool get allowSelfie => forceSelfieTemporarily || raw['allowSelfie'] == true;
  bool get allowGeolocation => raw['allowGeolocation'] != false;

  /// How many face samples are registered.
  int get samples => (numOrNull(raw, const ['samples']) ?? 0).toInt();
  DateTime? get enrolledAt => dateOrNull(raw, const ['enrolledAt']);

  /// The photo taken at registration.
  String get enrollImageUrl => str(raw, const ['enrollImageUrl']);

  /// HR / SuperAdmin: may see everyone's selfies and reset registered faces.
  bool get canManageFaces => raw['canManageFaces'] == true;
}

/// "Punch In" for 'punch-in', and so on.
String faceActionLabel(String action) => switch (action) {
  FaceAction.punchIn => 'Punch In',
  FaceAction.punchOut => 'Punch Out',
  FaceAction.breakStart => 'Break Start',
  FaceAction.breakEnd => 'Break End',
  _ => action,
};

/// GET /attendance/face/logs: the verified selfie behind one punch or break.
class FaceLog {
  FaceLog(this.raw);
  final Json raw;

  String get id => str(raw, const ['_id', 'id']);
  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName']);
  String get action => str(raw, const ['action']);
  String get date => str(raw, const ['date']);
  String get selfieUrl => str(raw, const ['selfieUrl']);

  /// Distance to the registered face: lower is closer; 0.50 or less is a match.
  double? get distance => numOrNull(raw, const ['distance'])?.toDouble();

  /// When the punch / break went through.
  DateTime? get at => dateOrNull(raw, const ['usedAt', 'createdAt']);

  /// Search on name, employee ID and action.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [employeeName, employeeId, faceActionLabel(action)].any((v) => v.toLowerCase().contains(q));
  }
}

/// GET /attendance/face/enrollments: one registered face.
class FaceEnrollment {
  FaceEnrollment(this.raw);
  final Json raw;

  String get employeeId => str(raw, const ['employeeId']);
  String get employeeName => str(raw, const ['employeeName']);
  String get enrollImageUrl => str(raw, const ['enrollImageUrl']);
  DateTime? get enrolledAt => dateOrNull(raw, const ['enrolledAt']);
  int get samples => (numOrNull(raw, const ['samples']) ?? 0).toInt();

  /// What the reset call takes: the employee code, else the record id.
  String get resetKey => employeeId.isNotEmpty ? employeeId : str(raw, const ['employee']);

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return employeeName.toLowerCase().contains(q) || employeeId.toLowerCase().contains(q);
  }
}

/// POST /attendance/face/verify: a match carries the face pass.
class FaceVerifyResult {
  FaceVerifyResult(this.raw);
  final Json raw;

  bool get match => raw['match'] == true && facePass.isNotEmpty;
  bool get enrolled => raw['enrolled'] != false;
  String get facePass => str(raw, const ['facePass']);
  String get message => str(raw, const ['message']);

  /// Why the selfie was refused, for the camera; null on a match.
  String? get issue => match ? null : (message.isNotEmpty ? message : 'Face not matching. Please try again.');
}

/// The shift's attendance switches (HR Settings → shift template), from
/// /attendance/me-context: Allow Selfie is off and Allow Geolocation on unless
/// set ([forceSelfieTemporarily] turns the selfie on for now).
class ShiftAttendanceRules {
  const ShiftAttendanceRules({required this.allowSelfie, required this.allowGeolocation});

  factory ShiftAttendanceRules.of(Json meContext) {
    final shift = asJson(meContext['shift']);
    return ShiftAttendanceRules(
      allowSelfie: forceSelfieTemporarily || shift['allowSelfie'] == true,
      allowGeolocation: shift['allowGeolocation'] != false,
    );
  }

  final bool allowSelfie;
  final bool allowGeolocation;
}

/// A JPEG as the data URL the face API takes.
String faceDataUrl(Uint8List jpeg) => 'data:image/jpeg;base64,${base64Encode(jpeg)}';

extension FaceAttendanceApi on HrRepository {
  Future<FaceStatus> faceStatus() async => FaceStatus(asJson(await api.get('/attendance/face/status')));

  /// One-time registration from a live selfie.
  Future<Json> enrollFace(Uint8List jpeg) async => asJson(
    await api.post(
      '/attendance/face/enroll',
      body: {
        'selfies': [faceDataUrl(jpeg)],
      },
    ),
  );

  Future<FaceVerifyResult> verifyFace(Uint8List jpeg, String action) async => FaceVerifyResult(
    asJson(await api.post('/attendance/face/verify', body: {'selfie': faceDataUrl(jpeg), 'action': action})),
  );

  /// The punch / break [action] with the same body as /attendance/[action],
  /// behind the face pass.
  Future<Json> faceAttendance(String action, Json body, String facePass) async =>
      asJson(await api.post('/attendance/face/$action', body: body, headers: {'X-Face-Pass': facePass}));

  /// HR: the verified selfies of punches and breaks from [from] to [to] (YYYY-MM-DD).
  Future<List<FaceLog>> faceLogs({String? from, String? to}) async => listFrom(
    await api.get('/attendance/face/logs', query: {'fromDate': from, 'toDate': to}),
  ).map(FaceLog.new).toList();

  /// HR: every registered face.
  Future<List<FaceEnrollment>> faceEnrollments() async =>
      listFrom(await api.get('/attendance/face/enrollments')).map(FaceEnrollment.new).toList();

  /// HR: clears an employee's registered face so they can register again.
  Future<Json> resetFace(String employeeId) async =>
      asJson(await api.delete('/attendance/face/enroll/${Uri.encodeComponent(employeeId)}'));
}
