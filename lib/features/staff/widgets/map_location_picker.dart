import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/motion.dart';
import '../crm/lead_form_logic.dart';

// Pick a spot on the map for a Location URL field. The map opens on the live
// location (blue dot), or on the field's link when it has one, and moves under
// a fixed pin; when it settles, the spot's address is read (OpenStreetMap
// Nominatim, the same lookup a pasted Google Maps link gets). Confirming
// returns the spot as a Google Maps link plus its address, pincode, district
// and area.

const _appId = 'com.rpcbuilderssupply.rpc_builders_supply';

/// Tamil Nadu, shown when there is no spot yet.
const _tamilNadu = LatLng(11.1271, 78.6569);

/// Below this zoom a pin is too rough to give an address.
const _minPickZoom = 13.0;

/// The live-location dot, in the blue maps use for "you are here".
const _liveBlue = Color(0xFF1A73E8);

/// Why the live location is not showing.
enum _LocIssue { serviceOff, denied, blocked, error }

/// A spot picked on the map and the address read for it.
class PickedLocation {
  const PickedLocation({
    required this.lat,
    required this.lng,
    this.address = '',
    this.district,
    this.area = '',
    this.pincode = '',
    this.label = '',
  });

  final double lat;
  final double lng;

  /// House number and place name, then "road, area, city, district - pincode".
  final String address;

  /// The matching Tamil Nadu district, when the spot is in one.
  final String? district;

  /// Locality: area, else city, else road.
  final String area;
  final String pincode;

  /// OpenStreetMap's full name of the spot.
  final String label;

  /// The Google Maps link written into the Location URL field.
  String get mapsUrl => googleMapsUrlFor(lat, lng);
}

/// A Google Maps link the backend resolver and vendor matching read (`?q=lat,lng`).
String googleMapsUrlFor(double lat, double lng) =>
    'https://www.google.com/maps?q=${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';

/// The coordinates written in a link or typed as "lat, lng"; null for a short
/// link (maps.app.goo.gl) or text without coordinates.
LatLng? latLngFromLink(String text) {
  var t = text.trim();
  if (t.isEmpty) return null;
  try {
    t = Uri.decodeFull(t);
  } catch (_) {}
  double? lat, lng;
  final plain = RegExp(r'^(-?\d{1,2}(?:\.\d+)?)\s*,\s*(-?\d{1,3}(?:\.\d+)?)$').firstMatch(t);
  final place = RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)').firstMatch(t);
  if (plain != null) {
    lat = double.tryParse(plain[1]!);
    lng = double.tryParse(plain[2]!);
  } else if (place != null) {
    lat = double.tryParse(place[1]!);
    lng = double.tryParse(place[2]!);
  } else {
    final link = parseGoogleMapsLink(t);
    lat = link.lat;
    lng = link.lng;
  }
  if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180 || (lat == 0 && lng == 0)) return null;
  return LatLng(lat, lng);
}

/// The picked spot from a Nominatim reverse result ([geo] null: no address).
/// [placeName] is a Google link's place ("Geniebox", or a whole address
/// "12, Anna Salai, Chennai, Tamil Nadu 600002", which is then the address).
PickedLocation pickedLocationFrom(double lat, double lng, Json? geo, {String? placeName}) {
  final place = (placeName ?? '').trim();
  final placeIsAddress = place.contains(',');
  if (geo == null) {
    return PickedLocation(
      lat: lat,
      lng: lng,
      address: place,
      district: placeIsAddress ? place.split(',').map(leadFormLooseDistrict).nonNulls.firstOrNull : null,
    );
  }
  final fill = composeMapsAutofill(GoogleMapsLink(lat: lat, lng: lng), geo);
  final house = str(asJson(geo['address']), const ['house_number']);
  final name = place.isNotEmpty ? place : str(geo, const ['name']);
  final base = fill.address;
  final head = [
    if (house.isNotEmpty && !placeIsAddress) house,
    if (name.isNotEmpty && name != house && !base.toLowerCase().contains(name.toLowerCase())) name,
  ];
  return PickedLocation(
    lat: lat,
    lng: lng,
    address: placeIsAddress ? place : [...head, if (base.isNotEmpty) base].join(', '),
    district: fill.district,
    area: fill.location,
    pincode: fill.pincode,
    label: str(geo, const ['display_name']),
  );
}

