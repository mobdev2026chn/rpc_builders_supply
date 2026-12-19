import 'package:flutter/widgets.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import 'ops_kit.dart';
import 'table_kit.dart' show jsString;

// /api/reports — the same calls as the web's reportApi (modules, types,
// summary, charts, data, export), with the same query parameters.

class ReportModule {
  ReportModule(this.raw);
  final Json raw;
  String get key => str(raw, const ['key']);
  String get name => str(raw, const ['name'], key);
  String get description => str(raw, const ['description']);
  String get icon => str(raw, const ['icon']);
}

class ReportType {
  ReportType(this.raw);
  final Json raw;
  String get id => str(raw, const ['id', 'key']);
  String get name => str(raw, const ['name'], id);
  String get description => str(raw, const ['description']);
  List<String> get statuses => (raw['statuses'] is List ? raw['statuses'] as List : const [])
      .map((e) => '$e')
      .where((s) => s.isNotEmpty)
      .toList();
}

class ReportKpi {
  ReportKpi(this.raw);
  final Json raw;
  String get label => str(raw, const ['label']);

  /// The value as the web prints it (numbers unformatted, text as sent).
  String get value => jsString(raw['value']);

  /// Optional text beside the value.
  String get subtitle => str(raw, const ['subtitle']);

  /// An Ant Design icon name, e.g. "CheckCircle".
  String get icon => str(raw, const ['icon']);
  String get color => str(raw, const ['color']);
}

class ReportChart {
  ReportChart(this.raw);
  final Json raw;
  String get id => str(raw, const ['id']);
  String get title => str(raw, const ['title'], 'Chart');
  String get type => str(raw, const ['type'], 'bar');

  /// The series colour of a single-series chart.
  String get color => str(raw, const ['color']);
  List<Json> get data => asJsonList(raw['data']);
  List<(String, String, String)> get keys => [
    for (final k in asJsonList(raw['keys']))
      (str(k, const ['dataKey']), str(k, const ['name', 'dataKey']), str(k, const ['color'])),
  ];
}

class ReportColumn {
  const ReportColumn(this.key, this.title, [String? typeKey]) : typeKey = typeKey ?? key;

  /// Where the value is read from (`dataIndex`).
  final String key;
  final String title;

  /// The column `key`, which decides tag / bold rendering on the web.
  final String typeKey;
}

class ReportTable {
  const ReportTable(this.items, this.columns, this.total, this.pages);
  final List<Json> items;
  final List<ReportColumn> columns;
  final int total;
  final int pages;
}

class ReportExport {
  const ReportExport(this.items, this.columns, this.filename);
  final List<Json> items;
  final List<ReportColumn> columns;
  final String filename;
}

/// Filters shared by summary / charts / data / export.
class ReportQuery {
  const ReportQuery({
    required this.module,
    this.reportType,
    this.startDate,
    this.endDate,
    this.status,
    this.search,
  });
  final String module;
  final String? reportType;
  final DateTime? startDate;
  final DateTime? endDate;
  final String? status;
  final String? search;

  /// The query string; the charts call leaves the search out, like the web.
  Map<String, dynamic> toQuery({bool withSearch = true}) => {
    'module': module,
    'reportType': reportType,
    'startDate': startDate == null ? null : ymd(startDate!),
    'endDate': endDate == null ? null : ymd(endDate!),
    'status': status,
    if (withSearch) 'search': search,
  };
}

class ReportsRepository {
  ReportsRepository(this._api);
  final ApiClient _api;

  static ReportsRepository of(BuildContext context) => opsRepo(context, ReportsRepository.new);

  Future<List<ReportModule>> modules() async => listFrom(
    await _api.get('/reports/modules'),
  ).map(ReportModule.new).where((m) => m.key.isNotEmpty).toList();

  Future<List<ReportType>> types(String module) async {
    final res = await _api.get('/reports/types', query: {'module': module});
    return listFrom(res, const ['reportTypes']).map(ReportType.new).where((t) => t.id.isNotEmpty).toList();
  }

  Future<List<ReportKpi>> summary(ReportQuery q) async =>
      listFrom(await _api.get('/reports/summary', query: q.toQuery())).map(ReportKpi.new).toList();

  Future<List<ReportChart>> charts(ReportQuery q) async {
    final res = await _api.get('/reports/charts', query: q.toQuery(withSearch: false));
    return listFrom(res, const ['charts']).map(ReportChart.new).toList();
  }

  /// One page of records (the web's table starts at 10 a page).
  Future<ReportTable> data(ReportQuery q, {int page = 1, int limit = 10}) async {
    final res = asJson(
      await _api.get('/reports/data', query: {...q.toQuery(), 'page': page, 'limit': limit}),
    );
    final d = objectFrom(res);
    final items = asJsonList(d['items']);
    final columns = [
      for (final c in asJsonList(d['columns']))
        ReportColumn(
          str(c, const ['dataIndex', 'key']),
          str(c, const ['title', 'label', 'key']),
          str(c, const ['key', 'dataIndex']),
        ),
    ].where((c) => c.key.isNotEmpty).toList();
    return ReportTable(
      items,
      columns,
      numOr(d, const ['total'], items.length).toInt(),
      numOr(d, const ['pages', 'totalPages'], 1).toInt(),
    );
  }

  Future<ReportExport> export(ReportQuery q) async {
    final d = objectFrom(await _api.get('/reports/export', query: q.toQuery()));
    return ReportExport(
      asJsonList(d['items']),
      [
        for (final c in asJsonList(d['columns']))
          ReportColumn(str(c, const ['key', 'dataIndex']), str(c, const ['label', 'title', 'key'])),
      ].where((c) => c.key.isNotEmpty).toList(),
      str(d, const ['filename'], 'RPC_${q.module}_report'),
    );
  }
}
