import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../widgets/map_location_picker.dart' show reverseGeocodeSpot;
import '../widgets/staff_widgets.dart';
import 'attendance/attendance_models.dart' show formatTime12h;
import 'face/face_api.dart';
import 'face/face_enrollment.dart';
import 'face/face_scan_screen.dart';
import 'hr_models.dart';
import 'hr_repository.dart';

// The web's EmployeePunchCard (components/elements/forpanel), shown on the HR
// dashboard: the signed-in employee's name, ID, designation and branch, a
// live clock, today's break minutes and location, and the Leave Request,
// Punch In / Punch Out and Start / End Break buttons. Mobile also lists the
// punch-in / punch-out time and each break of the day, as the web's
// attendance day details do. Punching checks the phone's location against
// the branch geofence (utils/attendanceCalculations.js) before calling
// /attendance/punch-in or /punch-out. Hidden for SuperAdmin, Vendor and Agent.
//
// Mobile only (as in the EktaHR app), following the shift's switches in HR
// Settings: with Allow Selfie on, every punch and break needs a live face
// match (registered once, then checked by /attendance/face/verify) and goes
// through /attendance/face/* with the face pass; with Allow Geolocation on,
// breaks get the location and geofence checks too.

// ─── attendanceCalculations.js / locationService.js ──────────────────────────

/// `calculateDistanceMeters`: haversine distance in metres.
double hrDistanceMeters(num lat1, num lon1, num lat2, num lon2) {
  double toRad(num deg) => deg * math.pi / 180;
  const r = 6371000.0;
  final dLat = toRad(lat2 - lat1);
  final dLon = toRad(lon2 - lon1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(toRad(lat1)) * math.cos(toRad(lat2)) * math.sin(dLon / 2) * math.sin(dLon / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return r * c;
}

/// `resolveEmployeeBranch`: the branch named (or id'd, or district-matched)
/// on the employee (`branch` or `workLocation`).
Json? hrResolveEmployeeBranch(Json employee, List<Json> branches) {
  final b = str(employee, const ['branch', 'workLocation']);
  if (b.isEmpty) return null;
  final key = b.trim().toLowerCase();
  for (final br in branches) {
    if (str(br, const ['branchName']).toLowerCase() == key || str(br, const ['branchId']).toLowerCase() == key) {
      return br;
    }
  }
  for (final br in branches) {
    if (str(br, const ['district']).toLowerCase() == key) {
      return br;
    }
  }
  return null;
}

/// The result of [hrValidateBranchGeofence].
class HrGeofence {
  const HrGeofence({required this.valid, this.branch, this.distanceMeters, this.allowedRadiusMeters, this.error = ''});
  final bool valid;
  final Json? branch;
  final int? distanceMeters;
  final num? allowedRadiusMeters;
  final String error;
}

/// `validateBranchGeofence`: within the branch's allowed radius (default 250 m)?
HrGeofence hrValidateBranchGeofence({
  required Json employee,
  required List<Json> branches,
  required double lat,
  required double lng,
}) {
  final branch = hrResolveEmployeeBranch(employee, branches);
  if (branch == null) {
    final assigned = str(employee, const ['branch']);
    return HrGeofence(
      valid: false,
      error: assigned.isNotEmpty
          ? 'Assigned branch "$assigned" was not found in HR Branch Settings.'
          : 'No branch is assigned to your employee profile. Please contact HR.',
    );
  }
  final radius = _jsTruthyNum(branch['allowedRadiusMeters']) ?? 250;
  final bLat = _finite(branch['latitude']);
  final bLng = _finite(branch['longitude']);
  if (bLat == null || bLng == null) {
    return HrGeofence(
      valid: false,
      branch: branch,
      allowedRadiusMeters: radius,
      error: 'Coordinates are not configured for branch "${str(branch, const ['branchName'])}". Please contact HR.',
    );
  }
  final distance = hrDistanceMeters(lat, lng, bLat, bLng).round();
  final valid = distance <= radius;
  return HrGeofence(
    valid: valid,
    branch: branch,
    distanceMeters: distance,
    allowedRadiusMeters: radius,
    error: valid
        ? ''
        : 'Outside permitted radius: you are ${distance}m away from ${str(branch, const ['branchName'])} '
              '(allowed: ${_js(radius)}m).',
  );
}

/// JS `Number(v)` when finite: a missing value is `NaN`, '' is 0.
double? _finite(Object? v) {
  if (v == null) return null;
  if (v is num) return v.isFinite ? v.toDouble() : null;
  final t = '$v'.trim();
  if (t.isEmpty) return 0;
  final n = double.tryParse(t);
  return n != null && n.isFinite ? n : null;
}

/// `Number(v) || null`.
num? _jsTruthyNum(Object? v) {
  final n = v is num ? v : num.tryParse('${v ?? ''}'.trim());
  return n == null || n == 0 || n.isNaN ? null : n;
}

/// A number as JS prints it (12, 12.5 — never 12.0).
String _js(Object? v) {
  if (v is num) return v == v.truncate() ? '${v.toInt()}' : '$v';
  return '${v ?? ''}';
}

/// `formatAddress` of locationService.js: road, area, city (no repeats),
/// " - pincode"; the state (or Tamil Nadu) when all are missing.
String hrFormatAddress({String road = '', String area = '', String city = '', String pincode = '', String state = ''}) {
  final r = road.trim(), a = area.trim(), c = city.trim(), pin = pincode.trim();
  final segments = <String>[];
  if (r.isNotEmpty) segments.add(r);
  if (a.isNotEmpty) {
    final al = a.toLowerCase(), rl = r.toLowerCase();
    final dupRoad = r.isNotEmpty && (al == rl || rl.contains(al) || al.contains(rl));
    final dupCity = c.isNotEmpty && al == c.toLowerCase();
    if (!dupRoad && !dupCity) segments.add(a);
  }
  if (c.isNotEmpty) {
    final cl = c.toLowerCase();
    if (!segments.any((s) => s.toLowerCase() == cl || s.toLowerCase().contains(cl))) segments.add(c);
  }
  if (segments.isEmpty) segments.add(state.isNotEmpty ? state.trim() : 'Tamil Nadu');
  final base = segments.join(', ');
  return pin.isNotEmpty ? '$base - $pin' : base;
}

/// `reverseGeocodeCoords`: the Nominatim address of a spot, with the state
/// and country added when missing; "lat, lng" when the lookup fails.
String hrPunchAddress(double lat, double lng, Json? geo) {
  final addr = asJson(geo?['address']);
  String f(List<String> keys) => str(addr, keys);
  final road = f(const ['road', 'street', 'pedestrian', 'highway', 'path', 'footway', 'avenue', 'square', 'lane']);
  final area = f(const [
    'suburb',
    'neighbourhood',
    'residential',
    'quarter',
    'village',
    'hamlet',
    'locality',
    'subdistrict',
  ]);
  final city = f(const ['city', 'town', 'municipality', 'city_district', 'county', 'state_district']);
  final state = f(const ['state']).isEmpty ? 'Tamil Nadu' : f(const ['state']);
  final country = f(const ['country']).isEmpty ? 'India' : f(const ['country']);
  final base = hrFormatAddress(road: road, area: area, city: city, pincode: f(const ['postcode']), state: state);
  final extras = [state, country].where((p) => !base.toLowerCase().contains(p.toLowerCase()));
  return extras.isEmpty ? base : '$base, ${extras.join(', ')}';
}

Future<String> _reverseGeocode(double lat, double lng) async {
  try {
    return hrPunchAddress(lat, lng, await reverseGeocodeSpot(lat, lng));
  } catch (_) {
    return '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
  }
}

/// Location access refused for good: only the app settings can allow it.
class _LocationDeniedForever implements Exception {
  const _LocationDeniedForever();
}

/// `requestBrowserLocation`: one high-accuracy fix (12 s limit), asking for
/// access when needed. Throws when location is off or refused.
Future<Position> _currentPosition() async {
  if (!await Geolocator.isLocationServiceEnabled()) throw const LocationServiceDisabledException();
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  if (perm == LocationPermission.deniedForever) throw const _LocationDeniedForever();
  if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) {
    throw const PermissionDeniedException('Location permission was denied.');
  }
  return Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
  );
}

