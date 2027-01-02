import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import 'crm_records_models.dart';

/// Every endpoint the CRM record screens call (customers, customer RFQs,
/// companies, contacts, agents). Shapes follow Backend/src/routes +
/// controllers for /customers, /rfqs, /companies, /contacts, /agents, and
/// the shared /orders, /products, /vendors, /documents, /users endpoints.
class CrmRecordsRepository {
  CrmRecordsRepository(this._api);
  final ApiClient _api;

  /// The repository provided above [context] (tests inject a fake), or one
  /// built over the app's [ApiClient].
  static CrmRecordsRepository of(BuildContext context) {
    try {
      return Provider.of<CrmRecordsRepository>(context, listen: false);
    } on ProviderNotFoundException {
      return CrmRecordsRepository(context.read<ApiClient>());
    }
  }

  static List<String>? _uomCache;
  static List<num>? _gstCache;

  // ─── Customers ──────────────────────────────────────────────────────────────

  /// GET /customers — full (server-scoped) list; the web filters on the device.
  Future<List<CustomerRecord>> customers() async =>
      listFrom(await _api.get('/customers'), const ['customers', 'data']).map(CustomerRecord.new).toList();

  /// GET /customers/:id (Mongo id or CUST-… code).
  Future<CustomerRecord> customer(String id) async {
    final res = asJson(await _api.get('/customers/$id'));
    final doc = objectFrom(res, const ['customer', 'data']);
    if (doc['linkedCompany'] == null && res['linkedCompany'] is Map) {
      doc['linkedCompany'] = res['linkedCompany'];
    }
    return CustomerRecord(doc);
  }

  Future<String> nextCustomerId() async =>
      str(asJson(await _api.get('/customers/next-id')), const ['customerId', 'data.customerId']);

  /// GET /customers/check-phone → `{exists, customerId, customerName, message}`.
  Future<Json> checkCustomerPhone(String phone, {String? excludeId}) async => asJson(
    await _api.get(
      '/customers/check-phone',
      query: {'phone': phone, if (excludeId != null && excludeId.isNotEmpty) 'excludeId': excludeId},
    ),
  );

  /// POST /customers/upload-image (multipart `image`) → S3 url.
  Future<String> uploadCustomerImage(PickedUpload file) async {
    final form = await buildFormData(
      const {},
      files: {
        'image': [file],
      },
    );
    final res = asJson(await _api.post('/customers/upload-image', body: form));
    return str(res, const ['url', 'fileUrl', 'data.url']);
  }

  /// POST /customers/bulk-import (ImportCustomersModal). Note: the backend
  /// controller exists but customer.route.js does not mount this path.
  Future<Json> importCustomers(List<Json> customers, String duplicateAction) async => asJson(
    await _api.post(
      '/customers/bulk-import',
      body: {
        'customers': customers,
        'options': {'duplicateAction': duplicateAction},
      },
    ),
  );

  /// GET /settings/crm (super admin): the inactivity rule shown on the
  /// "Inactivity: Nd" button of Customer Management / Companies.
  Future<Json> crmSettings() async => objectFrom(await _api.get('/settings/crm'), const ['data']);

  /// GET /settings/crm, unwrapped as is (the customer form reads
  /// `data.allowDuplicateCustomers ?? allowDuplicateCustomers`).
  Future<Json> crmSettingsResponse() async => asJson(await _api.get('/settings/crm'));

  Future<CustomerRecord> createCustomer(Json body) async =>
      CustomerRecord(objectFrom(await _api.post('/customers', body: body), const ['customer', 'data']));

  Future<CustomerRecord> updateCustomer(String id, Json body) async =>
      CustomerRecord(objectFrom(await _api.put('/customers/$id', body: body), const ['customer', 'data']));

  /// Available-credit change goes to administrators for approval.
  Future<String> requestCreditChange(String id, num availableCredit) async => str(
    asJson(
      await _api.post('/customers/$id/credit-change-request', body: {'availableCredit': availableCredit}),
    ),
    const ['message'],
    'Credit change sent for approval.',
  );

  Future<void> setCustomerActive(String id, bool active) =>
      _api.patch('/customers/$id/status', body: {'isActive': active});

