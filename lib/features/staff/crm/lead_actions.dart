import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/json.dart';
import '../../../data/models/app_user.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../permissions.dart';
import '../staff_nav.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'crm_core_models.dart';
import 'crm_core_repository.dart';

/// Lead permissions exactly as Leads.jsx / LeadDetail.jsx compute them.
class LeadPerms {
  LeadPerms(this.p, this.scope);
  final Permissions p;
  final CrmUserScope scope;

  static LeadPerms of(BuildContext context, {bool listen = true}) {
    final p = staffPermissions(context, listen: listen);
    final auth = listen ? context.watch<AuthController>() : context.read<AuthController>();
    return LeadPerms(
      p,
      CrmUserScope(auth.user ?? AppUser.signedOut(SessionType.staff), isSuperAdmin: p.isSuperAdmin),
    );
  }

  static const _m = ModuleKeys.crm;

  bool get canCreate => p.canCreate(_m, 'leads') || p.canCreate(_m, 'leads', 'leads-create-edit');
  bool get canUpdate => p.canUpdate(_m, 'leads') || p.canUpdate(_m, 'leads', 'leads-create-edit');
  bool get canDelete => p.canDelete(_m, 'leads');
  bool get canViewCustomers => p.hasAccess(_m, 'customers');

  /// LeadDetail.jsx: agents never convert; otherwise lead update or customer create.
  bool get canConvert => !scope.isAgentLogin && (p.canUpdate(_m, 'leads') || p.canCreate(_m, 'customers'));

  /// The Sales Ranking tab is hidden for agent logins (Leads.jsx `isAgentUser`).
  bool get canSeePerformance => !scope.isAgentScoped;

  /// Leads.jsx list (row menu / card): agents never convert; otherwise
  /// customer create (page or submodule).
  bool get canConvertFromList =>
      !scope.isAgentScoped &&
      (p.isSuperAdmin || p.canCreate(_m, 'customers') || p.canCreate(_m, 'customers', 'customers-create-edit'));

  /// Converting is blocked for inactive, unassigned (unless referral / agent)
  /// or already converted leads — the reason as the web row menu labels it,
  /// null when the lead can be converted.
  static String? convertBlockLabel(CrmLead lead) {
    if (!lead.isActive) return 'Convert (Mark Active First)';
    final assigned =
        lead.assignedTo.trim().isNotEmpty || lead.isReferral || lead.agentDbId.isNotEmpty || lead.agentName.isNotEmpty;
    if (!assigned) return 'Convert to Customer (Assign Staff First)';
    if (lead.isConverted) return 'Already Converted';
    return null;
  }

  /// The convert button title of the card and kanban views (getConvertBlockReason).
  static String cardConvertTitle(CrmLead lead) {
    if (lead.isConverted) return 'Already converted';
    if (!lead.isActive) return 'Inactive lead — mark Active before converting';
    final assigned =
        lead.assignedTo.trim().isNotEmpty || lead.isReferral || lead.agentDbId.isNotEmpty || lead.agentName.isNotEmpty;
    if (!assigned) return 'Staff assignment required to convert into Customer';
    return 'Convert into Customer';
  }

  /// LeadDetail.jsx canCreateRfq: the Create RFQ route's permission.
  bool get canCreateRfq => p.canCreate(_m, 'customer-rfq', 'rfq-create') || p.canCreate(_m, 'customer-rfq');

  /// hasLeadImport / hasLeadExport of Leads.jsx (import = create).
  bool get canImport =>
      p.canCreate(_m, 'leads') ||
      p.canCreate(_m, 'leads', 'leads-list') ||
      p.canCreate(_m, 'leads', 'leads-create-edit');
  bool get canExport =>
      p.hasPermission(_m, submodule: 'leads', action: 'export') ||
      p.hasPermission(_m, submodule: 'leads', page: 'leads-list', action: 'export');

  /// Tasks and notes: the lead must be assigned and the user must be the
  /// assignee or an administrator (canManageFollowupsNotes on the web).
  bool canManage(CrmLead lead) =>
      lead.isAssigned && (scope.isSuperAdmin || scope.isMe(lead.assignedTo)) && canUpdate;
}

