import 'package:dio/dio.dart';

/// All 38 districts of Tamil Nadu — same list as
/// Frontend/src/data/tamilNaduDistricts.js. Customers pick their delivery
/// district at sign-up; it drives regional pricing and lead routing.
const List<String> tamilNaduDistricts = [
  'Ariyalur',
  'Chengalpattu',
  'Chennai',
  'Coimbatore',
  'Cuddalore',
  'Dharmapuri',
  'Dindigul',
  'Erode',
  'Kallakurichi',
  'Kanchipuram',
  'Kanyakumari',
  'Karur',
  'Krishnagiri',
  'Madurai',
  'Mayiladuthurai',
  'Nagapattinam',
  'Namakkal',
  'Nilgiris',
  'Perambalur',
  'Pudukkottai',
  'Ramanathapuram',
  'Ranipet',
  'Salem',
  'Sivaganga',
  'Tenkasi',
  'Thanjavur',
  'Theni',
  'Thoothukudi',
  'Tiruchirappalli',
  'Tirunelveli',
  'Tirupathur',
  'Tiruppur',
  'Tiruvallur',
  'Tiruvannamalai',
  'Tiruvarur',
  'Vellore',
  'Viluppuram',
  'Virudhunagar',
];

/// Other names maps use for a district.
const _districtAliases = {
  'Chengalpet': 'Chengalpattu',
  'Chingleput': 'Chengalpattu',
  'Trichy': 'Tiruchirappalli',
  'Tiruchi': 'Tiruchirappalli',
  'Tuticorin': 'Thoothukudi',
  'Kanniyakumari': 'Kanyakumari',
  'Ooty': 'Nilgiris',
  'Udhagamandalam': 'Nilgiris',
  'Tanjore': 'Thanjavur',
  'Madras': 'Chennai',
};

/// A district name reduced to its sound: "Thiruvallur" and "Tiruvallur",
/// "Kancheepuram" and "Kanchipuram" give the same key.
String _districtKey(String name) {
  var t = name.toLowerCase().replaceAll(RegExp(r'\bdistrict\b'), '').trim();
  if (t.startsWith('the ')) t = t.substring(4);
  t = t
      .replaceAll(RegExp('[^a-z]'), '')
      .replaceAll('th', 't')
      .replaceAll('ee', 'i')
      .replaceAll('oo', 'u');
  return t.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
}

/// The [tamilNaduDistricts] entry a map's district name refers to, whatever
/// its spelling ("Kancheepuram", "Thiruvallur", "Tiruchirapalli",
/// "Villupuram", "The Nilgiris", "Sivagangai"…). Null when none matches.
String? matchTamilNaduDistrict(String? name) {
  final key = _districtKey(name ?? '');
  if (key.length < 3) return null;
  for (final e in _districtAliases.entries) {
    if (_districtKey(e.key) == key) return e.value;
  }
  for (final d in tamilNaduDistricts) {
    if (_districtKey(d) == key) return d;
  }
  // "Sivagangai" / "Sivaganga": one name starts with the other.
  if (key.length < 5) return null;
  for (final d in tamilNaduDistricts) {
    final k = _districtKey(d);
    if (k.length >= 5 && (k.startsWith(key) || key.startsWith(k))) return d;
  }
  return null;
}

/// The website's pincode lookup (`Vy` in the live bundle): a 6-digit PIN is
/// sent to the India Post API with a 4-second limit, and the first post
/// office's `District || Taluk` is the city. This returns that city's entry
/// in [tamilNaduDistricts] when the names match (case ignored), as the
/// signup form does; anything else gives null.
Future<String?> lookupDistrictForPincode(String rawCode) async {
  final code = rawCode.trim();
  if (!RegExp(r'^\d{6}$').hasMatch(code)) return null;
  try {
    final res = await Dio()
        .get<dynamic>('https://api.postalpincode.in/pincode/$code')
        .timeout(const Duration(seconds: 4));
    return districtFromPincodeResponse(res.data);
  } catch (_) {
    return null;
  }
}

/// The district the web's signup form picks from an India Post API reply.
String? districtFromPincodeResponse(dynamic data) {
  if (data is! List || data.isEmpty || data.first is! Map) return null;
  final first = data.first as Map;
  if (first['Status'] != 'Success') return null;
  final offices = first['PostOffice'];
  if (offices is! List || offices.isEmpty || offices.first is! Map) return null;
  final office = offices.first as Map;
  String text(dynamic v) => v == null ? '' : v.toString();
  final district = text(office['District']);
  final city = district.isNotEmpty ? district : text(office['Taluk']);
  if (city.isEmpty) return null;
  final lower = city.toLowerCase();
  for (final d in tamilNaduDistricts) {
    if (d.toLowerCase() == lower) return d;
  }
  return null;
}
