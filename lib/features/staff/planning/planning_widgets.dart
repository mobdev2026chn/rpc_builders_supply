import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common.dart';
import '../reports/ops_kit.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'planning_models.dart';
import 'planning_repository.dart';

// ─── antd tag colours ────────────────────────────────────────────────────────

/// antd preset colour names (or a `#rrggbb` hex) → colour.
Color antdColor(PanelColors c, String name) {
  if (name.startsWith('#')) return parseHexColor(name) ?? c.textMuted;
  return switch (name) {
    'cyan' => const Color(0xFF13C2C2),
    'blue' || 'processing' => const Color(0xFF1677FF),
    'geekblue' => const Color(0xFF2F54EB),
    'purple' => const Color(0xFF722ED1),
    'orange' => const Color(0xFFFA8C16),
    'volcano' => const Color(0xFFFA541C),
    'green' || 'success' => const Color(0xFF52C41A),
    'red' => const Color(0xFFF5222D),
    'error' => const Color(0xFFFF4D4F),
    'warning' => const Color(0xFFFAAD14),
    _ => c.textMuted,
  };
}

/// A web `<Tag>`: label + antd colour.
class PlanningTag extends StatelessWidget {
  const PlanningTag(this.tag, {super.key});
  const PlanningTag.of(String label, String color, {super.key}) : tag = (label, color);
  final (String, String) tag;

  @override
  Widget build(BuildContext context) => Pill(tag.$1, color: antdColor(context.panel, tag.$2), dense: true);
}

/// `DD MMM, hh:mm A` (kanban / table next follow-up).
String shortDateTime(DateTime d) => DateFormat('dd MMM, hh:mm a').format(d);

/// ₹ + `toLocaleString()` (en-IN grouping).
String rupees(num v) => '₹${Fmt.number(v)}';

// ─── Layout pieces ───────────────────────────────────────────────────────────

/// Page title + description block (the web page header).
class PlanningHeader extends StatelessWidget {
  const PlanningHeader(this.title, this.description, {super.key});
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppFonts.panel(size: 18, weight: FontWeight.w800, color: c.textPrimary)),
        const SizedBox(height: 4),
        Text(description, style: AppFonts.panel(size: 12.5, color: c.textMuted, height: 1.4)),
      ],
    );
  }
}

/// antd `<Statistic>` card: title, value (+ suffix) and an optional footer.
class PlanningStatCard extends StatelessWidget {
  const PlanningStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.suffix = '',
    this.valueColor,
    this.footer,
    this.onTap,
  });

  final String title;
  final String value;
  final String suffix;
  final IconData icon;
  final Color color;
  final Color? valueColor;
  final Widget? footer;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, maxLines: 2, style: AppFonts.panel(size: 12, color: c.textMuted)),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Text(
                value,
                style: AppFonts.panel(size: 20, weight: FontWeight.w800, color: valueColor ?? c.textPrimary),
              ),
              if (suffix.isNotEmpty) ...[
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    suffix,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 12, color: c.textMuted),
                  ),
                ),
              ],
            ],
          ),
          if (footer != null) ...[const SizedBox(height: 6), footer!],
        ],
      ),
    );
  }
}

/// Two-column grid of [PlanningStatCard]s.
class PlanningStatGrid extends StatelessWidget {
  const PlanningStatGrid({super.key, required this.cards});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < cards.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[i]),
                  const SizedBox(width: 8),
                  Expanded(child: i + 1 < cards.length ? cards[i + 1] : const SizedBox()),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A web `<Select>` filter as a chip that opens a menu of options.
class PlanningSelect extends StatelessWidget {
  const PlanningSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  /// Selected option value.
  final String value;

