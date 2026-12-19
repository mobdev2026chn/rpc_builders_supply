import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/json.dart';
import '../../../core/utils/uploads.dart';
import '../../../data/models/order.dart';
import '../../../state/auth_controller.dart';
import '../../../widgets/common.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'dispatch_form.dart';
import 'dispatch_logic.dart' show orStr;
import 'order_models.dart';
import 'order_widgets.dart';
import 'orders_list_logic.dart';
import 'orders_repository.dart';

// Order status workflow of the live Order Management list (web D$e `at`):
// forward-only, one step at a time, Dispatched opens the dispatch form,
// Delivered asks for the proof of delivery, Cancelled asks for a reason.

/// The viewer of the order list built from the signed-in user.
OrdersListViewer ordersListViewer(BuildContext context) {
  final user = context.read<AuthController>().user;
  return OrdersListViewer(user: user?.raw ?? const {}, isSuperAdmin: staffPermissions(context, listen: false).isSuperAdmin);
}

/// Statuses the row select offers for [order] (current status first); empty
/// or a single entry means the status shows as a plain tag.
List<String> nextStatusOptions(Order order, OrdersListViewer viewer) => viewer.statusOptions(str(order.raw, const ['status']));

/// Runs the move of [order] to [target]. Returns true when the order changed.
Future<bool> changeOrderStatus(BuildContext context, Order order, String target, OrdersListViewer viewer) async {
  final repo = OrdersRepository.of(context);
  final row = ListOrder(order);
  final warning = statusMoveWarning(row, target, isAdmin: viewer.isAdmin);
  if (warning != null) {
    if (warning.isNotEmpty) showSnack(context, warning);
    return false;
  }
  final s = webOrderStatus(target);
  final ordNo = row.toastNumber;
  if (s == 'cancelled') return cancelOrderFlow(context, order, viewer);

  if (s == 'dispatched') {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => DispatchFormScreen(
          title: 'Dispatch $ordNo',
          orders: [order],
          strict: false,
          onSubmit: (v) async {
            await repo.updateOrderStatus(order.id, v.orderStatusBody(userRole: viewer.roleKey));
            return 'Order $ordNo marked as Dispatched! Assigned vendor: "${v.vendorName}" (₹${v.charges}).';
          },
        ),
      ),
    );
    return done == true;
  }

  if (s == 'delivered') {
    if (!context.mounted) return false;
    final proof = await pickDeliveryProof(
      context,
      targetLabel: 'Delivered',
      orderNumber: orStr(order.raw, const ['orderNumber', 'soNumber']),
      customer: str(order.raw, const ['customer']),
      vendor: orStr(order.raw, const ['deliveryVendor', 'vendorName']).isEmpty
          ? '—'
          : orStr(order.raw, const ['deliveryVendor', 'vendorName']),
      existing: row.proofImage,
      orderPage: true,
    );
    if (proof == null || !context.mounted) return false;
    final done = await runAction(
      context,
      () => repo.updateOrderStatus(order.id, {'status': target, 'deliveryProofImage': proof, 'userRole': viewer.roleKey}),
      success: 'Delivery proof uploaded and order $ordNo updated to "$target"!',
    );
    // A delivered order must be rated before moving on (mandatory rating modal).
    if (done && context.mounted) await rateOrderVendor(context, order, mandatory: true);
    return done;
  }

  final message = switch (s) {
    'move to dispatch' => 'Order $ordNo moved to Dispatch Manager!',
    'confirmed' => 'Order $ordNo confirmed!',
    'out for delivery' => 'Order $ordNo is now Out for Delivery!',
    _ => 'Order status updated to "$target"',
  };
  return runAction(
    context,
    () => repo.updateOrderStatus(order.id, {'status': target, 'userRole': viewer.roleKey}),
    success: message,
  );
}

const cancelReasons = [
  'Sorry order is not available',
  'No Stock Available',
  'Delivery Location Unserviceable',
  'Material Price Discrepancy',
  'Customer Requested Cancellation',
];