// ─── OpenStreetMap Nominatim (about one request a second, as it asks) ───────

final _osm = Dio(
  BaseOptions(
    baseUrl: 'https://nominatim.openstreetmap.org',
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 12),
    headers: {'Accept-Language': 'en', if (!kIsWeb) 'User-Agent': 'RPC Builders Supply app ($_appId)'},
  ),
);
DateTime _osmSlot = DateTime(2000);
final _osmCache = <String, Json?>{};

/// Waits for this request's turn: each one gets its own slot, 1.1 s apart.
Future<void> _osmTurn() async {
  final now = DateTime.now();
  var slot = _osmSlot.add(const Duration(milliseconds: 1100));
  if (slot.isBefore(now)) slot = now;
  _osmSlot = slot;
  final wait = slot.difference(now);
  if (wait > Duration.zero) await Future<void>.delayed(wait);
}

/// OpenStreetMap's address of a spot (Nominatim reverse, zoom 18), cached per
/// ~1 m. Null when there is no address there, or when [stillWanted] says the
/// answer is no longer needed; network errors throw.
Future<Json?> reverseGeocodeSpot(double lat, double lng, {bool Function()? stillWanted}) async {
  final key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
  if (_osmCache.containsKey(key)) return _osmCache[key];
  await _osmTurn();
  if (_osmCache.containsKey(key)) return _osmCache[key];
  if (stillWanted != null && !stillWanted()) return null;
  final res = await _osm.get<dynamic>(
    '/reverse',
    queryParameters: {'format': 'json', 'lat': lat, 'lon': lng, 'zoom': 18, 'addressdetails': 1},
  );
  final data = asJson(res.data);
  final geo = data.isEmpty || data['error'] != null ? null : data;
  _osmCache[key] = geo;
  return geo;
}

// ─── A pasted Location URL ───────────────────────────────────────────────────

/// What a Location URL fills once the backend has resolved it.
class LinkFill {
  const LinkFill({
    this.lat,
    this.lng,
    this.pincode = '',
    this.pincodeFromText = false,
    this.district,
    this.address = '',
    this.area = '',
  });

  /// The link's spot (the place pin when the link has one).
  final double? lat;
  final double? lng;
  final String pincode;

  /// The pincode is written in the link's address (else: the map spot's).
  final bool pincodeFromText;
  final String? district;
  final String address;
  final String area;

  bool get hasSpot => lat != null && lng != null;

  /// The note under Pincode, as the web words it.
  String get message => pincode.isNotEmpty
      ? (pincodeFromText ? 'Pincode taken from the address in the link' : 'Pincode taken from the map location')
      : (hasSpot
            ? 'No pincode found for this map location. Enter the pincode manually.'
            : 'Could not read a location from this link. Enter the pincode manually.');
}

/// Whether [pin] is written in the readable part of a link: its place name or
/// search text. The backend also takes six digits from Google's place IDs and
/// tracking codes (`0x3a52…337417c…`, `g_ep=…`), which are no pincode.
bool pincodeInLinkText(String link, String pin) {
  if (!RegExp(r'^[1-9]\d{5}$').hasMatch(pin)) return false;
  var t = link.trim();
  try {
    t = Uri.decodeFull(t.replaceAll('+', ' '));
  } catch (_) {}
  final texts = t.startsWith(RegExp('https?://', caseSensitive: false))
      ? [
          for (final m in RegExp(r'/maps/(?:place|search)/([^/@?]+)').allMatches(t)) m[1]!,
          for (final m in RegExp(r'[?&](?:q|query|destination|daddr|address)=([^&]+)').allMatches(t)) m[1]!,
        ]
      : [t];
  final word = RegExp('(?<![0-9A-Za-z.])$pin(?![0-9A-Za-z.])');
  return texts.any(word.hasMatch);
}