  Future<String> deleteCustomer(String id) async => str(asJson(await _api.delete('/customers/$id')), const [
    'message',
  ], 'Customer moved to Deleted History.');

  /// POST /customers/:id/payment → `{message, pendingApproval?}`.
  Future<Json> recordCustomerPayment(String id, Json body) async =>
      asJson(await _api.post('/customers/$id/payment', body: body));

  Future<void> addCustomerNote(String id, String content, String author) =>
      _api.post('/customers/$id/notes', body: {'content': content, 'author': author});
  Future<void> updateCustomerNote(String id, String noteId, String content, {String? author}) =>
      _api.put('/customers/$id/notes/$noteId', body: {'content': content, 'author': ?author});
  Future<void> deleteCustomerNote(String id, String noteId) => _api.delete('/customers/$id/notes/$noteId');

  Future<void> addCustomerFollowup(String id, Json body) => _api.post('/customers/$id/followups', body: body);
  Future<void> updateCustomerFollowup(String id, String followupId, Json body) =>
      _api.put('/customers/$id/followups/$followupId', body: body);
  Future<void> deleteCustomerFollowup(String id, String followupId) =>
      _api.delete('/customers/$id/followups/$followupId');

  Future<void> addCustomerReminder(String id, Json body) => _api.post('/customers/$id/reminders', body: body);
  Future<void> updateCustomerReminder(String id, String reminderId, Json body) =>
      _api.put('/customers/$id/reminders/$reminderId', body: body);
  Future<void> deleteCustomerReminder(String id, String reminderId) =>
      _api.delete('/customers/$id/reminders/$reminderId');

  // ─── Documents (Document Management, CUSTOMER category) ─────────────────────

  Future<List<DocumentRecord>> customerDocuments(String customerMongoId) async => listFrom(
    await _api.get('/documents', query: {'category': 'CUSTOMER', 'entityId': customerMongoId, 'limit': 100}),
    const ['items', 'data'],
  ).map(DocumentRecord.new).toList();

  /// Uploads the file (multipart `file`) then registers the document.
  Future<void> addCustomerDocument({
    required CustomerRecord customer,
    required PickedUpload file,
    required String title,
    required String subType,
    String documentNumber = '',
    String notes = '',
    DateTime? expiryDate,
  }) async {
    final form = await buildFormData(
      const {'category': 'CUSTOMER'},
      files: {
        'file': [file],
      },
    );
    final up = asJson(await _api.post('/documents/upload', body: form));
    final fileUrl = str(up, const ['fileUrl', 'url']);
    await _api.post(
      '/documents',
      body: {
        'title': title,
        'category': 'CUSTOMER',
        'subType': subType,
        'documentNumber': documentNumber,
        'entityId': customer.id,
        'entityModel': 'Customer',
        'entityName': customer.name,
        'fileUrl': fileUrl,
        'fileKey': str(up, const ['fileKey', 'key']),
        'fileName': str(up, const ['fileName'], file.name),
        'fileType': str(up, const ['fileType'], mimeTypeFor(file.extension)),
        'fileSize': numOr(up, const ['fileSize']),
        'status': 'VERIFIED',
        'notes': notes,
        if (expiryDate != null) 'expiryDate': expiryDate.toIso8601String(),
        'tags': const <String>[],
      },
    );
  }

  Future<void> deleteDocument(String id) => _api.delete('/documents/$id');

  // ─── Orders (read + payment) ────────────────────────────────────────────────

  /// GET /orders — needs order-management view; filtered on the device.
  Future<List<OrderRecord>> orders() async =>
      listFrom(await _api.get('/orders'), const ['orders', 'data']).map(OrderRecord.new).toList();

  /// POST /orders/:id/payments — queued for Accounts approval.
  Future<Json> addOrderPayment(String orderId, Json body) async =>
      asJson(await _api.post('/orders/$orderId/payments', body: body));

  /// POST /orders/upload-receipt (multipart `file`) → S3 url.
  Future<String> uploadReceipt(PickedUpload file) async {
    final form = await buildFormData(
      const {},
      files: {
        'file': [file],
      },
    );
    return str(asJson(await _api.post('/orders/upload-receipt', body: form)), const ['url', 'data.url']);
  }