/// Reactivates an inactive lead (PATCH /leads/:id/status). The row menu asks
/// first ("Mark Lead Active"); the list's status tags reactivate directly
/// ([confirm] false). [activeMessage] replaces the notice shown for a lead
/// that is already active.
Future<bool> markLeadActive(BuildContext context, CrmLead lead, {bool confirm = true, String? activeMessage}) async {
  if (lead.isActive) {
    showSnack(
      context,
      activeMessage ??
          'Active leads cannot be manually deactivated. They become inactive automatically when there '
              'is no activity within the CRM lead inactivity days limit.',
    );
    return false;
  }
  if (confirm) {
    final yes = await confirmAction(
      context,
      title: 'Mark Lead Active',
      message: 'Reactivate "${lead.customerName}"?',
      confirmLabel: 'Mark Active',
    );
    if (!yes || !context.mounted) return false;
  }
  return runAction(
    context,
    () => CrmCoreRepository.of(context).markActive(lead.id),
    success: 'Lead "${lead.customerName}" marked as Active.',
  );
}

/// Confirms and deletes a lead (kept in Deleted History). [fromList] uses the
/// Lead Management wording (Leads.jsx handleDelete); [kanban] the kanban
/// card's bare "Delete Lead?" confirm.
Future<bool> deleteLeadFlow(BuildContext context, CrmLead lead, {bool fromList = false, bool kanban = false}) async {
  final yes = await confirmAction(
    context,
    title: kanban ? 'Delete Lead?' : 'Delete Lead',
    message: kanban
        ? ''
        : fromList
        ? 'Delete "${lead.customerName}"?'
        : 'Are you sure you want to delete lead "${lead.customerName}" (${lead.leadId})?',
    confirmLabel: fromList ? 'Delete' : 'Delete Lead',
    destructive: true,
  );
  if (!yes || !context.mounted) return false;
  return runAction(
    context,
    () => CrmCoreRepository.of(context).deleteLead(lead.id),
    success: fromList
        ? 'Lead "${lead.customerName}" deleted. You can restore it from Deleted History.'
        : 'Lead deleted. You can restore it from Deleted History.',
  );
}

/// The POST /customers body of the Lead Management list's convert action
/// (Leads.jsx handleConvertToCustomer) built from a [leadListRecord].
Json listConvertBody(Json e) {
  Object? or(List<Object?> values, [Object? fallback]) {
    for (final v in values) {
      if (v != null && v != false && v != '' && v != 0) return v;
    }
    return fallback;
  }

  final agent = e['agent'];
  final place = or([e['district'], e['city'], e['location']], '');
  final followups = e['followups'];
  return {
    'name': ?e['customerName'],
    'company': e['leadType'] == 'Company'
        ? e['customerName']
        : or([e['company'], e['leadProfession'], pick(e, 'indiamart.senderCompany')], ''),
    'mobile': or([e['mobile']], ''),
    'email': or([e['email']], ''),
    'location': place,
    'district': place,
    'city': or([e['city'], e['district'], e['location']], ''),
    'state': or([e['state']], 'Tamil Nadu'),
    'country': or([e['country']], 'India'),
    'pincode': or([e['pincode']], ''),
    'address': or([e['address'], e['location']], ''),
    'gst': or([e['gst']], ''),
    'previousOrders': 0,
    'outstanding': 0,
    'paymentHistory': 'Regular',
    'quotations': 1,
    'enquiries': 1,
    'leadId': ?or([e['leadId'], e['id']]),
    'user': ?or([e['user']]),
    'assignedTo': or([e['assignedTo']], ''),
    'assignedToUser': ?or([e['assignedToUser']]),
    'agent': ?(agent is Map ? or([agent['_id'], agent['id']]) : or([agent])),
    'agentName': ?or([e['agentName'], agent is Map ? agent['agentName'] : '']),
    'source': ?or([e['source']]),
    'followUpDate': or([e['followUpDate']], ''),
    'followups': followups is List ? followups : const [],
    'requirement': or([e['requirement']], ''),
  };
}