/// Why no location fix was had for [action] ("Punch In", "Start Break"):
/// EktaHR's location-off and permission prompts, else the web's message.
String hrLocationError(Object error, String action) {
  if (error is LocationServiceDisabledException) return 'Location services are disabled. Turn on location to $action.';
  if (error is _LocationDeniedForever) {
    return 'Location permission is required to $action. Allow location for RPC in app settings.';
  }
  if (error is PermissionDeniedException) return 'Location permission is required to $action.';
  return 'Please turn on location services to $action.';
}

// ─── Face attendance ─────────────────────────────────────────────────────────

/// What a punch or break went ahead with: the location fix (none when not
/// taken), the geofence result (none when not checked) and either the one-time
/// [facePass] from `/attendance/face/verify` or an uploaded [selfieUrl] from
/// `/attendance/selfie-upload`.
class HrAttendanceFix {
  const HrAttendanceFix({
    this.lat,
    this.lng,
    this.address = '',
    this.geofence,
    this.facePass,
    this.selfieUrl,
    this.verifiedJpeg,
  });
  final double? lat;
  final double? lng;
  final String address;
  final HrGeofence? geofence;
  final String? facePass;
  final String? selfieUrl;
  final Uint8List? verifiedJpeg;

  /// The server matched the face: the punch goes through /attendance/face/*.
  bool get serverFacePass => facePass?.isNotEmpty == true;

  /// Either a verified face pass or an uploaded selfie URL is present.
  bool get hasSelfie => serverFacePass || (selfieUrl?.isNotEmpty == true);

  HrAttendanceFix withProof(HrFaceProof proof) => HrAttendanceFix(
    lat: lat,
    lng: lng,
    address: address,
    geofence: geofence,
    facePass: proof.facePass ?? facePass,
    selfieUrl: proof.selfieUrl ?? selfieUrl,
    verifiedJpeg: proof.verifiedJpeg ?? verifiedJpeg,
  );

