/// Safe accessors for the loosely-typed JSON the Express/Mongo backend
/// returns. Documents vary between endpoints (`_id` vs `id`, populated refs
/// vs raw ObjectIds, numbers sent as strings), so every read goes through
/// these helpers instead of hard casts.
library;

typedef Json = Map<String, dynamic>;

Json asJson(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((k, v) => MapEntry(k.toString(), v));
  return <String, dynamic>{};
}

List<Json> asJsonList(dynamic value) {
  if (value is List) {
    return value.whereType<Map>().map(asJson).toList();
  }
  return const [];
}

/// Reads a nested value by dotted path, e.g. `pick(j, 'customer.fullName')`.
dynamic pick(Json json, String path) {
  dynamic cur = json;
  for (final part in path.split('.')) {
    if (cur is Map) {
      cur = cur[part];
    } else {
      return null;
    }
  }
  return cur;
}

/// First non-empty string among the given paths.
String str(Json json, List<String> paths, [String fallback = '']) {
  for (final p in paths) {
    final v = pick(json, p);
    if (v == null) continue;
    if (v is String) {
      if (v.trim().isNotEmpty) return v.trim();
      continue;
    }
    if (v is num || v is bool) return v.toString();
    if (v is Map) {
      // Populated ref — try the usual display keys.
      final m = asJson(v);
      final inner = str(m, const ['name', 'fullName', 'title', 'label', 'companyName']);
      if (inner.isNotEmpty) return inner;
    }
  }
  return fallback;
}

/// First value that parses as a number among the given paths.
num? numOrNull(Json json, List<String> paths) {
  for (final p in paths) {
    final v = pick(json, p);
    if (v is num) return v;
    if (v is String) {
      final parsed = num.tryParse(v.replaceAll(RegExp(r'[^0-9.\-]'), ''));
      if (parsed != null) return parsed;
    }
  }
  return null;
}

num numOr(Json json, List<String> paths, [num fallback = 0]) =>
    numOrNull(json, paths) ?? fallback;

bool boolOr(Json json, List<String> paths, [bool fallback = false]) {
  for (final p in paths) {
    final v = pick(json, p);
    if (v is bool) return v;
    if (v is String) {
      if (v == 'true') return true;
      if (v == 'false') return false;
    }
  }
  return fallback;
}

DateTime? dateOrNull(Json json, List<String> paths) {
  for (final p in paths) {
    final v = pick(json, p);
    if (v is String && v.isNotEmpty) {
      final d = DateTime.tryParse(v);
      if (d != null) return d.toLocal();
    }
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v).toLocal();
  }
  return null;
}

/// The Mongo id of a document or a populated reference.
String idOf(dynamic value) {
  if (value == null) return '';
  if (value is String) return value;
  if (value is Map) {
    final m = asJson(value);
    return str(m, const ['_id', 'id']);
  }
  return value.toString();
}

/// Unwraps the common response envelopes: `{data: [...]}`, `{data: {items}}`,
/// or a bare list. [keys] lists collection keys to try (e.g. 'leads').
List<Json> listFrom(dynamic response, [List<String> keys = const []]) {
  if (response is List) return asJsonList(response);
  final json = asJson(response);
  for (final k in [...keys, 'data', 'items', 'results', 'docs', 'records']) {
    final v = json[k];
    if (v is List) return asJsonList(v);
    if (v is Map) {
      final nested = listFrom(v, keys);
      if (nested.isNotEmpty) return nested;
    }
  }
  return const [];
}

/// Unwraps `{data: {...}}` / `{<key>: {...}}` single-object envelopes.
Json objectFrom(dynamic response, [List<String> keys = const []]) {
  final json = asJson(response);
  for (final k in [...keys, 'data']) {
    final v = json[k];
    if (v is Map) return asJson(v);
  }
  return json;
}