/// Converts a lead into a customer the way the web does it: POST /customers
/// with the lead's data, then DELETE /leads/:id?converted=true (not kept in
/// Deleted History). Returns the new customer id ('' if unknown), or null
/// when blocked / cancelled / failed. [fromList] is the Lead Management
/// list's action (Leads.jsx): its wording and [listConvertBody] for a
/// [leadListRecord] lead.
Future<String?> convertLeadFlow(
  BuildContext context,
  CrmLead lead, {
  required String performedBy,
  bool fromList = false,
}) async {
  if (!lead.isActive) {
    showSnack(
      context,
      'Lead "${lead.customerName}" is inactive. Please mark it Active before converting into a customer.',
    );
    return null;
  }
  final referralOrAgent = fromList
      ? lead.isReferral || lead.agentDbId.isNotEmpty || lead.agentName.isNotEmpty
      : lead.isReferral || lead.isAgentLead;
  if (!referralOrAgent && lead.assignedTo.isEmpty) {
    showSnack(
      context,
      fromList
          ? 'Please assign a staff member to "${lead.customerName}" before converting into a customer.'
          : 'Please assign a staff member to "${lead.customerName}" before converting to a customer.',
    );
    return null;
  }
  if (lead.isConverted) {
    showSnack(
      context,
      fromList
          ? 'Lead "${lead.customerName}" has already been converted!'
          : 'Lead "${lead.customerName}" has already been converted to a customer!',
    );
    return null;
  }
  final yes = await confirmAction(
    context,
    title: 'Convert Lead to Customer',
    message: fromList
        ? 'Convert "${lead.customerName}" into a Customer?'
        : 'Convert lead "${lead.customerName}" into a registered Customer? The lead will be moved to Customers.',
    confirmLabel: 'Convert',
  );
  if (!yes || !context.mounted) return null;

  final repo = CrmCoreRepository.of(context);
  if (fromList) {
    try {
      final customer = await repo.createCustomer(listConvertBody(lead.raw));
      try {
        await repo.deleteLead(lead.id, converted: true);
      } catch (_) {
        // The web ignores failures of this clean-up call.
      }
      if (context.mounted) {
        showSnack(context, 'Lead "${lead.customerName}" converted to Customer successfully!');
      }
      return str(customer, const ['_id', 'id']);
    } catch (e) {
      if (context.mounted) showErrorSnack(context, e);
      return null;
    }
  }
  final raw = lead.raw;
  final digits = lead.mobile.replaceAll(RegExp(r'\D'), '');
  final mobile = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
  final district = str(raw, const ['district', 'location']);
  final rawAddress = str(raw, const ['address', 'deliveryAddress']);
  final user = raw['user'];
  final body = <String, dynamic>{
    'name': lead.customerName,
    'dob': lead.dob,
    'company': str(raw, const ['leadType']) == 'Company'
        ? lead.customerName
        : str(raw, const ['company', 'leadProfession', 'indiamart.senderCompany']),
    'mobile': mobile,
    'email': lead.email,
    'location': district,
    'district': district,
    'state': str(raw, const ['state'], 'Tamil Nadu'),
    'country': str(raw, const ['country'], 'India'),
    'pincode': lead.pincode,
    'address': rawAddress.isNotEmpty ? rawAddress : district,
    'gst': str(raw, const ['gst']),
    'previousOrders': 0,
    'outstanding': 0,
    'paymentHistory': 'Regular',
    'quotations': 1,
    'enquiries': 1,
    'leadId': lead.leadId == '—' ? lead.id : lead.leadId,
    if (user is String && user.isNotEmpty) 'user': user,
    'assignedTo': lead.assignedTo,
    'assignedToUser': ?(lead.assignedToUserId.isEmpty ? null : lead.assignedToUserId),
    'agent': ?(lead.agentDbId.isEmpty ? null : lead.agentDbId),
    'agentName': lead.agentName,
    'source': lead.isAgentLead ? 'agent' : lead.sourceKey,
    'assignedBy': lead.assignedBy.isNotEmpty ? lead.assignedBy : performedBy,
    'assignedAt': (lead.assignedAt ?? DateTime.now()).toUtc().toIso8601String(),
    'followUpDate': str(raw, const ['followUpDate']),
    'followups': raw['followups'] is List ? raw['followups'] : const [],
    'requirement': str(raw, const ['requirement']),
  };
  try {
    final customer = await repo.createCustomer(body);
    try {
      await repo.deleteLead(lead.id, converted: true);
    } catch (_) {
      // The web ignores failures of this clean-up call.
    }
    if (context.mounted) {
      showSnack(context, 'Lead "${lead.customerName}" converted to Customer successfully!');
    }
    return str(customer, const ['_id', 'id']);
  } catch (e) {
    if (context.mounted) showErrorSnack(context, e);
    return null;
  }
}