  // ─── Customer RFQs ──────────────────────────────────────────────────────────

  Future<List<RfqRecord>> rfqs({String? search}) async => listFrom(
    await _api.get('/rfqs', query: {'search': search}),
    const ['rfqs', 'data'],
  ).map(RfqRecord.new).toList();

  /// GET /rfqs/:id returns the raw document; the list adds credit details,
  /// so the matching list row is merged in when it can be found.
  Future<RfqRecord> rfq(String id) async {
    final doc = objectFrom(await _api.get('/rfqs/$id'), const ['rfq', 'data']);
    final number = str(doc, const ['rfqNumber']);
    if (number.isNotEmpty) {
      try {
        final rows = await rfqs(search: number);
        final match = rows.where((r) => r.id == id || r.number == number).firstOrNull;
        if (match != null) return RfqRecord({...match.raw, ...doc, ..._enrichment(match.raw)});
      } catch (_) {
        // The detail still works without the credit enrichment.
      }
    }
    return RfqRecord(doc);
  }

  static Json _enrichment(Json row) => {
    for (final k in const [
      'paymentStage',
      'creditDeclinedAmount',
      'creditAvailableForDeclined',
      'customerDetails',
      'companyDetails',
      'customerCreditLimit',
      'customerAvailableCredit',
      'customerUsedCredit',
      'customerCreditDueDays',
      'customerCreditDueDate',
      'customerCreditStatus',
      'creditAlertStatus',
      'sourceType',
      'customerId',
      'companyId',
      'companyName',
    ])
      if (row[k] != null) k: row[k],
  };

  /// POST /rfqs → `{rfq, customer, lead, customerCreated, leadCreated, message}`.
  Future<Json> createRfq(Json body) async => asJson(await _api.post('/rfqs', body: body));

  /// PUT /rfqs/:id → updates an un-converted RFQ.
  Future<Json> updateRfq(String id, Json body) async => asJson(await _api.put('/rfqs/$id', body: body));

  Future<void> updateRfqStatus(String id, String status) =>
      _api.patch('/rfqs/$id/status', body: {'status': status});

  /// POST /rfqs/:id/accept — payment lines; creates the sales orders.
  Future<Json> acceptRfq(String id, Json body) async =>
      asJson(await _api.post('/rfqs/$id/accept', body: body));

  Future<Json> convertRfqItems(
    String id, {
    required List<String> itemIds,
    required List<int> itemIndices,
    String? deliveryAddress,
  }) async => asJson(
    await _api.post(
      '/rfqs/$id/convert-items',
      body: {
        'itemIds': itemIds,
        'itemIndices': itemIndices,
        'createProduct': true,
        if (deliveryAddress != null && deliveryAddress.isNotEmpty) 'customDeliveryAddress': deliveryAddress,
      },
    ),
  );

  Future<Json> convertRfqLead(String id) async => asJson(await _api.post('/rfqs/$id/convert-lead'));

  Future<String> requestCreditApproval(
    String id, {
    required num limit,
    required int days,
    String notes = '',
  }) async => str(
    asJson(
      await _api.post(
        '/rfqs/$id/request-credit-approval',
        body: {'notes': notes, 'requestedCreditLimit': limit, 'requestedCreditDays': days},
      ),
    ),
    const ['message'],
    'Credit request sent for approval.',
  );

  Future<String> resolveCreditApproval(
    String id, {
    required bool accept,
    num creditGranted = 0,
    int? creditDays,
    String remarks = '',
  }) async => str(
    asJson(
      await _api.patch(
        '/rfqs/$id/resolve-credit-approval',
        body: {
          'decision': accept ? 'accepted' : 'declined',
          'creditGranted': creditGranted,
          'creditDays': ?creditDays,
          'remarks': remarks,
        },
      ),
    ),
    const ['message'],
    accept ? 'Credit approved.' : 'Credit declined.',
  );

  Future<List<Json>> expiredCredits() async =>
      listFrom(await _api.get('/rfqs/credit-expired'), const ['expired', 'data']);

