import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rpc_builders_supply/core/theme/app_theme.dart';
import 'package:rpc_builders_supply/data/tamil_nadu_districts.dart';
import 'package:rpc_builders_supply/features/staff/widgets/map_location_picker.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    // The map's tile cache asks path_provider for a folder; tests have no plugin.
    final cache = Directory.systemTemp.createTempSync('map_picker_test');
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
  });

  group('map pin → Location URL', () {
    test('a picked spot becomes a Google Maps ?q=lat,lng link', () {
      expect(googleMapsUrlFor(13.0827, 80.2707), 'https://www.google.com/maps?q=13.082700,80.270700');
    });

    test('coordinates are read back from links and typed coordinates', () {
      final round = latLngFromLink(googleMapsUrlFor(11.016844, 76.955832))!;
      expect(round.latitude, closeTo(11.016844, 1e-9));
      expect(round.longitude, closeTo(76.955832, 1e-9));

      final typed = latLngFromLink('11.0168, 76.9558')!;
      expect([typed.latitude, typed.longitude], [11.0168, 76.9558]);

      // A place link: the place pin (!3d…!4d…) wins over the viewport (@…).
      final place = latLngFromLink(
        'https://www.google.com/maps/place/Some+Shop/@13.05,80.25,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d13.0512!4d80.2534',
      )!;
      expect([place.latitude, place.longitude], [13.0512, 80.2534]);

      expect(latLngFromLink('https://maps.app.goo.gl/AbCdEf123'), isNull);
      expect(latLngFromLink(''), isNull);
      expect(latLngFromLink('0, 0'), isNull);
    });

    test('the address puts house number and place name before the pasted-link address', () {
      final p = pickedLocationFrom(12.9916, 80.2167, {
        'name': 'Phoenix Marketcity',
        'display_name': 'Phoenix Marketcity, 142, Velachery Main Road, Velachery, Chennai, Tamil Nadu, 600042, India',
        'address': {
          'house_number': '142',
          'road': 'Velachery Main Road',
          'suburb': 'Velachery',
          'city': 'Chennai',
          'state_district': 'Chennai',
          'state': 'Tamil Nadu',
          'postcode': '600042',
          'country_code': 'in',
        },
      });
      expect(p.address, '142, Phoenix Marketcity, Velachery Main Road, Velachery, Chennai, - 600042');
      expect(p.district, 'Chennai');
      expect(p.area, 'Velachery');
      expect(p.pincode, '600042');
      expect(p.mapsUrl, 'https://www.google.com/maps?q=12.991600,80.216700');
    });

    test('a spot without an address still carries its coordinates', () {
      final p = pickedLocationFrom(10.5, 79.1, null);
      expect(p.address, isEmpty);
      expect(p.district, isNull);
      expect(p.pincode, isEmpty);
      expect(p.mapsUrl, 'https://www.google.com/maps?q=10.500000,79.100000');
    });
  });

  group('pasted Location URL → pincode, district, address', () {
    // A short link as the backend resolves it: place IDs, tracking codes and
    // the place pin (!3d…!4d…) away from the view centre (@…).
    const resolved =
        'https://www.google.com/maps/place/Geniebox/@13.0831331,80.1688812,17z/data=!3m2!4b1'
        '!5s0x3a5263e43414c7eb:0xeee6ab9937cb1dfa!4m6!3m5!1s0x3a5263a337417c8d6b:0xf70bea189e0048de'
        '!8m2!3d13.0831279!4d80.1714561!16s%2Fg%2F11xgmdbprm!18m1!1e1'
        '?entry=tts&g_ep=EgoyMDI2MTIxNS4wIOC7DCoASAFQAw%3D%3D';
    final geo = {
      'display_name': '3rd Avenue, Mogappair, Chennai, Tamil Nadu, 600037, India',
      'address': {
        'road': '3rd Avenue',
        'suburb': 'Mogappair',
        'city': 'Chennai',
        'state_district': 'Chennai',
        'postcode': '600037',
        'country_code': 'in',
      },
    };

    test('six digits inside a place ID are no pincode; an address text one is', () {
      expect(pincodeInLinkText(resolved, '337417'), isFalse);
      expect(
        pincodeInLinkText(
          'https://www.google.com/maps/place/12,+Anna+Salai,+Chennai,+Tamil+Nadu+600002/@13.06,80.26,17z',
          '600002',
        ),
        isTrue,
      );
      expect(pincodeInLinkText('https://www.google.com/maps?q=KK+Nagar,+Madurai+625020', '625020'), isTrue);
      expect(pincodeInLinkText('Anna Nagar, Chennai 600040', '600040'), isTrue);
    });

    test("a short link fills the place pin's pincode, district and address", () async {
      final seen = <String>[];
      final fill = await linkFillFrom(
        {
          'resolvedUrl': resolved,
          'latitude': 13.0831331,
          'longitude': 80.1688812,
          // What the backend reads from the place ID.
          'pincode': '337417',
          'pincodeSource': 'url',
          'district': '',
          'city': '',
        },
        reverse: (lat, lng) async {
          seen.add('$lat,$lng');
          return geo;
        },
      );
      expect(seen, ['13.0831279,80.1714561']);
      expect(fill.pincode, '600037');
      expect(fill.pincodeFromText, isFalse);
      expect(fill.message, 'Pincode taken from the map location');
      expect(fill.district, 'Chennai');
      expect(fill.address, 'Geniebox, 3rd Avenue, Mogappair, Chennai, - 600037');
      expect(fill.area, 'Mogappair');
    });

    test("the backend's map pincode and district stand in when the device lookup fails", () async {
      final fill = await linkFillFrom({
        'resolvedUrl': 'https://www.google.com/maps?q=12.8342,79.7036',
        'latitude': 12.8342,
        'longitude': 79.7036,
        'pincode': '631501',
        'pincodeSource': 'map-location',
        'district': 'Kancheepuram',
        'city': 'Kanchipuram',
      }, reverse: (_, _) async => throw Exception('offline'));
      expect(fill.pincode, '631501');
      expect(fill.district, 'Kanchipuram');
      expect(fill.address, isEmpty);
    });

    test('an address link keeps its own pincode and address text', () async {
      final fill = await linkFillFrom({
        'resolvedUrl': 'https://www.google.com/maps/place/12,+Anna+Salai,+Chennai,+Tamil+Nadu+600002/@13.06,80.26,17z',
        'latitude': 13.06,
        'longitude': 80.26,
        'pincode': '600002',
        'pincodeSource': 'url',
      }, reverse: (_, _) async => geo);
      expect(fill.pincode, '600002');
      expect(fill.pincodeFromText, isTrue);
      expect(fill.address, '12, Anna Salai, Chennai, Tamil Nadu 600002');
    });

    test('districts match whatever spelling the map uses', () {
      expect(matchTamilNaduDistrict('Kancheepuram'), 'Kanchipuram');
      expect(matchTamilNaduDistrict('Thiruvallur District'), 'Tiruvallur');
      expect(matchTamilNaduDistrict('Tiruchirapalli'), 'Tiruchirappalli');
      expect(matchTamilNaduDistrict('Villupuram'), 'Viluppuram');
      expect(matchTamilNaduDistrict('The Nilgiris'), 'Nilgiris');
      expect(matchTamilNaduDistrict('Sivagangai'), 'Sivaganga');
      expect(matchTamilNaduDistrict('Thoothukkudi'), 'Thoothukudi');
      expect(matchTamilNaduDistrict('Tirupattur'), 'Tirupathur');
      expect(matchTamilNaduDistrict('Tirupur'), 'Tiruppur');
      expect(matchTamilNaduDistrict('Chengalpet'), 'Chengalpattu');
      expect(matchTamilNaduDistrict('Chennai'), 'Chennai');
      expect(matchTamilNaduDistrict('Theni'), 'Theni');
      expect(matchTamilNaduDistrict('Bengaluru Urban'), isNull);
      expect(matchTamilNaduDistrict(''), isNull);
    });
  });

  group('picker screen', () {
    final realGeo = GeolocatorPlatform.instance;
    tearDown(() => GeolocatorPlatform.instance = realGeo);

    /// Opens the picker from a Map button; the picked spot lands in [onPicked].
    Future<void> openPicker(WidgetTester tester, String url, ValueChanged<PickedLocation?> onPicked) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.panel(dark: false),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: MapPickButton(
                  onPressed: () async => onPicked(await pickLocationOnMap(context, initialUrl: url)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Map'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Pick Location'), findsOneWidget);
    }

    /// Lets the address lookup (no network in tests) end; the pin can then
    /// still be confirmed with its coordinates.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 20 && tester.widget<ButtonStyleButton>(find.byType(ElevatedButton)).onPressed == null; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.tap(find.text('Confirm Location'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('with an empty field the map opens on the live location', (tester) async {
      GeolocatorPlatform.instance = _FakeGeo(fix: _position(13.0827, 80.2707));
      PickedLocation? result;
      await openPicker(tester, '', (p) => result = p);

      await settle(tester);
      expect(find.text('13.082700, 80.270700'), findsOneWidget);
      await confirm(tester);
      expect(result?.mapsUrl, 'https://www.google.com/maps?q=13.082700,80.270700');
    });

    testWidgets('a link in the field places the pin on its spot, not the live location', (tester) async {
      GeolocatorPlatform.instance = _FakeGeo(fix: _position(13.0827, 80.2707));
      PickedLocation? result;
      await openPicker(tester, 'https://www.google.com/maps?q=11.0168,76.9558', (p) => result = p);

      await settle(tester);
      expect(find.text('11.016800, 76.955800'), findsOneWidget);
      await confirm(tester);
      expect(result?.mapsUrl, 'https://www.google.com/maps?q=11.016800,76.955800');
    });

    testWidgets('location turned off shows a prompt instead of a silent map', (tester) async {
      GeolocatorPlatform.instance = _FakeGeo(serviceOn: false);
      await openPicker(tester, '', (_) {});
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Location (GPS) is off. Turn it on to show where you are.'), findsOneWidget);
      expect(find.text('Turn on'), findsOneWidget);
      expect(find.text('Finding your current location…'), findsNothing);
    });

    testWidgets('while the first fix comes in the card says so', (tester) async {
      GeolocatorPlatform.instance = _FakeGeo();
      await openPicker(tester, '', (_) {});
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Finding your current location…'), findsOneWidget);
    });

    testWidgets('typing shows place suggestions; picking one moves the pin there', (tester) async {
      GeolocatorPlatform.instance = _FakeGeo(fix: _position(13.0827, 80.2707));
      final asked = <String>[];
      placeSuggester = (q, {near}) async {
        asked.add(q);
        return const [
          PlaceSuggestion(
            title: 'Anna Nagar Tower Park',
            subtitle: 'Anna Nagar, Chennai District, Tamil Nadu',
            lat: 13.0865,
            lng: 80.2142,
          ),
        ];
      };
      addTearDown(() => placeSuggester = suggestPlaces);
      await openPicker(tester, '', (_) {});
      await settle(tester);

      await tester.enterText(find.byType(TextField), 'an');
      await tester.pump(const Duration(milliseconds: 400));
      expect(asked, isEmpty, reason: 'fewer than 3 letters');

      await tester.enterText(find.byType(TextField), 'anna nag');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(asked, ['anna nag']);
      expect(find.text('Anna Nagar, Chennai District, Tamil Nadu'), findsOneWidget);

      // GPS updates and the address lookup do not close the suggestions.
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Anna Nagar, Chennai District, Tamil Nadu'), findsOneWidget);

      await tester.tap(find.text('Anna Nagar, Chennai District, Tamil Nadu'));
      await tester.pump();
      await settle(tester);
      expect(find.text('Anna Nagar, Chennai District, Tamil Nadu'), findsNothing);
      expect(find.text('13.086500, 80.214200'), findsOneWidget);
    });
  });

  test('Photon answers become suggestions: Indian places, readable lines', () {
    final list = placeSuggestionsFromPhoton({
      'type': 'FeatureCollection',
      'features': [
        {
          'properties': {
            'name': 'Anna Nagar West',
            'district': 'Ambattur',
            'county': 'Ambattur',
            'state': 'Tamil Nadu',
            'postcode': '600101',
            'countrycode': 'IN',
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [80.1922978, 13.0940791],
          },
        },
        {
          'properties': {
            'name': 'Anna Nagar East',
            'street': 'Anna Nagar 3rd Avenue',
            'locality': 'E Block',
            'district': 'Anna Nagar',
            'county': 'Chennai District',
            'state': 'Tamil Nadu',
            'postcode': '600102',
            'countrycode': 'IN',
          },
          'geometry': {
            'type': 'Point',
            'coordinates': [80.2195323, 13.0846503],
          },
        },
        {
          'properties': {'housenumber': '12', 'street': 'Gandhi Road', 'city': 'Madurai', 'countrycode': 'IN'},
          'geometry': {
            'type': 'Point',
            'coordinates': [78.12, 9.92],
          },
        },
        {
          'properties': {'name': 'Anna Nagar', 'state': 'Punjab', 'countrycode': 'PK'},
          'geometry': {
            'type': 'Point',
            'coordinates': [74.3, 31.5],
          },
        },
      ],
    });
    expect([for (final s in list) s.title], ['Anna Nagar West', 'Anna Nagar East', '12 Gandhi Road']);
    expect(list[0].subtitle, 'Ambattur, Tamil Nadu, 600101');
    expect(list[1].subtitle, 'Anna Nagar 3rd Avenue, E Block, Anna Nagar, Chennai District, Tamil Nadu, 600102');
    expect(list[2].subtitle, 'Madurai');
    expect([list[0].lat, list[0].lng], [13.0940791, 80.1922978]);
  });
}

Position _position(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime(2026, 12, 18),
  accuracy: 8,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// Location with access granted; [fix] is the one live position (none: the
/// first fix never comes).
class _FakeGeo extends GeolocatorPlatform {
  _FakeGeo({this.serviceOn = true, this.fix});

  final bool serviceOn;
  final Position? fix;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceOn;

  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async => LocationPermission.whileInUse;

  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async => null;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      fix == null ? const Stream.empty() : Stream.value(fix!);
}