  HrAttendanceFix withSelfieUrl(String url) => HrAttendanceFix(
    lat: lat,
    lng: lng,
    address: address,
    geofence: geofence,
    facePass: facePass,
    selfieUrl: url,
    verifiedJpeg: verifiedJpeg,
  );
}

/// Result of [hrFaceCheck]: either a verified [facePass] from the face API
/// (plus the captured [verifiedJpeg] in case the backend still requests
/// `selfieUrl`) or an uploaded [selfieUrl] from `/attendance/selfie-upload`.
class HrFaceProof {
  const HrFaceProof.facePass(this.facePass, {this.verifiedJpeg}) : selfieUrl = null;
  const HrFaceProof.selfieUrl(this.selfieUrl) : facePass = null, verifiedJpeg = null;

  final String? facePass;
  final String? selfieUrl;
  final Uint8List? verifiedJpeg;

  bool get hasFacePass => facePass?.isNotEmpty == true;
  bool get hasSelfieUrl => selfieUrl?.isNotEmpty == true;
  bool get isValid => hasFacePass || hasSelfieUrl;
}

/// The checks before every punch and break, in EktaHR's order, as the shift's
/// switches (HR Settings → shift template) set them:
///  1. a location fix when [locate],
///  2. the branch geofence when [checkGeofence] (Allow Geolocation),
///  3. the live face check when [faceCheck] is given (Allow Selfie): it returns
///     either a server [facePass] or an uploaded [selfieUrl], or null when the
///     scan/upload was cancelled or failed.
/// The fix when all pass; null when one fails (after [onLocationError] or
/// [onBlocked]; the face scan shows its own reasons).
Future<HrAttendanceFix?> hrVerifyAttendance({
  required bool locate,
  required bool checkGeofence,
  required Future<({double lat, double lng})> Function() position,
  required Future<String> Function(double lat, double lng) addressOf,
  required HrGeofence Function(double lat, double lng) geofence,
  Future<HrFaceProof?> Function(String address)? faceCheck,
  required void Function(Object error) onLocationError,
  required void Function(String message) onBlocked,
  void Function(String address)? onAddress,
}) async {
  double? lat, lng;
  var address = '';
  HrGeofence? geo;
  if (locate) {
    try {
      final fix = await position();
      lat = fix.lat;
      lng = fix.lng;
      address = await addressOf(fix.lat, fix.lng);
    } catch (e) {
      onLocationError(e);
      return null;
    }
    onAddress?.call(address);
    if (checkGeofence) {
      geo = geofence(lat, lng);
      if (!geo.valid) {
        onBlocked(geo.error);
        return null;
      }
    }
  }
  HrFaceProof? proof;
  if (faceCheck != null) {
    proof = await faceCheck(address);
    if (proof == null || !proof.isValid) return null;
  }
  return HrAttendanceFix(
    lat: lat,
    lng: lng,
    address: address,
    geofence: geo,
    facePass: proof?.facePass,
    selfieUrl: proof?.selfieUrl,
    verifiedJpeg: proof?.verifiedJpeg,
  );
}

/// Whether [error] indicates the backend rejected a punch because a camera
/// selfie photo is required (e.g. when `me-context` reported `allowSelfie=false`
/// while the open attendance record's `shiftId` still requires a selfie, or when
/// `/attendance/face/*` ran without `skipSelfieCheck` / `log.selfieUrl`).
bool hrRequiresSelfieError(Object error) {
  if (error is! ApiException) return false;
  final m = error.message.toLowerCase();
  return m.contains('selfie') && m.contains('required');
}

/// Submits a punch and recovers automatically when the backend rejects with
/// [hrRequiresSelfieError] (capturing a face check if none ran, or uploading the
/// already-verified [HrAttendanceFix.verifiedJpeg] to supply `selfieUrl`).
/// Returns `null` when recovery capture is cancelled by the user.
Future<Json?> hrSubmitWithSelfieRecovery({
  required HrAttendanceFix fix,
  required Future<Json> Function(HrAttendanceFix fix) submit,
  required Future<String> Function(Uint8List jpeg) uploadSelfie,
  required Future<HrFaceProof?> Function() captureFace,
}) async {
  try {
    return await submit(fix);
  } catch (e) {
    if (!hrRequiresSelfieError(e)) rethrow;
    var recovered = fix;
    if (!recovered.hasSelfie) {
      final proof = await captureFace();
      if (proof == null || !proof.isValid) return null;
      recovered = recovered.withProof(proof);
    }
    if ((recovered.selfieUrl?.isEmpty ?? true) && recovered.verifiedJpeg != null) {
      final url = await uploadSelfie(recovered.verifiedJpeg!);
      recovered = recovered.withSelfieUrl(url);
      return submit(recovered);
    }
    return submit(recovered);
  }
}

/// Whether [error] is the server's "Route not found" 404: it has no face API
/// yet. (A 404 "Employee record not found." is the employee's, not the API's.)
bool hrFaceApiMissing(Object error) =>
    error is ApiException && error.statusCode == 404 && error.message.startsWith('Route not found');