  Future<String> releaseCredit(String partyType, String partyId, {int? days}) async => str(
    asJson(
      await _api.post(
        '/rfqs/credit-release',
        body: {'partyType': partyType, 'partyId': partyId, 'days': ?days},
      ),
    ),
    const ['message'],
    'Credit released.',
  );

  Future<Json> generateRfqInvoice(String id) async =>
      objectFrom(await _api.post('/rfqs/$id/invoice/generate'), const ['invoice']);

  Future<void> deleteRfq(String id) => _api.delete('/rfqs/$id');

  Future<List<String>> unitsOfMeasure() async {
    if (_uomCache != null) return _uomCache!;
    final list = listFrom(await _api.get('/rfqs/masters/uom'), const ['units', 'data'])
        .where((u) => str(u, const ['status'], 'active').toLowerCase() != 'inactive')
        .map((u) => str(u, const ['name']))
        .where((s) => s.isNotEmpty)
        .toList();
    return _uomCache = list;
  }

  Future<List<num>> gstRates() async {
    if (_gstCache != null) return _gstCache!;
    final list = listFrom(await _api.get('/rfqs/masters/gst-rates'), const [
      'rates',
      'data',
    ]).map((r) => numOrNull(r, const ['rate'])).whereType<num>().toList()..sort();
    return _gstCache = list;
  }

  // RFQ form masters, uncached (Super Admin adds / deletes them from the form).

  /// GET /rfqs/masters/uom — `{name, _id}` rows.
  Future<List<Json>> rfqUnitMasters() async =>
      listFrom(await _api.get('/rfqs/masters/uom'), const ['units', 'data']);

  Future<void> createRfqUnit(String name) async {
    await _api.post('/rfqs/masters/uom', body: {'name': name});
    _uomCache = null;
  }

  Future<void> deleteRfqUnit(String id) async {
    await _api.delete('/rfqs/masters/uom/$id');
    _uomCache = null;
  }

  /// GET /rfqs/masters/gst-rates — `{rate, label, _id}` rows.
  Future<List<Json>> rfqGstRateMasters() async =>
      listFrom(await _api.get('/rfqs/masters/gst-rates'), const ['rates', 'data']);

  Future<void> createRfqGstRate(num rate, String label) async {
    await _api.post('/rfqs/masters/gst-rates', body: {'rate': rate, 'label': label});
    _gstCache = null;
  }

  Future<void> deleteRfqGstRate(String id) async {
    await _api.delete('/rfqs/masters/gst-rates/$id');
    _gstCache = null;
  }

  /// GET /users — the RFQ form's Super Admin fallback when staff-options is empty.
  Future<List<Json>> rfqStaffUsers() async => listFrom(await _api.get('/users'), const ['users', 'data']);

  Future<List<Json>> savedDeliveryAddresses(Map<String, dynamic> query) async =>
      listFrom(await _api.get('/rfqs/delivery-addresses', query: query), const ['addresses', 'data']);

  Future<List<ProductOption>> products() async =>
      listFrom(await _api.get('/products'), const ['data', 'products']).map(ProductOption.new).toList();

  /// GET /account-companies?status=Active — the Create RFQ cart's
  /// "Account Company" select (`companies`, else `data`, else the array).
  Future<List<Json>> activeAccountCompanies() async =>
      listFrom(await _api.get('/account-companies', query: {'status': 'Active'}), const ['companies', 'data']);

  /// GET /companies with no params — the Create RFQ page's company list
  /// (the server's default page size applies, as on the web).
  Future<List<Json>> rfqCompanies() async => listFrom(await _api.get('/companies'), const ['companies', 'data']);

  /// GET /vendors (vendor-management view). With a pincode the backend
  /// returns vendors serving that area.
  Future<List<VendorOption>> vendors({String? pincode}) async => listFrom(
    await _api.get(
      '/vendors',
      query: {
        if (pincode != null && RegExp(r'^\d{6}$').hasMatch(pincode)) ...{
          'pincode': pincode,
          'radiusRule': 'service-area',
        },
      },
    ),
    const ['vendors', 'data'],
  ).map(VendorOption.new).toList();