  /// (value, label) pairs in the web's order.
  final List<(String, String)> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final label = options.firstWhere((o) => o.$1 == value, orElse: () => (value, value)).$2;
    return PopupMenuButton<String>(
      initialValue: value,
      onSelected: onChanged,
      itemBuilder: (_) => [for (final o in options) PopupMenuItem(value: o.$1, child: Text(o.$2))],
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
        decoration: BoxDecoration(
          color: c.bgCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.textSecondary),
              ),
            ),
            Icon(Icons.arrow_drop_down_rounded, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Horizontal strip of [PlanningSelect]s followed by the web's "Reset" button.
class PlanningFilterRow extends StatelessWidget {
  const PlanningFilterRow({super.key, required this.selects, required this.onReset});
  final List<Widget> selects;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        children: [
          for (final s in selects) Padding(padding: const EdgeInsets.only(right: 6), child: s),
          TextButton(onPressed: onReset, child: const Text('Reset')),
        ],
      ),
    );
  }
}

/// Small avatar (assigned worker).
class PlanningAvatar extends StatelessWidget {
  const PlanningAvatar(this.image, {super.key, this.size = 26});
  final String image;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(shape: BoxShape.circle, color: c.bgMuted),
      child: image.isNotEmpty
          ? AppNetworkImage(image, placeholderIcon: Icons.person_outline_rounded)
          : Icon(Icons.person_outline_rounded, size: size * 0.6, color: c.textMuted),
    );
  }
}

/// Small text button used for the per-row web actions.
class PlanningActionButton extends StatelessWidget {
  const PlanningActionButton(this.label, this.icon, this.onPressed, {super.key, this.color, this.filled = false});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      visualDensity: VisualDensity.compact,
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
      backgroundColor: filled && color != null ? WidgetStatePropertyAll(color) : null,
      foregroundColor: !filled && color != null ? WidgetStatePropertyAll(color) : null,
    );
    return filled
        ? FilledButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 16), label: Text(label))
        : OutlinedButton.icon(style: style, onPressed: onPressed, icon: Icon(icon, size: 16), label: Text(label));
  }
}

/// pdf → red, image → green, other → blue (the web file avatar).
Widget planningFileIcon(String fileType) {
  if (fileType.contains('pdf')) return const Icon(Icons.picture_as_pdf_outlined, color: Color(0xFFFF4D4F));
  if (fileType.contains('image')) return const Icon(Icons.image_outlined, color: Color(0xFF52C41A));
  return const Icon(Icons.insert_drive_file_outlined, color: Color(0xFF1890FF));
}

/// antd `<List>` of files with the web's two link actions (e.g. View / Download).
class PlanningFileList extends StatelessWidget {
  const PlanningFileList({
    super.key,
    required this.files,
    this.empty = '',
    this.description,
    this.openLabel = 'View',
  });
  final List<PlanningFile> files;
  final String empty;
  final Widget? Function(PlanningFile f)? description;
  final String openLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    if (files.isEmpty) {
      return empty.isEmpty ? const SizedBox.shrink() : InlineEmptyText(empty);
    }
    return Column(
      children: [
        for (final (i, f) in files.indexed) ...[
          if (i > 0) Divider(height: 1, color: c.borderSubtle),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(padding: const EdgeInsets.only(top: 2), child: planningFileIcon(f.fileType)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.name,
                        style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      ?description?.call(f),
                      Wrap(
                        spacing: 4,
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                            onPressed: () => openFileUrl(context, f.fileUrl),
                            icon: const Icon(Icons.visibility_outlined, size: 16),
                            label: Text(openLabel),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                            onPressed: () => openFileUrl(context, f.fileUrl),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text('Download'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Reference-document description: category tag (|| 'Reference') + size in MB.
Widget referenceDocDescription(BuildContext context, PlanningFile f) => Wrap(
  spacing: 8,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: [
    PlanningTag.of(f.category.isEmpty ? 'Reference' : f.category, 'cyan'),
    if (planningFileMb(f.size).isNotEmpty)
      Text(planningFileMb(f.size), style: AppFonts.panel(size: 12, color: context.panel.textMuted)),
  ],
);

/// Faint centred text for an empty list.
class InlineEmptyText extends StatelessWidget {
  const InlineEmptyText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Center(
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: AppFonts.panel(size: 13, color: context.panel.textMuted),
      ),
    ),
  );
}

// ─── Form fields with the web's validation messages ──────────────────────────

/// Untitled card grouping form fields (the web modal's divider-separated rows).
class PlanningFormGroup extends StatelessWidget {
  const PlanningFormGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PanelCard(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
      ],
    ),
  );
}

/// Date (and time) picker field; [requiredMessage] makes it required.
class PlanningDateField extends StatelessWidget {
  const PlanningDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.withTime = false,
    this.requiredMessage,
    this.hint,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool withTime;
  final String? requiredMessage;
  final String? hint;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: value ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 10),
    );
    if (date == null || !context.mounted) return;
    final base = value ?? now;
    if (!withTime) {
      // antd keeps the time of day of the previous value.
      return onChanged(DateTime(date.year, date.month, date.day, base.hour, base.minute, base.second));
    }
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    final t = time ?? TimeOfDay.fromDateTime(base);
    onChanged(DateTime(date.year, date.month, date.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final v = value;
    final text = v == null ? '' : DateFormat(withTime ? 'dd MMM yyyy, hh:mm a' : 'dd MMM yyyy').format(v);
    final required = requiredMessage != null;
    return FormField<DateTime>(
      key: ValueKey('$label-$text'),
      initialValue: v,
      validator: (_) => required && value == null ? requiredMessage : null,
      builder: (state) => InkWell(
        onTap: () => _pick(context),
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            hintText: hint,
            prefixIcon: const Icon(Icons.event_outlined, size: 20),
            errorText: state.errorText,
            suffixIcon: v != null && !required
                ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null))
                : null,
          ),
          child: Text(text, style: AppFonts.panel(size: 14.5, color: context.panel.textPrimary)),
        ),
      ),
    );
  }
}