/// Pincode, district, address and area of a link the backend resolved
/// ([res]: GET /vendors/resolve-location-url). The backend's pincode is kept
/// when the link's address shows it; otherwise the place pin's own address
/// (read on the device, like the map picker) gives pincode, district and
/// address, with the backend's map pincode and district as the fallback.
Future<LinkFill> linkFillFrom(
  Json res, {
  Future<Json?> Function(double lat, double lng) reverse = reverseGeocodeSpot,
}) async {
  final link = str(res, const ['resolvedUrl', 'originalUrl']);
  final serverPin = str(res, const ['pincode']);
  final fromUrl = str(res, const ['pincodeSource']) == 'url';
  // Without the link's text to check, the backend's word stands.
  final textPin =
      fromUrl &&
          (link.isEmpty ||
              pincodeInLinkText(link, serverPin) ||
              pincodeInLinkText(str(res, const ['originalUrl']), serverPin))
      ? serverPin
      : '';
  final lat = numOrNull(res, const ['latitude']);
  final lng = numOrNull(res, const ['longitude']);
  final spot =
      latLngFromLink(link) ??
      (lat != null && lng != null && !(lat == 0 && lng == 0) ? LatLng(lat.toDouble(), lng.toDouble()) : null);
  final place = parseGoogleMapsLink(link).placeName;
  Json? geo;
  if (spot != null) {
    try {
      geo = await reverse(spot.latitude, spot.longitude);
    } catch (_) {}
  }
  final picked = spot == null ? null : pickedLocationFrom(spot.latitude, spot.longitude, geo, placeName: place);
  final mapPin = (picked?.pincode ?? '').isNotEmpty ? picked!.pincode : (fromUrl ? '' : serverPin);
  return LinkFill(
    lat: spot?.latitude,
    lng: spot?.longitude,
    pincode: textPin.isNotEmpty ? textPin : mapPin,
    pincodeFromText: textPin.isNotEmpty,
    district:
        picked?.district ??
        matchTamilNaduDistrict(str(res, const ['district'])) ??
        matchTamilNaduDistrict(str(res, const ['city'])),
    address: picked?.address ?? '',
    area: picked?.area ?? '',
  );
}

// ─── Place search ─────────────────────────────────────────────────────────────

/// A place offered by the map's search box.
class PlaceSuggestion {
  const PlaceSuggestion({required this.title, this.subtitle = '', required this.lat, required this.lng});

  final String title;
  final String subtitle;
  final double lat;
  final double lng;
}

/// Photon: OpenStreetMap's search-as-you-type service (Nominatim forbids it).
final _photon = Dio(
  BaseOptions(
    baseUrl: 'https://photon.komoot.io',
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 10),
    headers: {if (!kIsWeb) 'User-Agent': 'RPC Builders Supply app ($_appId)'},
  ),
);

/// Places in India matching [query] as it is typed, those near [near] first.
Future<List<PlaceSuggestion>> suggestPlaces(String query, {LatLng? near}) async {
  final res = await _photon.get<dynamic>(
    '/api/',
    queryParameters: {
      'q': query,
      'limit': 8,
      'lang': 'en',
      'bbox': '68.1,6.5,97.4,35.7',
      if (near != null) ...{'lat': near.latitude, 'lon': near.longitude},
    },
  );
  return placeSuggestionsFromPhoton(res.data);
}

/// The places in a Photon (GeoJSON) answer: Indian ones, each once.
List<PlaceSuggestion> placeSuggestionsFromPhoton(dynamic data) {
  final out = <PlaceSuggestion>[];
  final seen = <String>{};
  for (final f in asJsonList(asJson(data)['features'])) {
    final p = asJson(f['properties']);
    final country = str(p, const ['countrycode']).toUpperCase();
    if (country.isNotEmpty && country != 'IN') continue;
    final at = asJson(f['geometry'])['coordinates'];
    if (at is! List || at.length < 2 || at[0] is! num || at[1] is! num) continue;
    final name = str(p, const ['name']);
    final street = [
      str(p, const ['housenumber']),
      str(p, const ['street']),
    ].where((s) => s.isNotEmpty).join(' ');
    final title = name.isNotEmpty
        ? name
        : (street.isNotEmpty ? street : str(p, const ['locality', 'district', 'city']));
    if (title.isEmpty) continue;
    final parts = <String>[];
    for (final s in [
      if (name.isNotEmpty) street,
      ...['locality', 'district', 'city', 'county', 'state', 'postcode'].map((k) => str(p, [k])),
    ]) {
      if (s.isNotEmpty && s != title && !parts.contains(s)) parts.add(s);
    }
    final subtitle = parts.join(', ');
    if (!seen.add('$title|$subtitle')) continue;
    out.add(
      PlaceSuggestion(title: title, subtitle: subtitle, lat: (at[1] as num).toDouble(), lng: (at[0] as num).toDouble()),
    );
  }
  return out;
}

