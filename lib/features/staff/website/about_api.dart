import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';

// About Us content (Frontend/src/store/api/aboutApi.js → AdminAboutUs.jsx):
// legacy overview, milestones, divisions, managing directors, employees and
// prestigious projects. Field names follow the backend models / validators.

/// Legacy overview — a single record (GET /legacy-overview returns a list of
/// at most one). An empty [raw] means none has been saved yet.
class AboutOverview {
  AboutOverview(this.raw);
  final Json raw;

  String get id => idOf(raw);
  bool get isNew => id.isEmpty;
  String get eyebrow => str(raw, const ['eyebrow']);
  String get title => str(raw, const ['title']);

  /// Company overview; paragraphs are separated by blank lines (web FOe:
  /// the `paragraphs` array joined, else the `companyOverview` string).
  String get companyOverview {
    final p = raw['paragraphs'];
    if (p is List) return p.map((e) => '$e').join('\n\n');
    final text = raw['companyOverview'];
    return text is String ? text : '';
  }

  String get coreStrengths => str(raw, const ['coreStrengths']);
  String get visionStatement => str(raw, const ['visionStatement']);
}

class AboutMilestone {
  AboutMilestone(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get year => str(raw, const ['Year', 'year']);
  String get description => str(raw, const ['Description', 'description', 'text']);
  String get image => str(raw, const ['milestoneImage', 'milstoneImage', 'image']);
}

/// Icon names the website renders for divisions (data/aboutData.js).
const aboutDivisionIcons = [
  'ClipboardCheck',
  'FlaskConical',
  'ShieldCheck',
  'Boxes',
  'Factory',
  'Wrench',
  'HardHat',
  'Leaf',
  'Warehouse',
  'MapPin',
];

class AboutDivision {
  AboutDivision(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get icon => str(raw, const ['icon'], 'Boxes');
  String get title => str(raw, const ['title']);
  String get tagline => str(raw, const ['tagline', 'description']);

  List<String> get points {
    final list = raw['bulletpoints'] ?? raw['points'];
    if (list is! List) return const [];
    return list.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
  }
}

class AboutDirector {
  AboutDirector(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get name => str(raw, const ['name']);
  String get role => str(raw, const ['role'], 'Managing Director');
  String get image => str(raw, const ['managerphoto', 'image']);
  String get email => str(raw, const ['email', 'mail']);
  String get phone => str(raw, const ['phone']);
  String get experience => str(raw, const ['experience']);
  String get location => str(raw, const ['location']);
}

/// Employee profile shown on the website (shared with HR → Staff).
class AboutEmployee {
  AboutEmployee(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get employeeId => str(raw, const ['employeeId']);
  String get name => str(raw, const ['name']);
  String get role => str(raw, const ['role', 'designation']);
  String get image => str(raw, const ['employeephoto', 'image']);
  String get experience => str(raw, const ['experience']);
  String get expertise => str(raw, const ['department', 'expertise']);
  String get email => str(raw, const ['email', 'mail']);
  String get phone => str(raw, const ['phone', 'mobile']);
  String get status => str(raw, const ['status']);
}

class AboutProject {
  AboutProject(this.raw);
  final Json raw;

  String get id => idOf(raw);
  String get title => str(raw, const ['title']);
  String get location => str(raw, const ['location']);
  String get description => str(raw, const ['description']);
  String get image => str(raw, const ['projectImage', 'image']);
}

/// A photo for a multipart save: a newly picked file, the current URL to
/// keep (sent back as text, like the web) or a request to clear it.
class AboutPhoto {
  const AboutPhoto({this.picked, this.keepUrl = '', this.clear = false});
  final PickedUpload? picked;
  final String keepUrl;
  final bool clear;

  bool get isEmpty => picked == null && (clear || keepUrl.isEmpty);
}

class AboutRepository {
  AboutRepository(this.api);
  final ApiClient api;

  /// Adds the photo to [fields] / returns the files map. A cleared photo
  /// sends empty strings so the backend's `{...data}` update removes it.
  Map<String, List<PickedUpload>> _photo(Map<String, dynamic> fields, String field, AboutPhoto photo) {
    final picked = photo.picked;
    if (picked != null) {
      return {
        field: [picked],
      };
    }
    if (photo.clear) {
      fields[field] = '';
      fields['image'] = '';
    } else if (photo.keepUrl.isNotEmpty) {
      fields[field] = photo.keepUrl;
    }
    return const {};
  }

  // ── Overview ── /legacy-overview
  Future<AboutOverview> overview() async {
    final res = await api.get('/legacy-overview');
    final list = listFrom(res, const ['overviews']);
    if (list.isNotEmpty) return AboutOverview(list.first);
    final single = objectFrom(res);
    return AboutOverview(idOf(single).isNotEmpty ? single : <String, dynamic>{});
  }