/// Super-admin cancellation with a reason shown to the customer.
Future<bool> cancelOrderFlow(BuildContext context, Order order, OrdersListViewer viewer) async {
  if (!viewer.isAdmin) {
    showSnack(context, 'Access denied. Only Superadmin has permission to cancel orders.');
    return false;
  }
  var reason = cancelReasons.first;
  final c = context.panel;
  final picked = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text('Cancel Order (${orStr(order.raw, const ['orderNumber', 'soNumber'])})'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please specify the cancellation reason. This notification will be displayed directly to the customer on their My Orders page.',
                style: AppFonts.panel(size: 13, color: c.textSecondary),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: reason,
                onChanged: (v) => setLocal(() => reason = v ?? reason),
                child: Column(
                  children: [
                    for (final r in cancelReasons)
                      RadioListTile<String>(
                        value: r,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(r == cancelReasons.first ? '$r (Default Superadmin/Admin)' : r),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Back')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.danger),
            onPressed: () => Navigator.pop(ctx, reason),
            child: const Text('Confirm Cancellation'),
          ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return false;
  return runAction(
    context,
    () => OrdersRepository.of(context).cancelOrder(
      order.id,
      picked,
      cancelledBy: viewer.isAdmin
          ? 'Superadmin'
          : (viewer.isVendorPortal ? 'Vendor' : (orStr(viewer.user, const ['fullName']).isEmpty ? 'Admin' : orStr(viewer.user, const ['fullName']))),
    ),
    success: 'Order cancelled. Reason broadcasted to customer: "$picked"',
  );
}

/// Delete with the delivered-order guard (Orders.jsx handleDelete).
Future<bool> deleteOrderFlow(BuildContext context, Order order) async {
  if (order.status == OrderStatus.delivered) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('This order cannot be deleted'),
        content: Text(
          'Order "${order.displayNumber}" has already been delivered, so it cannot be deleted. '
          'If you really need to delete it, change the order status first and then delete.',
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
    return false;
  }
  final ok = await confirmAction(
    context,
    title: 'Delete Order',
    message: 'Are you sure you want to delete order "${order.displayNumber}" for ${order.customerLabel}?',
    confirmLabel: 'Delete Order',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  return runAction(
    context,
    () => OrdersRepository.of(context).deleteOrder(order.id),
    success: 'Order deleted. You can restore it from Deleted History.',
  );
}

/// Proof-of-delivery picker. Returns a `data:image/...;base64,` string, the
/// existing proof URL when kept, or null when cancelled.
Future<String?> pickDeliveryProof(
  BuildContext context, {
  required String targetLabel,
  required String orderNumber,
  required String customer,
  required String vendor,
  String existing = '',
  bool orderPage = false,
}) => showPanelSheet<String>(
  context,
  title: 'Upload Proof of Delivery (POD)',
  builder: (_) => _ProofSheet(
    targetLabel: targetLabel,
    orderNumber: orderNumber,
    customer: customer,
    vendor: vendor,
    existing: existing,
    orderPage: orderPage,
  ),
);

class _ProofSheet extends StatefulWidget {
  const _ProofSheet({
    required this.targetLabel,
    required this.orderNumber,
    required this.customer,
    required this.vendor,
    required this.existing,
    this.orderPage = false,
  });
  final String targetLabel;
  final String orderNumber;
  final String customer;
  final String vendor;
  final String existing;

  /// The Order Management wording of the modal (the Dispatch Manager has its own).
  final bool orderPage;

  @override
  State<_ProofSheet> createState() => _ProofSheetState();
}

class _ProofSheetState extends State<_ProofSheet> {
  late String _image = widget.existing;
  bool _reading = false;

  static const _mime = {'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};

  Future<void> _pick({required bool camera}) async {
    try {
      final files = await pickImages(camera: camera);
      if (files.isEmpty) return;
      final f = files.first;
      final mime = _mime[f.extension];
      if (mime == null) {
        if (mounted) showSnack(context, 'Please upload a valid JPEG, PNG, or WebP image file.');
        return;
      }
      setState(() => _reading = true);
      if (await f.length() >= 5 * 1024 * 1024) {
        if (mounted) showSnack(context, 'Image size must be smaller than 5MB.');
        return;
      }
      final bytes = await f.file.readAsBytes();
      if (mounted) setState(() => _image = 'data:$mime;base64,${base64Encode(bytes)}');
    } catch (e) {
      if (mounted) showSnack(context, 'Could not open the picker: $e');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NoticeBanner(
          color: c.info,
          icon: Icons.info_outline_rounded,
          title: 'Mandatory Delivery Proof',
          message:
              'Please upload proof of delivery photo/document (POD) to proceed with moving this '
              '${widget.orderPage ? 'order' : 'dispatch'} to "${widget.targetLabel}".',
        ),
        const SizedBox(height: 10),
        InfoRow(widget.orderPage ? 'Order Number' : 'Order / Dispatch', widget.orderNumber),
        InfoRow('Customer', widget.customer),
        InfoRow('Assigned Vendor', widget.vendor),
        const SizedBox(height: 6),
        Text(
          widget.orderPage ? 'Upload POD Photo / Document *' : 'Delivery Challan *',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 8),
        if (_image.isNotEmpty)
          Container(
            height: 200,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
            ),
            child: AppNetworkImage(_image, fit: BoxFit.contain),
          )
        else
          Container(
            height: 120,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.bgMuted,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.border),
            ),
            child: _reading
                ? const CircularProgressIndicator()
                : Text(
                    widget.orderPage
                        ? 'Click or drag delivery proof image here\nSupported formats: JPEG, PNG, WebP (Max size: 5MB)'
                        : 'JPEG, PNG or WebP up to 5MB.\nA clear signature or stamped receipt is recommended.',
                    textAlign: TextAlign.center,
                    style: AppFonts.panel(size: 12.5, color: c.textMuted),
                  ),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _reading ? null : () => _pick(camera: true),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Camera'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _reading ? null : () => _pick(camera: false),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(_image.isEmpty ? 'Gallery' : (widget.orderPage ? 'Remove / Change Image' : 'Change')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: c.success, minimumSize: const Size.fromHeight(46)),
          onPressed: _reading
              ? null
              : () {
                  if (_image.isEmpty) {
                    showSnack(context, 'Please select or upload a delivery proof image.');
                    return;
                  }
                  Navigator.pop(context, _image);
                },
          icon: const Icon(Icons.task_alt_rounded),
          label: Text('Submit & Mark as ${widget.targetLabel}'),
        ),
      ],
    );
  }
}

// ─── Vendor rating after delivery (OrderRatingModal) ─────────────────────────

const complaintTypes = [
  'Damaged Material',
  'Wrong / Short Quantity',
  'Late Delivery',
  'Poor Quality',
  'Driver / Vendor Behaviour',
  'Other',
];

/// Rates the delivery vendor of a delivered order (POST /vendors/:id/rate).
/// [mandatory] is the prompt right after a delivery: it opens only while the
/// order is still unrated and cannot be dismissed until the review is sent.
/// Returns true when a rating was submitted.
Future<bool> rateOrderVendor(BuildContext context, Order order, {bool mandatory = false}) async {
  final repo = OrdersRepository.of(context);
  List<VendorOption> vendors;
  try {
    vendors = await repo.vendorsForSelection();
  } catch (e) {
    if (context.mounted && !mandatory) showErrorSnack(context, e);
    return false;
  }
  final candidates = <VendorOption>[];
  final byId = order.vendorId.isEmpty ? null : vendors.where((v) => v.id == order.vendorId).firstOrNull;
  final byName = order.vendorName.isEmpty
      ? null
      : vendors.where((v) => v.name.toLowerCase() == order.vendorName.toLowerCase()).firstOrNull;
  final delivery = byId ?? byName;
  if (delivery != null) {
    candidates.add(delivery);
  } else {
    for (final item in order.items) {
      final id = str(item.raw, const ['vendorId']);
      final name = item.vendorName.toLowerCase();
      final v = vendors
          .where((v) => (id.isNotEmpty && v.id == id) || (name.isNotEmpty && v.name.toLowerCase() == name))
          .firstOrNull;
      if (v != null && !candidates.contains(v)) candidates.add(v);
    }
  }
  if (!context.mounted) return false;
  if (mandatory) {
    // Already rated by staff (any vendor) → nothing to ask; without a linked
    // vendor the delivery stands and there is nothing to rate.
    if (candidates.isEmpty || VendorOption.staffRatingsByOrder(vendors).containsKey(order.reviewKey)) return false;
  } else {
    if (candidates.isEmpty) {
      showSnack(context, 'No registered vendor is linked to this order, so it cannot be rated.');
      return false;
    }
    final already = candidates.first.staffRatingFor(order.reviewKey);
    if (already != null && candidates.length == 1) {
      showSnack(context, 'Vendor already rated (${already.toStringAsFixed(0)}★) for this order.');
      return false;
    }
  }
  final c = context.panel;
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: !mandatory,
    isDismissible: !mandatory,
    enableDrag: !mandatory,
    backgroundColor: c.bgCard,
    builder: (ctx) => PopScope(
      canPop: !mandatory,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(18, mandatory ? 20 : 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Order Rating & Review',
                style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary),
              ),
              const SizedBox(height: 14),
              _RateVendorSheet(order: order, vendors: candidates, repo: repo, mandatory: mandatory),
            ],
          ),
        ),
      ),
    ),
  );
  return done == true;
}