/// Nominatim's search: the fallback when a submitted search gets no suggestion.
Future<List<PlaceSuggestion>> searchPlacesOsm(String query) async {
  await _osmTurn();
  final res = await _osm.get<dynamic>(
    '/search',
    queryParameters: {
      'q': query,
      'format': 'json',
      'limit': 6,
      'countrycodes': 'in',
      // Prefer Tamil Nadu (not a hard limit).
      'viewbox': '76.2,13.6,80.4,8.0',
    },
  );
  final out = <PlaceSuggestion>[];
  for (final r in asJsonList(res.data)) {
    final lat = double.tryParse(str(r, const ['lat']));
    final lng = double.tryParse(str(r, const ['lon']));
    final name = str(r, const ['display_name']);
    if (lat == null || lng == null || name.isEmpty) continue;
    final cut = name.indexOf(',');
    out.add(
      PlaceSuggestion(
        title: cut < 0 ? name : name.substring(0, cut),
        subtitle: cut < 0 ? '' : name.substring(cut + 1).trim(),
        lat: lat,
        lng: lng,
      ),
    );
  }
  return out;
}

/// The search box's source of suggestions (tests put a fake in).
@visibleForTesting
Future<List<PlaceSuggestion>> Function(String query, {LatLng? near}) placeSuggester = suggestPlaces;

/// Opens the map picker. [initialUrl] (the field's link) places the pin;
/// [resolve] reads a short link's coordinates through the backend.
Future<PickedLocation?> pickLocationOnMap(
  BuildContext context, {
  String initialUrl = '',
  Future<Json> Function(String url)? resolve,
}) {
  FocusScope.of(context).unfocus();
  return Navigator.of(context).push<PickedLocation>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => MapLocationPicker(initialUrl: initialUrl, resolve: resolve),
    ),
  );
}

/// The "Map" button inside a Location URL field.
class MapPickButton extends StatelessWidget {
  const MapPickButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Tooltip(
        message: 'Pick the location on the map',
        child: TextButton.icon(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: c.action,
            backgroundColor: c.actionSoft,
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            textStyle: AppFonts.panel(size: 12.5, weight: FontWeight.w700),
          ),
          icon: const Icon(Icons.add_location_alt_rounded, size: 18),
          label: const Text('Map'),
        ),
      ),
    );
  }
}

class MapLocationPicker extends StatefulWidget {
  const MapLocationPicker({super.key, this.initialUrl = '', this.resolve});

  final String initialUrl;
  final Future<Json> Function(String url)? resolve;

  @override
  State<MapLocationPicker> createState() => _MapLocationPickerState();
}

class _MapLocationPickerState extends State<MapLocationPicker> {
  final _map = MapController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  late final LatLng? _start = latLngFromLink(widget.initialUrl);
  late LatLng _center = _start ?? _tamilNadu;
  late double _zoom = _start == null ? 6.6 : 17;

  Timer? _settle;
  int _seq = 0;
  bool _moving = false;
  bool _loading = false;
  bool _userMoved = false;
  String _status = '';
  String _error = '';
  PickedLocation? _picked;

  bool _searching = false;
  String _searchError = '';
  List<PlaceSuggestion> _results = const [];
  Timer? _suggestTimer;
  int _searchSeq = 0;

  // Live location: the blue dot, and the pin following it at the start.
  StreamSubscription<Position>? _live;
  late final AppLifecycleListener _lifecycle;
  bool _starting = false;
  _LocIssue? _issue;
  LatLng? _me;
  double _meAccuracy = 0;

  /// The pin follows the live location until a precise fix or a touch on the
  /// map; with a link in the field the pin starts on the link's spot instead.
  late bool _followMe = _start == null && (widget.initialUrl.trim().isEmpty || widget.resolve == null);