  /// POST creates (the backend keeps a single record); PUT /:id updates.
  Future<void> saveOverview({
    String? id,
    required String eyebrow,
    required String title,
    required String companyOverview,
    required String coreStrengths,
    required String visionStatement,
  }) async {
    final body = {
      'eyebrow': eyebrow,
      'title': title,
      'companyOverview': companyOverview,
      'paragraphs': overviewParagraphs(companyOverview),
      'coreStrengths': coreStrengths,
      'visionStatement': visionStatement,
    };
    if (id == null || id.isEmpty) {
      await api.post('/legacy-overview', body: body);
    } else {
      await api.put('/legacy-overview/$id', body: body);
    }
  }

  /// Web: `text.split(/\n\s*\n/).map(trim).filter(Boolean)`.
  static List<String> overviewParagraphs(String text) =>
      text.split(RegExp(r'\n\s*\n')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  // ── Milestones ── /legacy-milestones (multipart `milestoneImage`)
  Future<List<AboutMilestone>> milestones() async =>
      listFrom(await api.get('/legacy-milestones'), const ['milestones']).map(AboutMilestone.new).toList();

  Future<void> saveMilestone({
    String? id,
    required String year,
    required String description,
    required AboutPhoto photo,
  }) async {
    final fields = <String, dynamic>{
      'Year': year,
      'year': year,
      'Description': description,
      'description': description,
      'text': description,
    };
    final files = _photo(fields, 'milestoneImage', photo);
    fields.remove('image');
    final form = await buildFormData(fields, files: files);
    if (id == null || id.isEmpty) {
      await api.post('/legacy-milestones', body: form);
    } else {
      await api.put('/legacy-milestones/$id', body: form);
    }
  }

  Future<void> deleteMilestone(String id) => api.delete('/legacy-milestones/$id');

  // ── Divisions ── /legacy-divisions (JSON)
  Future<List<AboutDivision>> divisions() async =>
      listFrom(await api.get('/legacy-divisions'), const ['divisions']).map(AboutDivision.new).toList();

  Future<void> saveDivision({
    String? id,
    required String icon,
    required String title,
    required String tagline,
    required List<String> points,
  }) async {
    final body = {'icon': icon, 'title': title, 'tagline': tagline, 'bulletpoints': points, 'points': points};
    if (id == null || id.isEmpty) {
      await api.post('/legacy-divisions', body: body);
    } else {
      await api.put('/legacy-divisions/$id', body: body);
    }
  }

  Future<void> deleteDivision(String id) => api.delete('/legacy-divisions/$id');

  // ── Managing directors ── /directors (multipart `managerphoto`)
  Future<List<AboutDirector>> directors() async =>
      listFrom(await api.get('/directors'), const ['directors']).map(AboutDirector.new).toList();

  Future<void> saveDirector({
    String? id,
    required String name,
    required String role,
    required String email,
    required String phone,
    required String experience,
    required String location,
    required AboutPhoto photo,
  }) async {
    final fields = <String, dynamic>{
      'name': name,
      'role': role.isEmpty ? 'Managing Director' : role,
      'email': email,
      'mail': email,
      'phone': phone,
      'experience': experience,
      'location': location,
    };
    final files = _photo(fields, 'managerphoto', photo);
    final form = await buildFormData(fields, files: files);
    if (id == null || id.isEmpty) {
      await api.post('/directors', body: form);
    } else {
      await api.put('/directors/$id', body: form);
    }
  }

  Future<void> deleteDirector(String id) => api.delete('/directors/$id');

  // ── Employees ── /employees (multipart `employeephoto`; HR staff permissions)
  Future<List<AboutEmployee>> employees() async =>
      listFrom(await api.get('/employees'), const ['employees']).map(AboutEmployee.new).toList();

  Future<void> saveEmployee({
    String? id,
    required String name,
    required String role,
    required String expertise,
    required String experience,
    required String email,
    required String phone,
    required AboutPhoto photo,
  }) async {
    final fields = <String, dynamic>{
      'name': name,
      'role': role,
      'experience': experience,
      'department': expertise,
      'expertise': expertise,
      'email': email,
      'mail': email,
      'phone': phone,
    };
    final files = _photo(fields, 'employeephoto', photo);
    final form = await buildFormData(fields, files: files);
    if (id == null || id.isEmpty) {
      await api.post('/employees', body: form);
    } else {
      await api.put('/employees/$id', body: form);
    }
  }

  Future<void> deleteEmployee(String id) => api.delete('/employees/$id');

  // ── Prestigious projects ── /projects (multipart `projectImage`)
  Future<List<AboutProject>> projects() async =>
      listFrom(await api.get('/projects'), const ['projects']).map(AboutProject.new).toList();

  Future<void> saveProject({
    String? id,
    required String title,
    required String location,
    required String description,
    required AboutPhoto photo,
  }) async {
    final fields = <String, dynamic>{'title': title, 'location': location, 'description': description};
    final files = _photo(fields, 'projectImage', photo);
    final form = await buildFormData(fields, files: files);
    if (id == null || id.isEmpty) {
      await api.post('/projects', body: form);
    } else {
      await api.put('/projects/$id', body: form);
    }
  }

  Future<void> deleteProject(String id) => api.delete('/projects/$id');
}