  /// GET /vendors with the Matched Vendors filters — productId /
  /// productCategory / productSubCategory, pincode + radiusRule, and the
  /// entity* params that make the backend add "Last Delivery" details.
  Future<List<Json>> matchVendors(Json query) async =>
      listFrom(await _api.get('/vendors', query: query), const ['vendors', 'data']);

  Future<List<Json>> leads() async => listFrom(await _api.get('/leads'), const ['leads', 'data']);

  Future<List<StaffOption>> staffOptions() async =>
      listFrom(await _api.get('/users/staff-options'), const ['staff', 'data']).map(StaffOption.new).toList();

  /// GET /users (the web's useGetUsersQuery) — raw user documents.
  Future<List<Json>> userDocuments() async => listFrom(await _api.get('/users'), const ['users', 'data']);

  Future<List<Json>> productCategories() async =>
      listFrom(await _api.get('/product-categories'), const ['data', 'categories']);

  // ─── Companies ──────────────────────────────────────────────────────────────

  /// GET /companies (the web Companies page sends its search box as `search`).
  Future<List<CompanyRecord>> companies({String? search}) async => listFrom(
    await _api.get('/companies', query: {'limit': 1000, 'search': ?search}),
    const ['companies', 'data'],
  ).map(CompanyRecord.new).toList();

  Future<Json> companyStats() async => objectFrom(await _api.get('/companies/stats'), const ['stats']);

  Future<CompanyRecord> company(String id) async =>
      CompanyRecord(objectFrom(await _api.get('/companies/$id'), const ['company', 'data']));

  Future<String> nextCompanyId() async =>
      str(asJson(await _api.get('/companies/next-id')), const ['companyId', 'data.companyId']);

  Future<CompanyRecord> createCompany(Json body) async =>
      CompanyRecord(objectFrom(await _api.post('/companies', body: body), const ['company', 'data']));

  Future<CompanyRecord> updateCompany(String id, Json body) async =>
      CompanyRecord(objectFrom(await _api.put('/companies/$id', body: body), const ['company', 'data']));

  Future<void> deleteCompany(String id) => _api.delete('/companies/$id');

  Future<void> assignCompany(String id, String? userId) =>
      _api.put('/companies/$id/assign', body: {'userId': userId ?? ''});

  Future<void> addCompanyPlant(String id, Json body) => _api.post('/companies/$id/plants', body: body);

  Future<void> deleteCompanyPlant(String id, String plantId) => _api.delete('/companies/$id/plants/$plantId');

  Future<Json> resolveLocationUrl(String url) async =>
      asJson(await _api.get('/vendors/resolve-location-url', query: {'url': url}));

  Future<List<Json>> companyContacts(String id) async =>
      listFrom(await _api.get('/companies/$id/contacts'), const ['contacts']);
  Future<void> addCompanyContact(String id, Json body) => _api.post('/companies/$id/contacts', body: body);
  Future<void> updateCompanyContact(String id, String contactId, Json body) =>
      _api.put('/companies/$id/contacts/$contactId', body: body);
  Future<void> deleteCompanyContact(String id, String contactId) =>
      _api.delete('/companies/$id/contacts/$contactId');

  Future<List<Json>> companyCustomers(String id) async =>
      listFrom(await _api.get('/companies/$id/customers'), const ['customers']);
  Future<void> attachCustomer(String id, String customerId) =>
      _api.post('/companies/$id/customers/$customerId');
  Future<void> detachCustomer(String id, String customerId) =>
      _api.delete('/companies/$id/customers/$customerId');

  Future<List<Json>> companyTasks(String id) async =>
      listFrom(await _api.get('/companies/$id/tasks'), const ['reminders', 'tasks']);
  Future<void> addCompanyTask(String id, Json body) => _api.post('/companies/$id/tasks', body: body);
  Future<void> updateCompanyTask(String id, String taskId, Json body) =>
      _api.put('/companies/$id/tasks/$taskId', body: body);
  Future<void> deleteCompanyTask(String id, String taskId) => _api.delete('/companies/$id/tasks/$taskId');

  Future<List<RfqRecord>> companyRfqs(String id) async =>
      listFrom(await _api.get('/companies/$id/rfqs'), const ['rfqs']).map(RfqRecord.new).toList();