// ─── Lead row (kanban card / table row) ──────────────────────────────────────

/// One planning lead: the kanban card (H3e) or the table row (U3e) fields and
/// actions.
class PlanningLeadTile extends StatelessWidget {
  const PlanningLeadTile({
    super.key,
    required this.lead,
    required this.kanban,
    required this.onFollowUp,
    required this.onConvert,
    required this.onEdit,
    required this.onDelete,
    this.onStatusChange,
  });

  final PlanningLead lead;
  final bool kanban;
  final VoidCallback onFollowUp;
  final VoidCallback onConvert;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final ValueChanged<String>? onStatusChange;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final l = lead;
    final next = l.nextFollowUp;
    final nextPast = next != null && next.isBefore(DateTime.now());
    final services = l.servicesRequired;
    final muted = AppFonts.panel(size: 12.5, color: c.textSecondary);
    final scope = '${kanban && l.buildingType.isEmpty ? 'Residential' : l.buildingType} '
        '${l.plotArea.isNotEmpty ? '• (${l.plotArea})' : ''}';
    return PanelCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.leadNumber,
                  style: AppFonts.panel(size: 12.5, weight: FontWeight.w700, color: const Color(0xFF1890FF)),
                ),
              ),
              Flexible(child: PlanningTag(kanban ? priorityTag(l.priority) : leadStatusTag(l.status))),
            ],
          ),
          const SizedBox(height: 4),
          Text(l.clientName, style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary)),
          const SizedBox(height: 4),
          if (kanban) ...[
            MetaLineIcon(Icons.call_outlined, l.phone, color: const Color(0xFF16A34A)),
            if (l.location.isNotEmpty) MetaLineIcon(Icons.place_outlined, l.location, color: const Color(0xFFEA580C)),
          ] else ...[
            Text('📞 ${l.phone}${l.email.isNotEmpty ? ' • ✉️ ${l.email}' : ''}', style: muted),
            if (l.location.isNotEmpty) Text('📍 ${l.location}', style: muted),
          ],
          const SizedBox(height: 6),
          Container(
            padding: kanban ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4) : EdgeInsets.zero,
            decoration: kanban ? BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(6)) : null,
            child: Text(
              scope.trim(),
              style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textSecondary),
            ),
          ),
          if (services.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final s in kanban ? services.take(2) : services) PlanningTag.of(s, 'blue'),
                if (kanban && services.length > 2) PlanningTag.of('+${services.length - 2}', 'default'),
              ],
            ),
          ],
          if (!kanban && l.attachments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '📎 ${l.attachments.length} reference file(s)',
                style: AppFonts.panel(size: 11.5, color: const Color(0xFF1890FF)),
              ),
            ),
          if (kanban && l.estimatedBudget > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Est. Budget: ${rupees(l.estimatedBudget)}',
                style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: const Color(0xFF16A34A)),
              ),
            ),
          if (!kanban) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                PlanningTag(priorityTag(l.priority)),
                Text(
                  l.estimatedBudget != 0 ? rupees(l.estimatedBudget) : 'Budget: N/A',
                  style: AppFonts.panel(size: 12, weight: FontWeight.w700, color: const Color(0xFF52C41A)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PlanningActionButton(
                'Log (${l.followUps.length})',
                Icons.call_outlined,
                onFollowUp,
                color: const Color(0xFF0284C7),
              ),
              if (next != null)
                Text(
                  '⏰ ${shortDateTime(next)}',
                  style: AppFonts.panel(
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: nextPast ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                  ),
                )
              else if (kanban && l.attachments.isNotEmpty)
                Text('📎 ${l.attachments.length} files', style: AppFonts.panel(size: 11.5, color: c.textMuted)),
            ],
          ),
          if (l.isConverted)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: PlanningTag.of('Project Assigned', 'purple'),
            ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              if (kanban && onStatusChange != null)
                PlanningSelect(
                  value: l.kanbanStatus,
                  options: [for (final s in planningLeadStatuses) (s.$1, s.$2)],
                  onChanged: onStatusChange!,
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!l.isConverted)
                    IconButton.filled(
                      tooltip: kanban ? 'Convert & Assign Job Work' : 'Convert Lead & Assign Job Work Order',
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF722ED1)),
                      onPressed: onConvert,
                      icon: const Icon(Icons.assignment_ind_outlined, size: 18),
                    ),
                  IconButton(
                    tooltip: 'Edit Lead',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: onDelete,
                    icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.danger),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Icon + text line.