class _RateVendorSheet extends StatefulWidget {
  const _RateVendorSheet({required this.order, required this.vendors, required this.repo, this.mandatory = false});
  final Order order;
  final List<VendorOption> vendors;
  final OrdersRepository repo;
  final bool mandatory;

  @override
  State<_RateVendorSheet> createState() => _RateVendorSheetState();
}

class _RateVendorSheetState extends State<_RateVendorSheet> {
  final _form = GlobalKey<FormState>();
  final _comment = TextEditingController();
  final _complaintText = TextEditingController();
  late VendorOption _vendor = widget.vendors.first;
  int _overall = 5;
  int _quality = 5;
  int _punctuality = 5;
  int _communication = 5;
  bool _complaint = false;
  String _complaintType = complaintTypes.first;
  bool _saving = false;

  static const _labels = {1: 'Poor', 2: 'Fair', 3: 'Good', 4: 'Very Good', 5: 'Excellent'};

  @override
  void dispose() {
    _comment.dispose();
    _complaintText.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final o = widget.order;
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => widget.repo.rateVendor(_vendor.id, {
        'ratingSource': 'rpc_employee',
        'rating': _overall,
        'overallExperience': _overall,
        'qualityOfMaterial': _quality,
        'onTimeDelivery': _punctuality,
        'deliveryService': _punctuality,
        'communication': _communication,
        'comment': _comment.text.trim(),
        'orderId': o.reviewKey,
        'customerName': o.customerLabel,
        'productDetails': o.items.isNotEmpty ? o.items.map((i) => i.name).join(', ') : o.product,
        'isComplaint': _complaint,
        'complaintType': _complaint ? _complaintType : '',
        'complaintText': _complaint ? _complaintText.text.trim() : '',
      }),
      success: _complaint
          ? 'Complaint registered against ${_vendor.name}.'
          : 'Rating saved for ${_vendor.name}.',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context, true);
  }

  Widget _stars(String label, int value, ValueChanged<int> onChanged) {
    final c = context.panel;
    return Row(
      children: [
        Expanded(
          child: Text(label, style: AppFonts.panel(size: 13, color: c.textSecondary)),
        ),
        for (var i = 1; i <= 5; i++)
          InkWell(
            onTap: () => onChanged(i),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                i <= value ? Icons.star_rounded : Icons.star_outline_rounded,
                color: const Color(0xFFF59E0B),
                size: 26,
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final o = widget.order;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Order ID: ${o.soNumber.isNotEmpty ? o.soNumber : o.displayNumber} · Vendor: ${_vendor.name}',
            style: AppFonts.panel(size: 12.5, color: c.textMuted),
          ),
          const SizedBox(height: 10),
          if (widget.mandatory) ...[
            NoticeBanner(
              color: c.info,
              icon: Icons.info_outline_rounded,
              title: 'This order was delivered — please submit the rating & review to continue.',
            ),
            const SizedBox(height: 10),
          ],
          if (widget.vendors.length > 1) ...[
            PanelDropdown<VendorOption>(
              label: 'Vendor to rate',
              value: _vendor,
              items: widget.vendors,
              itemLabel: (v) => v.name,
              onChanged: (v) => setState(() => _vendor = v ?? _vendor),
            ),
            const SizedBox(height: 10),
          ] else
            Text(
              _vendor.name,
              style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
            ),
          const SizedBox(height: 6),
          _stars('Overall (${_labels[_overall]})', _overall, (v) => setState(() => _overall = v)),
          _stars('Product Quality', _quality, (v) => setState(() => _quality = v)),
          _stars('Delivery Punctuality', _punctuality, (v) => setState(() => _punctuality = v)),
          _stars('Driver / Vendor Communication', _communication, (v) => setState(() => _communication = v)),
          const SizedBox(height: 10),
          PanelTextField(controller: _comment, label: 'Comment', maxLines: 3, maxLength: 1000),
          PanelSwitchTile(
            label: 'Register a Complaint against this order / vendor',
            value: _complaint,
            onChanged: (v) => setState(() => _complaint = v),
          ),
          if (_complaint) ...[
            PanelDropdown<String>(
              label: 'Complaint type',
              value: _complaintType,
              items: complaintTypes,
              onChanged: (v) => setState(() => _complaintType = v ?? _complaintType),
            ),
            const SizedBox(height: 10),
            PanelTextField(
              controller: _complaintText,
              label: 'Complaint details',
              maxLines: 3,
              required: true,
              validator: (v) => v.isEmpty ? 'Please describe the complaint.' : null,
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.action, minimumSize: const Size.fromHeight(46)),
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Text(_complaint ? 'Submit Review & Complaint' : 'Submit Review'),
          ),
          if (!widget.mandatory)
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context, false),
              child: const Text('Skip for now'),
            ),
        ],
      ),
    );
  }
}