  /// `{orders (delivered + paid), currentOrders}`.
  Future<Json> companyPurchases(String id) async => asJson(await _api.get('/companies/$id/purchases'));

  Future<List<Json>> companyProducts(String id) async =>
      listFrom(await _api.get('/companies/$id/products'), const ['products']);
  Future<void> addCompanyProduct(String id, Json body) => _api.post('/companies/$id/products', body: body);
  Future<void> deleteCompanyProduct(String id, String productId) =>
      _api.delete('/companies/$id/products/$productId');

  Future<void> addCompanySale(String id, Json body) => _api.post('/companies/$id/sales', body: body);
  Future<void> deleteCompanySale(String id, String transactionId) =>
      _api.delete('/companies/$id/sales/$transactionId');

  /// POST /companies/:id/activities — [category] is note | task |
  /// transaction | audit (the web's "Log Note / Activity" Category select).
  Future<void> addCompanyActivity(String id, String action, String description, {String category = 'note'}) =>
      _api.post(
        '/companies/$id/activities',
        body: {'action': action, 'description': description, 'category': category},
      );

  // ─── Contacts directory ─────────────────────────────────────────────────────

  static const contactEndpoints = {
    'leads': '/contacts/leads',
    'customers': '/contacts/customers',
    'companyContacts': '/contacts/company-contacts',
    'staff': '/contacts/staff',
    'additional': '/contacts/additional',
  };

  Future<Json> contactStats({String? search, String? district, String? category}) async => objectFrom(
    await _api.get('/contacts/stats', query: {'search': search, 'district': district, 'category': category}),
    const ['stats'],
  );

  Future<PagedRows<ContactRow>> contacts(
    String tab, {
    int page = 1,
    int limit = 25,
    String? search,
    String? district,
    String? category,
  }) async {
    final res = asJson(
      await _api.get(
        contactEndpoints[tab] ?? '/contacts/additional',
        query: {
          'page': page,
          'limit': limit,
          'search': search,
          'district': district,
          if (tab == 'additional') 'category': category,
        },
      ),
    );
    final rows = listFrom(res, const ['data', 'contacts']).map(ContactRow.new).toList();
    final total = numOr(res, const ['total'], rows.length).toInt();
    final pages = numOr(res, const ['totalPages'], 1).toInt();
    return PagedRows(
      rows,
      total: total,
      page: numOr(res, const ['page'], page).toInt(),
      totalPages: pages < 1 ? 1 : pages,
    );
  }

  Future<void> createContact(Json body) => _api.post('/contacts/additional', body: body);

  /// POST /contacts/additional/import (ImportContactsModal).
  Future<Json> importContacts(List<Json> contacts, String duplicateAction) async => asJson(
    await _api.post(
      '/contacts/additional/import',
      body: {
        'contacts': contacts,
        'options': {'duplicateAction': duplicateAction},
      },
    ),
  );

  /// GET /contacts/export — every row of a tab (or 'all') for the Excel export.
  Future<List<Json>> exportContacts({
    required String tab,
    String? search,
    String? district,
    String? category,
  }) async => listFrom(
    await _api.get(
      '/contacts/export',
      query: {'tab': tab, 'search': search, 'district': district, 'category': category},
    ),
    const ['data', 'contacts'],
  );
  Future<void> updateContact(String id, Json body) => _api.put('/contacts/additional/$id', body: body);
  Future<void> deleteContact(String id) => _api.delete('/contacts/additional/$id');

  Future<List<Json>> contactCategories() async =>
      listFrom(await _api.get('/contacts/categories'), const ['categories', 'data']);
  Future<void> addContactCategory(String name) => _api.post('/contacts/categories', body: {'name': name});
  Future<void> deleteContactCategory(String id) => _api.delete('/contacts/categories/$id');

  // ─── Agents ─────────────────────────────────────────────────────────────────

  Future<List<AgentRecord>> agents() async => listFrom(
    await _api.get('/agents', query: {'page': 1, 'limit': 1000}),
    const ['agents', 'data'],
  ).map(AgentRecord.new).toList();