class MetaLineIcon extends StatelessWidget {
  const MetaLineIcon(this.icon, this.text, {super.key, required this.color});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Row(
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 5),
        Expanded(
          child: Text(text, style: AppFonts.panel(size: 12.5, color: context.panel.textSecondary)),
        ),
      ],
    ),
  );
}

// ─── Lead actions shared by the overview and the leads page ──────────────────

/// Kanban status move (PUT /planning/leads/:id `{status}`).
Future<bool> movePlanningLead(BuildContext context, PlanningLead l, String status) async {
  if (status == l.kanbanStatus) return false;
  try {
    await PlanningRepository.of(context).updateLead(l.id, {'status': status});
    if (context.mounted) showSnack(context, 'Lead moved to "$status"');
    return true;
  } catch (e) {
    if (context.mounted) {
      showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to update lead status');
    }
    return false;
  }
}

/// Popconfirm "Delete Lead?" then DELETE /planning/leads/:id.
Future<bool> deletePlanningLead(BuildContext context, PlanningLead l, {required bool kanban}) async {
  final ok = await confirmAction(
    context,
    title: kanban ? 'Delete Lead?' : 'Delete this lead?',
    message: 'Are you sure you want to delete this planning lead?',
    confirmLabel: 'Yes',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    await PlanningRepository.of(context).deleteLead(l.id);
    if (context.mounted) showSnack(context, 'Lead removed successfully');
    return true;
  } catch (e) {
    if (context.mounted) {
      showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to delete lead');
    }
    return false;
  }
}

/// Opens the edit-lead form (the web's lead modal). Returns true when saved.
Future<bool> editPlanningLead(BuildContext context, PlanningLead l) async =>
    await context.push<bool>('/staff/planning/leads/${l.id}/edit', extra: l) == true;

/// Opens "Convert Lead to Work Order". Returns true when saved.
Future<bool> convertPlanningLead(BuildContext context, PlanningLead l) async =>
    await context.push<bool>('/staff/planning/work-orders/new', extra: l) == true;

// ─── Follow-up & Activity Log (C9) ───────────────────────────────────────────