  @override
  void initState() {
    super.initState();
    // Back from the location settings: try again (not after a plain "Deny").
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_live == null && _issue != _LocIssue.denied) _startLive();
      },
    );
  }

  @override
  void dispose() {
    _settle?.cancel();
    _suggestTimer?.cancel();
    _live?.cancel();
    _lifecycle.dispose();
    _search.dispose();
    _searchFocus.dispose();
    _map.dispose();
    super.dispose();
  }

  // ─── Camera ───────────────────────────────────────────────────────────────

  void _onReady() {
    _startLive();
    if (_start != null) {
      _lookup();
      return;
    }
    final url = widget.initialUrl.trim();
    if (url.isNotEmpty && widget.resolve != null) _findPastedLink(url);
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    _center = camera.center;
    _zoom = camera.zoom;
    if (hasGesture) _userMoved = true;
    _seq++;
    _settle?.cancel();
    // Only a drag on the map closes the search; GPS updates and the keyboard
    // resizing the screen also move the camera.
    final closeSearch = hasGesture && (_results.isNotEmpty || _searchError.isNotEmpty || _searchFocus.hasFocus);
    if (!_moving || closeSearch) {
      if (closeSearch) _searchFocus.unfocus();
      setState(() {
        _moving = true;
        if (closeSearch) {
          _results = const [];
          _searchError = '';
        }
      });
    }
    _settle = Timer(const Duration(milliseconds: 600), _lookup);
  }

  void _moveTo(LatLng p, {double? zoom}) => _map.move(p, zoom ?? math.max(_map.camera.zoom, 17));

  void _onTap(TapPosition _, LatLng p) {
    _searchFocus.unfocus();
    _userMoved = true;
    _moveTo(p, zoom: _map.camera.zoom < _minPickZoom ? 16 : _map.camera.zoom);
  }

  // ─── Address of the pin ───────────────────────────────────────────────────

  Future<void> _lookup() async {
    final p = _center;
    final seq = ++_seq;
    if (_zoom < _minPickZoom) {
      setState(() {
        _moving = false;
        _loading = false;
        _picked = null;
        _error = '';
      });
      return;
    }
    setState(() {
      _moving = false;
      _loading = true;
      _status = 'Fetching the address of this spot…';
      _error = '';
    });
    try {
      final geo = await reverseGeocodeSpot(p.latitude, p.longitude, stillWanted: () => seq == _seq);
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _picked = pickedLocationFrom(p.latitude, p.longitude, geo);
        _error = geo == null ? 'No address found at this spot. The pincode will still be read from the location.' : '';
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _loading = false;
        _picked = pickedLocationFrom(p.latitude, p.longitude, null);
        _error =
            'Could not read the address here (check the internet). The pincode will still be read from the location.';
      });
    }
  }

  // ─── Start: the pasted link, else the device's location ───────────────────

  Future<void> _findPastedLink(String url) async {
    setState(() {
      _loading = true;
      _status = 'Finding the pasted location…';
    });
    LatLng? at;
    try {
      final res = await widget.resolve!(url);
      final lat = numOrNull(res, const ['latitude']);
      final lng = numOrNull(res, const ['longitude']);
      // The place pin (!3d…!4d…) of the opened link, else the backend's spot.
      at = latLngFromLink(str(res, const ['resolvedUrl']));
      if (at == null && lat != null && lng != null && !(lat == 0 && lng == 0)) {
        at = LatLng(lat.toDouble(), lng.toDouble());
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _loading = false);
    if (_userMoved) return;
    if (at != null) {
      _moveTo(at, zoom: 17);
    } else {
      // The link has no spot: start from the live location instead.
      setState(() => _followMe = true);
      final me = _me;
      if (me != null) _moveTo(me, zoom: 17.5);
    }
  }

  /// Asks for location access when needed, then streams the live position.
  Future<void> _startLive() async {
    if (_live != null || _starting) return;
    _starting = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return _setIssue(_LocIssue.serviceOff);
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.deniedForever) return _setIssue(_LocIssue.blocked);
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) {
        return _setIssue(_LocIssue.denied);
      }
      if (!mounted) return;
      _setIssue(null);
      // A quick first guess while the GPS gets a fix.
      final last = await Geolocator.getLastKnownPosition().catchError((_) => null);
      if (!mounted) return;
      if (last != null && _me == null) _onFix(last, rough: true);
      _live =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2),
          ).listen(
            _onFix,
            onError: (Object e) {
              _live?.cancel();
              _live = null;
              _setIssue(e is LocationServiceDisabledException ? _LocIssue.serviceOff : _LocIssue.error);
            },
          );
    } catch (_) {
      _setIssue(_LocIssue.error);
    } finally {
      _starting = false;
    }
  }

  void _setIssue(_LocIssue? issue) {
    if (mounted && _issue != issue) setState(() => _issue = issue);
  }

  void _onFix(Position pos, {bool rough = false}) {
    if (!mounted) return;
    final me = LatLng(pos.latitude, pos.longitude);
    setState(() {
      _me = me;
      _meAccuracy = pos.accuracy;
      _issue = null;
    });
    if (!_followMe || _userMoved) return;
    _moveTo(me, zoom: 17.5);
    // A precise fix ends the follow, so the pin stays put for fine-tuning.
    if (!rough && pos.accuracy > 0 && pos.accuracy <= 25) _followMe = false;
  }

  /// The "my location" button: fixes what blocks the live location, else
  /// puts the pin back on it.
  void _goToMe() {
    switch (_issue) {
      case _LocIssue.serviceOff:
        Geolocator.openLocationSettings();
        return;
      case _LocIssue.blocked:
        Geolocator.openAppSettings();
        return;
      case _LocIssue.denied || _LocIssue.error:
        _startLive();
        return;
      case null:
        break;
    }
    _searchFocus.unfocus();
    _userMoved = false;
    _followMe = true;
    final me = _me;
    if (me != null) {
      _moveTo(me, zoom: math.max(_map.camera.zoom, 17.5));
    } else {
      setState(() {});
      _startLive();
    }
  }

  /// Finding the first fix for a pin that follows the live location.
  bool get _waitingForMe => _followMe && _me == null && _issue == null && !_userMoved;

  // ─── Search: suggestions while typing ─────────────────────────────────────

  void _onSearchChanged(String text) {
    _suggestTimer?.cancel();
    final q = text.trim();
    if (q.length < 3) {
      _searchSeq++;
      setState(() {
        _results = const [];
        _searchError = '';
        _searching = false;
      });
      return;
    }
    setState(() => _searchError = '');
    _suggestTimer = Timer(const Duration(milliseconds: 350), () => _runSearch(q));
  }

  void _onSearchSubmitted(String text) {
    _suggestTimer?.cancel();
    final q = text.trim();
    if (q.length < 3) {
      setState(() => _searchError = 'Type at least 3 letters to search');
      return;
    }
    _runSearch(q, submitted: true);
  }

  /// Suggestions for [q], nearest the map's view (or the live location);
  /// a submitted search with none also asks Nominatim.
  Future<void> _runSearch(String q, {bool submitted = false}) async {
    final seq = ++_searchSeq;
    setState(() {
      _searching = true;
      _searchError = '';
    });
    var list = const <PlaceSuggestion>[];
    var failed = false;
    try {
      list = await placeSuggester(q, near: _zoom >= 9 ? _center : (_me ?? _tamilNadu));
    } catch (_) {
      failed = true;
    }
    if (list.isEmpty && submitted) {
      try {
        list = await searchPlacesOsm(q);
        failed = false;
      } catch (_) {}
    }
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _searching = false;
      _results = list;
      _searchError = list.isNotEmpty
          ? ''
          : (failed ? 'Search failed. Check the internet connection.' : 'No places found for "$q"');
    });
  }

  void _clearSearch() {
    _suggestTimer?.cancel();
    _searchSeq++;
    setState(() {
      _search.clear();
      _results = const [];
      _searchError = '';
      _searching = false;
    });
  }

  void _openResult(PlaceSuggestion s) {
    _suggestTimer?.cancel();
    _searchSeq++;
    _searchFocus.unfocus();
    _userMoved = true;
    _search.text = s.title;
    setState(() {
      _results = const [];
      _searchError = '';
      _searching = false;
    });
    _moveTo(LatLng(s.lat, s.lng), zoom: 17);
  }

  // ─── UI ───────────────────────────────────────────────────────────────────

  bool get _canConfirm => _picked != null && !_moving && !_loading;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final mq = MediaQuery.of(context);
    final toolbar = Theme.of(context).appBarTheme.toolbarHeight ?? kToolbarHeight;
    return Scaffold(
      // The keyboard covers the address card; the map keeps its size, so the
      // suggestions have room and the camera does not jump.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const LiveTitle(Text('Pick Location')), flexibleSpace: const AppBarSkyline()),
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                // What shows of the map above the keyboard, less the search box.
                final shown = math.min(box.maxHeight, mq.size.height - mq.viewInsets.bottom - mq.padding.top - toolbar);
                final listMax = (shown - 12 - 52 - 6 - 12).clamp(96.0, 360.0);
                return Stack(
                  children: [
                    FlutterMap(
                      mapController: _map,
                      options: MapOptions(
                        initialCenter: _center,
                        initialZoom: _zoom,
                        minZoom: 4,
                        maxZoom: 19,
                        backgroundColor: c.bgMuted,
                        interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                        ),
                        onMapReady: _onReady,
                        onPositionChanged: _onPositionChanged,
                        onTap: _onTap,
                      ),
                      children: [
                        TileLayer(
                          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: _appId,
                          maxNativeZoom: 19,
                        ),
                        if (_me case final me?) ...[
                          CircleLayer(
                            circles: [
                              CircleMarker(
                                point: me,
                                radius: _meAccuracy.clamp(4, 500).toDouble(),
                                useRadiusInMeter: true,
                                color: _liveBlue.withValues(alpha: 0.12),
                                borderColor: _liveBlue.withValues(alpha: 0.35),
                                borderStrokeWidth: 1,
                              ),
                            ],
                          ),
                          MarkerLayer(
                            markers: [Marker(point: me, width: 24, height: 24, child: const _LiveDot())],
                          ),
                        ],
                        SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
                      ],
                    ),
                    IgnorePointer(
                      child: Center(
                        child: _CentrePin(lifted: _moving, color: c.action),
                      ),
                    ),
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _searchPanel(c, listMax),
                          if (_issue case final issue? when _results.isEmpty && _searchError.isEmpty) ...[
                            const SizedBox(height: 8),
                            _issueBanner(c, issue),
                          ],
                        ],
                      ),
                    ),
                    Positioned(
                      right: 12,
                      bottom: 36,
                      child: FloatingActionButton.small(
                        heroTag: null,
                        tooltip: 'My current location',
                        backgroundColor: c.bgCard,
                        foregroundColor: _issue == null ? _liveBlue : c.textMuted,
                        onPressed: _goToMe,
                        child: Icon(
                          _issue != null
                              ? Icons.location_disabled_rounded
                              : (_me == null ? Icons.location_searching_rounded : Icons.my_location_rounded),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          _addressCard(c),
        ],
      ),
    );
  }

  Widget _issueBanner(PanelColors c, _LocIssue issue) {
    final (text, action) = switch (issue) {
      _LocIssue.serviceOff => ('Location (GPS) is off. Turn it on to show where you are.', 'Turn on'),
      _LocIssue.denied => ('Allow location access to show where you are on the map.', 'Allow'),
      _LocIssue.blocked => ('Location access is blocked for this app. Allow it in Settings.', 'Settings'),
      _LocIssue.error => ('Could not get your live location.', 'Retry'),
    };
    return Material(
      elevation: 3,
      color: c.bgCard,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(
          children: [
            Icon(Icons.location_off_outlined, size: 20, color: c.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, style: AppFonts.panel(size: 12.5, color: c.textPrimary)),
            ),
            TextButton(
              onPressed: _goToMe,
              style: TextButton.styleFrom(foregroundColor: c.action, visualDensity: VisualDensity.compact),
              child: Text(
                action,
                style: AppFonts.panel(size: 13, weight: FontWeight.w700, color: c.action),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchPanel(PanelColors c, double listMax) {
    final radius = BorderRadius.circular(12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          elevation: 3,
          color: c.bgCard,
          borderRadius: radius,
          child: TextField(
            controller: _search,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            onSubmitted: _onSearchSubmitted,
            onChanged: _onSearchChanged,
            style: AppFonts.panel(size: 14, color: c.textPrimary),
            decoration: InputDecoration(
              hintText: 'Search area, street or landmark',
              filled: true,
              fillColor: c.bgCard,
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : (_search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: _clearSearch,
                          )),
              border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
              enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: c.action),
              ),
            ),
          ),
        ),
        if (_results.isNotEmpty || _searchError.isNotEmpty) ...[
          const SizedBox(height: 6),
          Material(
            elevation: 3,
            color: c.bgCard,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: _searchError.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(_searchError, style: AppFonts.panel(size: 12.5, color: c.textMuted)),
                  )
                : ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: listMax),
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: c.borderSubtle),
                      itemBuilder: (_, i) {
                        final s = _results[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(Icons.place_outlined, color: c.action, size: 20),
                          title: Text(
                            s.title,
                            style: AppFonts.panel(size: 13.5, weight: FontWeight.w600, color: c.textPrimary),
                          ),
                          subtitle: s.subtitle.isEmpty
                              ? null
                              : Text(
                                  s.subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                                ),
                          onTap: () => _openResult(s),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ],
    );
  }

  Widget _addressCard(PanelColors c) {
    final p = _picked;
    final waiting = _waitingForMe;
    final String headline;
    if (waiting) {
      headline = 'Finding your current location…';
    } else if (_moving) {
      headline = 'Release to fetch the address';
    } else if (_loading) {
      headline = _status;
    } else if (_zoom < _minPickZoom) {
      headline = 'Zoom in and move the map to place the pin on the exact spot';
    } else if (p == null) {
      headline = 'Move the map or tap a spot to place the pin';
    } else {
      headline = p.address.isNotEmpty ? p.address : 'Selected spot';
    }
    // The settled spot, whose details show under the address.
    final s = _moving || _loading ? null : p;
    final hasAddress = s != null && s.address.isNotEmpty;
    return Material(
      color: c.bgCard,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: c.actionSoft, borderRadius: BorderRadius.circular(10)),
                    child: _loading || waiting
                        ? Padding(
                            padding: const EdgeInsets.all(9),
                            child: CircularProgressIndicator(strokeWidth: 2, color: c.action),
                          )
                        : Icon(Icons.location_on_rounded, color: c.action, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Selected location',
                          style: AppFonts.panel(size: 11, weight: FontWeight.w600, color: c.textMuted),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          headline,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(
                            size: 14,
                            weight: hasAddress ? FontWeight.w600 : FontWeight.w400,
                            color: hasAddress ? c.textPrimary : c.textSecondary,
                          ),
                        ),
                        if (s != null && (s.pincode.isNotEmpty || (s.district ?? '').isNotEmpty)) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (s.pincode.isNotEmpty) _Chip('Pincode ${s.pincode}', color: c.success),
                              if ((s.district ?? '').isNotEmpty) _Chip('${s.district} district', color: c.info),
                            ],
                          ),
                        ],
                        if (s != null && _error.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(_error, style: AppFonts.panel(size: 11.5, color: c.warning)),
                        ],
                        if (s != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${s.lat.toStringAsFixed(6)}, ${s.lng.toStringAsFixed(6)}',
                            style: AppFonts.mono(size: 11, color: c.textMuted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _canConfirm ? () => Navigator.of(context).pop(_picked) : null,
                icon: const Icon(Icons.check_rounded, size: 20),
                label: const Text('Confirm Location'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The pin fixed at the map's centre; its tip marks the spot. It lifts while
/// the map moves.
class _CentrePin extends StatelessWidget {
  const _CentrePin({required this.lifted, required this.color});

  final bool lifted;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const size = 46.0;
    return SizedBox(
      width: size,
      height: size * 2,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Shadow on the spot itself.
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: lifted ? 14 : 10,
            height: lifted ? 6 : 4,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: lifted ? 0.18 : 0.32),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          AnimatedPositioned(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            left: 0,
            right: 0,
            // The icon's tip sits at its bottom edge, at the centre line.
            bottom: size + (lifted ? 10 : 0) - 4,
            child: Icon(
              Icons.location_on_rounded,
              size: size,
              color: color,
              shadows: const [Shadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 2))],
            ),
          ),
        ],
      ),
    );
  }
}

/// "You are here": a blue dot with a white ring.
class _LiveDot extends StatelessWidget {
  const _LiveDot();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: _liveBlue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: AppFonts.panel(size: 11.5, weight: FontWeight.w700, color: color),
      ),
    );
  }
}