  /// GET /agents?search=…&page=1&limit=1000 — Agent Management's server-side
  /// search (agent ID, name, email, phone, company, district).
  Future<List<AgentRecord>> searchAgents(String search) async => listFrom(
    await _api.get('/agents', query: {'search': search, 'page': 1, 'limit': 1000}),
    const ['agents', 'data'],
  ).map(AgentRecord.new).toList();

  Future<AgentRecord> agent(String id) async =>
      AgentRecord(objectFrom(await _api.get('/agents/$id'), const ['agent', 'data']));

  Future<String> nextAgentId() async =>
      str(asJson(await _api.get('/agents/next-id')), const ['agentId', 'data.agentId']);

  Future<void> createAgent(Json body) => _api.post('/agents', body: body);
  Future<void> updateAgent(String id, Json body) => _api.put('/agents/$id', body: body);
  Future<void> deleteAgent(String id) => _api.delete('/agents/$id');
  Future<String> toggleAgentStatus(String id) async =>
      str(asJson(await _api.patch('/agents/$id/status')), const ['message'], 'Agent status updated.');

  Future<List<Json>> agentTypes() async => listFrom(await _api.get('/agents/types'), const ['types', 'data']);
  Future<void> addAgentType(String name) => _api.post('/agents/types', body: {'name': name});
  Future<void> deleteAgentType(String id) => _api.delete('/agents/types/$id');

  Future<List<Json>> agentLeads(String id) async =>
      listFrom(await _api.get('/agents/$id/leads'), const ['leads', 'data']);
  Future<List<Json>> agentCustomers(String id) async =>
      listFrom(await _api.get('/agents/$id/customers'), const ['customers', 'data']);
  Future<List<Json>> assignableLeads() async =>
      listFrom(await _api.get('/agents/assignable-leads'), const ['leads', 'data']);
  Future<List<Json>> assignableCustomers() async =>
      listFrom(await _api.get('/agents/assignable-customers'), const ['customers', 'data']);
  Future<void> assignLeadToAgent(String id, String leadId) =>
      _api.post('/agents/$id/assign-lead', body: {'leadId': leadId});
  Future<void> assignCustomerToAgent(String id, String customerId) =>
      _api.post('/agents/$id/assign-customer', body: {'customerId': customerId});

  // ─── Deleted History (recycle bin) ──────────────────────────────────────────

  /// GET /deleted-records?module=crm-sales&entityType=customer|rfq|company|contact|agent
  /// ([module] is e.g. order-management for orders / dispatches, or
  /// vendor-management for vendors).
  Future<List<Json>> deletedRecords(String entityType, {String module = 'crm-sales'}) async => listFrom(
    await _api.get('/deleted-records', query: {'module': module, 'entityType': entityType}),
    const ['records', 'data'],
  );

  Future<String> restoreDeletedRecord(String id) async =>
      str(asJson(await _api.post('/deleted-records/$id/restore')), const ['message'], 'Record restored.');

  Future<String> purgeDeletedRecord(String id) async => str(
    asJson(await _api.delete('/deleted-records/$id')),
    const ['message'],
    'Record permanently deleted.',
  );

  /// GET /rfqs/credit-transactions → `{count, summary, customers, transactions}`;
  /// the web sends `customerId` (one customer picked) and `search`.
  Future<Json> creditTransactions({String? customerId, String? search}) async => asJson(
    await _api.get(
      '/rfqs/credit-transactions',
      query: {
        if (customerId != null && customerId.isNotEmpty) 'customerId': customerId,
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      },
    ),
  );

  /// POST /rfqs/notify-superadmin-credit (Credit ledger → "Notify SuperAdmin").
  Future<String> notifySuperAdminCredit(Json body) async => str(
    asJson(await _api.post('/rfqs/notify-superadmin-credit', body: body)),
    const ['message'],
    'Notification sent to SuperAdmin.',
  );

  // ─── Helpers ────────────────────────────────────────────────────────────────

  /// Reads a picked image as a `data:` URL (RFQ payment proof, ≤5 MB).
  static Future<String> dataUrl(PickedUpload file) async {
    final bytes = await file.file.readAsBytes();
    return 'data:${mimeTypeFor(file.extension)};base64,${base64Encode(bytes)}';
  }
}