/// The face check before a punch or break: [serverCheck] once the face API's
/// [status] answers: it asks an employee with no face saved to register first
/// (EktaHR's FaceEnrollmentGate). When the server returns 404 for the face API
/// ([hrFaceApiMissing]) and [uploadFallback] is provided, it captures and
/// uploads the selfie via `/attendance/selfie-upload` and returns its URL. An
/// upload-less local scan is never accepted; if face APIs are unavailable and no
/// [uploadFallback] succeeds, [onError] reports it and returns null.
Future<HrFaceProof?> hrFaceCheck({
  required Future<FaceStatus> Function() status,
  required Future<HrFaceProof?> Function(FaceStatus status) serverCheck,
  Future<String?> Function()? uploadFallback,
  required void Function(Object error) onError,
}) async {
  final FaceStatus s;
  try {
    s = await status();
  } catch (e) {
    if (hrFaceApiMissing(e) && uploadFallback != null) {
      final selfieUrl = await uploadFallback();
      return selfieUrl != null && selfieUrl.isNotEmpty ? HrFaceProof.selfieUrl(selfieUrl) : null;
    }
    onError(e);
    return null;
  }
  final proof = await serverCheck(s);
  return proof != null && proof.isValid ? proof : null;
}

/// The message when the face API can't be reached for [error].
String hrFaceApiError(Object error) {
  if (hrFaceApiMissing(error)) {
    return 'Face attendance is not set up on the server yet. Please contact HR.';
  }
  final m = error is ApiException ? error.message.trim() : '';
  return m.isEmpty ? 'Face attendance is not available right now. Please try again.' : m;
}

// ─── Today's record ──────────────────────────────────────────────────────────

/// JS `a || b || …` over [raw]'s fields: the first truthy value.
Object? _jsOr(Json raw, List<String> keys) {
  for (final k in keys) {
    final v = pick(raw, k);
    if (v == null || v == false || v == '' || v == 0) continue;
    return v;
  }
  return null;
}

/// The punch-in / punch-out state the card reads from today's own record.
class HrPunchState {
  HrPunchState(this.record);

  /// `todaySelfRecord` (null before the first punch of the day).
  final Json? record;

  String _time(String primary, String fallback) {
    final r = record;
    if (r == null) return '';
    final p = _jsOr(r, [primary]);
    if (p != null) return '$p';
    final f = r[fallback];
    return f != null && f != '' && f != '—' ? '$f' : '';
  }

  String get checkInTime => _time('checkInTime', 'punchIn');
  String get checkOutTime => _time('checkOutTime', 'punchOut');
  bool get isBreakActive => record != null && _jsOr(record!, const ['activeBreakStart']) != null;

  /// Today's finished breaks, oldest first: `startTime`, `endTime` ("HH:mm")
  /// and `durationMinutes`. The running break is only in `activeBreakStart`.
  List<Json> get breaks => asJsonList(record?['breaks']);

  /// When the running break began ("HH:mm"); '' when not on a break.
  String get activeBreakStartTime => isBreakActive ? '${_jsOr(record!, const ['activeBreakStart'])}' : '';

  /// `activeBreakElapsedText`: "mm:ss" since the break began, or "Active".
  String breakElapsed(DateTime now) {
    if (!isBreakActive) return '';
    final start = dateOrNull(record!, const ['activeBreakStartAt']);
    if (start == null) return 'Active';
    final sec = math.max(0, now.difference(start).inSeconds);
    return '${(sec ~/ 60).toString().padLeft(2, '0')}:${(sec % 60).toString().padLeft(2, '0')}';
  }

  /// `todaySelfRecord`: the employee's row dated today.
  static HrPunchState find(List<Json> attendance, String employeeId, String today) {
    for (final r in attendance) {
      final id = '${_jsOr(r, const ['employeeId']) ?? ''}';
      final date = '${_jsOr(r, const ['attendanceDate', 'date']) ?? ''}';
      if (id == employeeId && date == today) return HrPunchState(r);
    }
    return HrPunchState(null);
  }
}

/// Whether the card shows: a signed-in panel user who is not SuperAdmin,
/// Vendor or Agent.
bool hrPunchCardVisible({required bool signedIn, required bool isSuperAdmin, required String normDesignation}) =>
    signedIn && !isSuperAdmin && normDesignation != 'Vendor' && normDesignation != 'Agent';

// ─── The card ────────────────────────────────────────────────────────────────

class EmployeePunchCard extends StatefulWidget {
  const EmployeePunchCard({super.key, required this.attendance, required this.onChanged});

  /// The page's GET /attendance rows (null while loading).
  final List<Json>? attendance;

  /// Reloads those rows after a punch or break (the web's tag invalidation).
  final Future<void> Function() onChanged;

  @override
  State<EmployeePunchCard> createState() => _EmployeePunchCardState();
}