/// Follow-up modal. Returns true when a follow-up was recorded.
Future<bool> logPlanningFollowUp(BuildContext context, PlanningLead lead) async {
  final saved = await showPanelSheet<bool>(
    context,
    title: 'Follow-up & Activity Log — ${lead.clientName.isEmpty ? 'Lead' : lead.clientName}',
    builder: (_) => _FollowUpForm(lead: lead),
  );
  return saved == true;
}

class _FollowUpForm extends StatefulWidget {
  const _FollowUpForm({required this.lead});
  final PlanningLead lead;

  @override
  State<_FollowUpForm> createState() => _FollowUpFormState();
}

class _FollowUpFormState extends State<_FollowUpForm> {
  final _formKey = GlobalKey<FormState>();
  final _notes = TextEditingController();
  DateTime? _when = DateTime.now();
  DateTime? _next;
  String _type = 'Phone Call';
  String _status = 'Completed';
  bool _saving = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await PlanningRepository.of(context).addFollowUp(widget.lead.id, {
        'followUpDate': (_when ?? DateTime.now()).toUtc().toIso8601String(),
        'followUpType': _type,
        'discussionNotes': _notes.text.trim(),
        'nextFollowUpDate': _next?.toUtc().toIso8601String(),
        'status': _status,
      });
      if (!mounted) return;
      showSnack(context, 'Follow-up logged successfully');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        showSnack(context, e is ApiException && e.message.isNotEmpty ? e.message : 'Failed to record follow-up');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final l = widget.lead;
    final history = l.followUps.reversed.toList();
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.successLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: c.success.withValues(alpha: 0.4)),
            ),
            child: Text.rich(
              TextSpan(
                style: AppFonts.panel(size: 13, color: c.textPrimary),
                children: [
                  const TextSpan(text: 'Client: ', style: TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: '${l.clientName} (${l.phone}) | '),
                  const TextSpan(text: 'Location: ', style: TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: l.location.isEmpty ? 'N/A' : l.location),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          PlanningDateField(
            label: 'Activity Date & Time',
            withTime: true,
            requiredMessage: 'Date is required',
            value: _when,
            onChanged: (d) => setState(() => _when = d),
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Interaction Medium',
            required: true,
            value: _type,
            items: followUpTypes,
            onChanged: (v) => setState(() => _type = v ?? _type),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _notes,
            label: 'Discussion & Client Feedback Notes',
            hint: 'Client requested 3D elevation samples, site visit scheduled for Saturday...',
            maxLines: 3,
            validator: (v) => v.trim().isEmpty ? 'Please enter notes about the interaction' : null,
          ),
          const SizedBox(height: 12),
          PlanningDateField(
            label: 'Schedule Next Follow-Up Date',
            hint: 'Set reminder date/time',
            withTime: true,
            value: _next,
            onChanged: (d) => setState(() => _next = d),
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Current Activity Status',
            value: _status,
            items: [for (final s in followUpStatuses) s.$1],
            itemLabel: (v) => followUpStatuses.firstWhere((s) => s.$1 == v).$2,
            onChanged: (v) => setState(() => _status = v ?? _status),
          ),
          if (history.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Past Interaction History (${history.length}):',
              style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: c.bgMuted, borderRadius: BorderRadius.circular(8)),
              child: Column(
                children: [
                  for (final f in history)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Icon(
                              Icons.circle_outlined,
                              size: 11,
                              color: f.status == 'Completed' ? const Color(0xFF52C41A) : const Color(0xFF1677FF),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        f.followUpType,
                                        style: AppFonts.panel(
                                          size: 13,
                                          weight: FontWeight.w700,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      Fmt.dateTime(f.followUpDate),
                                      style: AppFonts.panel(size: 11.5, color: c.textMuted),
                                    ),
                                  ],
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: Text(
                                    f.discussionNotes,
                                    style: AppFonts.panel(size: 13, color: c.textSecondary),
                                  ),
                                ),
                                if (f.nextFollowUpDate != null)
                                  PlanningTag.of('⏰ Next: ${Fmt.dateTime(f.nextFollowUpDate)}', 'orange'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Record Follow-Up'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