class _EmployeePunchCardState extends State<EmployeePunchCard> {
  Json? _context;
  bool _contextAsked = false;
  Timer? _clock;
  DateTime _now = DateTime.now();
  String? _punchAction;
  bool _breakBusy = false;
  String _locationError = '';
  String? _liveAddress;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  /// Starts the live clock and loads the employee context, once the card is
  /// shown (after the frame: providers are not read during build).
  void _start() {
    if (_contextAsked) return;
    _contextAsked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
      _loadContext();
    });
  }

  void _loadContext() {
    // GET /attendance/me-context — 404 when the account has no employee
    // record; the card then falls back to the login's own details.
    HrRepository.of(context).myAttendanceContext().then((v) {
      if (mounted) setState(() => _context = v);
    }, onError: (Object _) {});
  }

  Json get _ctx => _context ?? const {};

  Json _employee(Json user, String designation) {
    final e = _ctx['employee'];
    if (e is Map && e.isNotEmpty) return asJson(e);
    final name = str(user, const ['fullName', 'name']);
    return {
      'employeeId': str(user, const ['employeeId']),
      'firstName': name,
      'lastName': '',
      'name': name,
      'designation': designation,
      'branch': str(user, const ['branch']),
    };
  }

  List<Json> get _branches => asJsonList(_ctx['branches']);

  Json? _branch(Json employee) {
    final b = _ctx['branch'];
    if (b is Map && b.isNotEmpty) return asJson(b);
    return hrResolveEmployeeBranch(employee, _branches);
  }

  String _hhmm() => DateFormat('HH:mm').format(DateTime.now());

  String _err(Object e, String fallback) {
    final m = e is ApiException ? e.message.trim() : '';
    return m.isEmpty ? fallback : m;
  }

  void _fail(String msg) {
    if (!mounted) return;
    setState(() => _locationError = msg);
    showSnack(context, msg);
  }

  /// [_fail] for a missing location fix, with a shortcut to the setting.
  void _locationFail(Object error, String action) {
    if (!mounted) return;
    final msg = hrLocationError(error, action);
    setState(() => _locationError = msg);
    final settings = error is LocationServiceDisabledException
        ? Geolocator.openLocationSettings
        : (error is _LocationDeniedForever ? Geolocator.openAppSettings : null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          action: settings == null ? null : SnackBarAction(label: 'Settings', onPressed: () => settings()),
        ),
      );
  }

  /// The shift's switches, re-read from /attendance/me-context so a change in
  /// HR Settings applies to the next punch.
  Future<ShiftAttendanceRules> _rules(HrRepository repo) async {
    try {
      final v = await repo.myAttendanceContext();
      if (mounted) setState(() => _context = v);
    } catch (_) {
      // keep the last context
    }
    return ShiftAttendanceRules.of(_ctx);
  }

  /// EktaHR's face flow for [faceAction] ([hrFaceCheck]): register the face
  /// once, then the live scan, matched by the server while the camera is open.
  /// When `/attendance/face/*` is unavailable (404), captures and uploads the
  /// selfie for punch-in/punch-out so `selfieUrl` is always provided.
  Future<HrFaceProof?> _faceCheck(HrRepository repo, String faceAction, String title, String address) {
    final allowUploadFallback = faceAction == FaceAction.punchIn || faceAction == FaceAction.punchOut;
    return hrFaceCheck(
      status: repo.faceStatus,
      uploadFallback: allowUploadFallback ? () => _uploadFallbackSelfie(repo, title, address) : null,
      serverCheck: (status) => _serverFaceCheck(repo, status, faceAction, title, address),
      onError: (e) => _fail(hrFaceApiError(e)),
    );
  }

  Future<String?> _uploadFallbackSelfie(HrRepository repo, String title, String address) async {
    if (!mounted) return null;
    String? uploadedUrl;
    final ok = await verifyLiveFace(
      context,
      title: title,
      location: address,
      onCaptured: (jpeg) async {
        try {
          final url = await repo.uploadAttendanceSelfie(jpeg);
          if (url.isEmpty) return 'Selfie upload failed. Please try again.';
          uploadedUrl = url;
          return null;
        } catch (e) {
          if (hrFaceApiMissing(e)) return hrFaceApiError(e);
          return _err(e, 'Selfie upload failed. Please try again.');
        }
      },
    );
    return ok ? uploadedUrl : null;
  }

  Future<HrFaceProof?> _serverFaceCheck(
    HrRepository repo,
    FaceStatus status,
    String faceAction,
    String title,
    String address,
  ) async {
    if (!mounted) return null;
    final label = switch (faceAction) {
      FaceAction.punchIn => 'punch in',
      FaceAction.punchOut => 'punch out',
      FaceAction.breakStart => 'start your break',
      _ => 'end your break',
    };
    if (!await ensureFaceRegistered(context, repo, enrolled: status.enrolled, actionLabel: label)) return null;
    if (!mounted) return null;
    String? pass;
    Uint8List? verifiedJpeg;
    final ok = await verifyLiveFace(
      context,
      title: title,
      location: address,
      onCaptured: (jpeg) async {
        try {
          final result = await repo.verifyFace(jpeg, faceAction);
          if (result.match) {
            pass = result.facePass;
            verifiedJpeg = jpeg;
          }
          return result.issue;
        } catch (e) {
          return _err(e, 'Face verification failed. Please try again.');
        }
      },
    );
    return ok && pass != null && pass!.isNotEmpty ? HrFaceProof.facePass(pass, verifiedJpeg: verifiedJpeg) : null;
  }

  /// Location, geofence and live face check for [title] ([hrVerifyAttendance]),
  /// strictly following the active shift's `Allow Geolocation` and
  /// `Allow Selfie` settings from HR Settings.
  Future<HrAttendanceFix?> _verify({
    required HrRepository repo,
    required String title,
    required String faceAction,
    required Json employee,
  }) async {
    final rules = await _rules(repo);
    if (!mounted) return null;
    final ctxBranch = _ctx['branch'];
    final branches = _branches.isNotEmpty
        ? _branches
        : (ctxBranch is Map && ctxBranch.isNotEmpty ? [asJson(ctxBranch)] : const <Json>[]);
    return hrVerifyAttendance(
      locate: rules.allowGeolocation,
      checkGeofence: rules.allowGeolocation,
      position: () async {
        final pos = await _currentPosition();
        return (lat: pos.latitude, lng: pos.longitude);
      },
      addressOf: _reverseGeocode,
      geofence: (lat, lng) => hrValidateBranchGeofence(employee: employee, branches: branches, lat: lat, lng: lng),
      faceCheck: rules.allowSelfie ? (address) => _faceCheck(repo, faceAction, title, address) : null,
      onLocationError: (e) => _locationFail(e, title),
      onBlocked: _fail,
      onAddress: (address) {
        if (mounted) setState(() => _liveAddress = address);
      },
    );
  }

  Future<void> _punch({required bool isIn, required Json employee, required HrPunchState state}) async {
    if (isIn && state.checkInTime.isNotEmpty) return showSnack(context, 'Already punched in today.');
    if (!isIn && state.checkInTime.isEmpty) return showSnack(context, 'Please Punch In first.');
    if (!isIn && state.checkOutTime.isNotEmpty) return showSnack(context, 'Already punched out today.');
    final repo = HrRepository.of(context);
    setState(() {
      _locationError = '';
      _punchAction = isIn ? 'in' : 'out';
    });
    try {
      final faceAction = isIn ? FaceAction.punchIn : FaceAction.punchOut;
      final fix = await _verify(
        repo: repo,
        title: isIn ? 'Punch In' : 'Punch Out',
        faceAction: faceAction,
        employee: employee,
      );
      if (fix == null) return;
      final geo = fix.geofence;
      Future<Json> submit(HrAttendanceFix currentFix) {
        final body = {
          'employeeId': str(employee, const ['employeeId']),
          if (currentFix.lat != null && currentFix.lng != null) ...{
            'latitude': currentFix.lat,
            'longitude': currentFix.lng,
          },
          if (currentFix.address.isNotEmpty) 'address': currentFix.address,
          if (currentFix.selfieUrl != null && currentFix.selfieUrl!.isNotEmpty) 'selfieUrl': currentFix.selfieUrl,
          if (isIn) 'checkInTime': _hhmm() else 'checkOutTime': _hhmm(),
        };
        return currentFix.serverFacePass
            ? repo.faceAttendance(faceAction, body, currentFix.facePass!)
            : (isIn ? repo.punchIn(body) : repo.punchOut(body));
      }

      try {
        final res = await hrSubmitWithSelfieRecovery(
          fix: fix,
          submit: submit,
          uploadSelfie: repo.uploadAttendanceSelfie,
          captureFace: () => _faceCheck(repo, faceAction, isIn ? 'Punch In' : 'Punch Out', fix.address),
        );
        if (res == null) return;
        final saved = asJson(res['data']);
        final branchName = str(saved, const ['branchName']).isNotEmpty
            ? str(saved, const ['branchName'])
            : str(geo?.branch ?? const {}, const ['branchName']);
        final dist =
            pick(saved, isIn ? 'punchInLocation.distanceMeters' : 'punchOutLocation.distanceMeters') ??
            geo?.distanceMeters;
        final fine = _jsOr(saved, const ['fineAmount']);
        if (!mounted) return;
        final place = branchName.isNotEmpty
            ? (dist != null ? ' at $branchName (${_js(dist)}m)' : ' at $branchName')
            : '';
        showSnack(
          context,
          isIn
              ? (fine != null ? 'Punched In$place (Late fine: ₹${_js(fine)}).' : 'Punched In$place.')
              : 'Punched Out$place. Worked ${_js(saved['totalWorkingHours'] ?? 0)} hrs.',
        );
      } catch (e) {
        _fail(_err(e, isIn ? 'Unable to Punch In.' : 'Unable to Punch Out.'));
      }
      await widget.onChanged();
    } finally {
      if (mounted) setState(() => _punchAction = null);
    }
  }

  Future<void> _toggleBreak(Json employee, HrPunchState state) async {
    final repo = HrRepository.of(context);
    setState(() {
      _locationError = '';
      _breakBusy = true;
    });
    try {
      final ending = state.isBreakActive;
      final faceAction = ending ? FaceAction.breakEnd : FaceAction.breakStart;
      final fix = await _verify(
        repo: repo,
        title: ending ? 'End Break' : 'Start Break',
        faceAction: faceAction,
        employee: employee,
      );
      if (fix == null) return;
      // The break API takes only these two fields.
      final body = {
        'employeeId': str(employee, const ['employeeId']),
        'actionTime': _hhmm(),
      };
      try {
        final res = fix.serverFacePass
            ? await repo.faceAttendance(faceAction, body, fix.facePass!)
            : (ending ? await repo.endBreak(body) : await repo.startBreak(body));
        if (ending) {
          final saved = asJson(res['data']);
          if (mounted) showSnack(context, 'Break ended. Total break today: ${_js(saved['breakDuration'] ?? 0)} mins.');
        } else {
          if (mounted) showSnack(context, 'Break timer started.');
        }
      } catch (e) {
        if (mounted) showSnack(context, _err(e, 'Unable to update break.'));
      }
      await widget.onChanged();
    } finally {
      if (mounted) setState(() => _breakBusy = false);
    }
  }

  /// A line of the card with its leading [icon].
  Widget _iconLine(IconData icon, Color color, TextStyle style, List<InlineSpan> spans) => Text.rich(
    TextSpan(
      style: style,
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Icon(icon, size: 15, color: color),
          ),
        ),
        ...spans,
      ],
    ),
  );

  /// One break under the Break line: its [times] and [note] (minutes taken).
  Widget _breakTimes(String times, String note, TextStyle strong, TextStyle muted) => Padding(
    padding: const EdgeInsets.only(left: 21, top: 3),
    child: Text.rich(
      TextSpan(
        style: muted.copyWith(fontSize: 12.5),
        children: [
          TextSpan(text: times, style: strong.copyWith(fontSize: 12.5)),
          TextSpan(text: '  ($note)'),
        ],
      ),
    ),
  );

  /// `defaultBranchLocationText`.
  String _defaultLocation(Json? record, Json? branch, Json user, Json employee) {
    final base =
        '${_jsOr(record ?? const {}, const ['punchInLocation.address']) ?? _jsOr(branch ?? const {}, const ['fullAddress', 'district']) ?? _jsOr(user, const ['location']) ?? _jsOr(employee, const ['district', 'branch']) ?? ''}';
    if (base.isEmpty) return '—';
    final b = branch ?? const {};
    final state = str(b, const ['state'], 'Tamil Nadu');
    final country = str(b, const ['country'], 'India');
    final extras = [state, country].where((p) => !base.toLowerCase().contains(p.toLowerCase()));
    return extras.isEmpty ? base : '$base, ${extras.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final p = staffPermissions(context);
    final user = auth.user;
    final norm = p.normalizedDesignation;
    if (!hrPunchCardVisible(signedIn: user != null, isSuperAdmin: p.isSuperAdmin, normDesignation: norm)) {
      return const SizedBox.shrink();
    }
    _start();
    final c = context.panel;
    final raw = user!.raw;
    final employee = _employee(raw, norm.isNotEmpty ? norm : user.roleName);
    final branch = _branch(employee);
    final state = HrPunchState.find(widget.attendance ?? const [], str(employee, const ['employeeId']), dateKey(_now));
    final record = state.record;
    final checkIn = state.checkInTime;
    final checkOut = state.checkOutTime;
    final onBreak = state.isBreakActive;
    final elapsed = state.breakElapsed(_now);
    final allowance = record?['shiftBreakAllowanceMinutes'] ?? pick(_ctx, 'shift.breakDurationMinutes') ?? 45;
    final totalBreak = numOrNull(record ?? const {}, const ['breakDuration']) ?? 0;
    final fullName = '${str(employee, const ['firstName'])} ${str(employee, const ['lastName'])}'.trim();
    final name = fullName.isNotEmpty ? fullName : str(employee, const ['name']);
    final empId = str(employee, const ['employeeId']);
    final designation = str(employee, const ['designation']);
    final branchLabel = branch != null
        ? str(branch, const ['branchName'])
        : (str(employee, const ['branch']).isEmpty ? 'No Branch Assigned' : str(employee, const ['branch']));
    final muted = AppFonts.panel(size: 13, color: c.textMuted);
    final strong = AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.textPrimary);
    const orange = Color(0xFFEA580C);
    const green = Color(0xFF16A34A);
    const gold = Color(0xFFD97706);
    final busy = _punchAction != null;

    return PanelCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                name,
                style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
              ),
              if (empId.isNotEmpty) Pill(empId, color: const Color(0xFFD46B08), dense: true),
              if (designation.isNotEmpty) Pill(designation, color: const Color(0xFF0958D9), dense: true),
              _IconPill(
                icon: Icons.location_on_outlined,
                label: branchLabel,
                color: branch != null ? const Color(0xFF531DAB) : c.textMuted,
              ),
            ],
          ),
          const SizedBox(height: 10),
          _iconLine(Icons.schedule_rounded, orange, muted, [
            const TextSpan(text: 'Current Time: '),
            TextSpan(text: DateFormat('dd MMM yyyy · hh:mm:ss a').format(_now), style: strong),
          ]),
          if (checkIn.isNotEmpty) ...[
            const SizedBox(height: 6),
            _iconLine(Icons.login_rounded, green, muted, [
              const TextSpan(text: 'Punch In: '),
              TextSpan(text: formatTime12h(checkIn), style: strong),
              if (checkOut.isNotEmpty) ...[
                const TextSpan(text: '   Punch Out: '),
                TextSpan(text: formatTime12h(checkOut), style: strong),
              ],
            ]),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _iconLine(Icons.coffee_outlined, gold, muted, [
                  const TextSpan(text: 'Break: '),
                  TextSpan(text: '${_js(totalBreak)} / ${_js(allowance)} mins', style: strong),
                ]),
                if (onBreak) Pill('On Break ($elapsed)', color: gold, dense: true),
              ],
            ),
            // Each break of the day, under the total.
            for (final b in state.breaks)
              _breakTimes(
                '${formatTime12h(b['startTime'])} – ${formatTime12h(b['endTime'])}',
                '${_js(b['durationMinutes'] ?? 0)} mins',
                strong,
                muted,
              ),
            if (onBreak)
              _breakTimes(
                '${formatTime12h(state.activeBreakStartTime)} – now',
                'on break',
                strong.copyWith(color: gold),
                muted,
              ),
          ],
          const SizedBox(height: 6),
          _iconLine(Icons.location_on_outlined, orange, muted, [
            const TextSpan(text: 'Location: '),
            TextSpan(text: _liveAddress ?? _defaultLocation(record, branch, raw, employee), style: strong),
          ]),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _LeaveRequestButton(onOpen: (tab) => context.push('/staff/hr/requests?tab=$tab')),
              FilledButton.icon(
                onPressed: checkOut.isNotEmpty || busy
                    ? null
                    : () => _punch(isIn: checkIn.isEmpty, employee: employee, state: state),
                style: FilledButton.styleFrom(
                  backgroundColor: checkIn.isEmpty ? green : orange,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 42),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Icon(checkIn.isEmpty ? Icons.login_rounded : Icons.logout_rounded, size: 18),
                label: Text(
                  checkOut.isNotEmpty ? 'Punched Out' : (checkIn.isEmpty ? 'Punch In' : 'Punch Out'),
                  style: AppFonts.panel(size: 14, weight: FontWeight.w600),
                ),
              ),
              OutlinedButton.icon(
                onPressed: checkIn.isEmpty || checkOut.isNotEmpty || _breakBusy
                    ? null
                    : () => _toggleBreak(employee, state),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  foregroundColor: onBreak ? gold : null,
                  side: onBreak ? const BorderSide(color: gold) : null,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                icon: _breakBusy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.coffee_outlined, size: 18),
                label: Text(
                  onBreak ? 'End Break ($elapsed)' : 'Start Break',
                  style: AppFonts.panel(size: 14, weight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (_locationError.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(
                color: c.danger.withValues(alpha: c.isDark ? 0.16 : 0.07),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.danger.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.error_rounded, size: 18, color: c.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_locationError, style: AppFonts.panel(size: 12.5, color: c.textPrimary)),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    onPressed: () => setState(() => _locationError = ''),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The card as the web's main Dashboard (AdminDashboard) shows it, under the
/// header of every view: it loads its own GET /attendance rows, which the
/// web also skips for anyone the card is hidden from.
class DashboardPunchCard extends StatefulWidget {
  const DashboardPunchCard({super.key, this.padding = EdgeInsets.zero});

  /// Around the card, only while it shows.
  final EdgeInsetsGeometry padding;

  @override
  State<DashboardPunchCard> createState() => _DashboardPunchCardState();
}

class _DashboardPunchCardState extends State<DashboardPunchCard> {
  List<Json>? _rows;
  bool _asked = false;

  Future<void> _load() async {
    try {
      final rows = await HrRepository.of(context).attendanceList();
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      // As the web's empty `data`: the card still shows, with no punch yet.
      if (mounted) setState(() => _rows ??= const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = staffPermissions(context);
    final signedIn = context.watch<AuthController>().user != null;
    final norm = p.normalizedDesignation;
    if (!hrPunchCardVisible(signedIn: signedIn, isSuperAdmin: p.isSuperAdmin, normDesignation: norm)) {
      return const SizedBox.shrink();
    }
    if (!_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    return Padding(
      padding: widget.padding,
      child: EmployeePunchCard(attendance: _rows, onChanged: _load),
    );
  }
}

/// The web's `Dropdown.Button`: "Leave Request" opens the leave tab; the
/// arrow lists Leave Requests, Permission Requests and My Assets.
class _LeaveRequestButton extends StatelessWidget {
  const _LeaveRequestButton({required this.onOpen});
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: OutlinedButton(
            onPressed: () => onOpen('leaves'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: shape.copyWith(borderRadius: const BorderRadius.horizontal(left: Radius.circular(8))),
            ),
            child: Text(
              'Leave Request',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 14, weight: FontWeight.w600),
            ),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'More requests',
          onSelected: onOpen,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'leaves', child: Text('Leave Requests')),
            PopupMenuItem(value: 'permissions', child: Text('Permission Requests')),
            PopupMenuItem(value: 'assets', child: Text('My Assets')),
          ],
          child: Container(
            height: 42,
            width: 40,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: c.border),
                right: BorderSide(color: c.border),
                bottom: BorderSide(color: c.border),
              ),
              borderRadius: const BorderRadius.horizontal(right: Radius.circular(8)),
            ),
            child: Icon(Icons.assignment_ind_outlined, size: 18, color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _IconPill extends StatelessWidget {
  const _IconPill({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final dark = context.panel.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.18 : 0.1),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppFonts.panel(size: 10.5, weight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
