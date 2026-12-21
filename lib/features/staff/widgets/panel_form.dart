import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/common.dart';
import 'staff_widgets.dart';
import '../../../widgets/web_dropdown.dart';

// Shared building blocks for the ERP create / edit screens, so every module's
// forms look and behave the same (labels, required marks, pickers, save bar).
// Inputs pick up the panel InputDecorationTheme (Outfit, rounded, filled).

/// Titled card that groups related fields or details.
class FormSection extends StatelessWidget {
  const FormSection({super.key, required this.title, required this.children, this.icon, this.trailing, this.spacing = 12});

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: c.action),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(title, style: AppFonts.panel(size: 14.5, weight: FontWeight.w700, color: c.textPrimary)),
              ),
              ?trailing,
            ],
          ),
          SizedBox(height: spacing),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) SizedBox(height: spacing),
            children[i],
          ],
        ],
      ),
    );
  }
}

String _labelText(String label, bool required) => required ? '$label *' : label;

/// Text input with a label, optional icon and a built-in "required" check.
class PanelTextField extends StatelessWidget {
  const PanelTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.icon,
    this.required = false,
    this.keyboardType,
    this.maxLines = 1,
    this.maxLength,
    this.validator,
    this.readOnly = false,
    this.onTap,
    this.onChanged,
    this.suffix,
    this.textInputAction,
    this.obscureText = false,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData? icon;
  final bool required;
  final TextInputType? keyboardType;
  final int maxLines;
  final int? maxLength;
  final String? Function(String value)? validator;
  final bool readOnly;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
      maxLines: obscureText ? 1 : maxLines,
      maxLength: maxLength,
      readOnly: readOnly,
      enabled: enabled,
      obscureText: obscureText,
      onTap: onTap,
      onChanged: onChanged,
      textInputAction: textInputAction ?? (maxLines > 1 ? TextInputAction.newline : TextInputAction.next),
      decoration: InputDecoration(
        labelText: _labelText(label, required),
        hintText: hint,
        counterText: maxLength == null ? null : '',
        alignLabelWithHint: maxLines > 1,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
        suffixIcon: suffix,
      ),
      validator: (v) {
        final value = (v ?? '').trim();
        if (required && value.isEmpty) return '$label is required';
        if (value.isEmpty) return null;
        return validator?.call(value);
      },
    );
  }
}

/// Common validators for [PanelTextField.validator].
class Validators {
  Validators._();

  static String? email(String v) =>
      RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v) ? null : 'Enter a valid email address';

  static String? mobile(String v) {
    final digits = v.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 10 && digits.length <= 12 ? null : 'Enter a valid 10-digit mobile number';
  }

  static String? number(String v) => num.tryParse(v.replaceAll(',', '')) == null ? 'Enter a number' : null;

  static String? positive(String v) {
    final n = num.tryParse(v.replaceAll(',', ''));
    return n == null || n < 0 ? 'Enter a valid amount' : null;
  }

  static String? pincode(String v) => RegExp(r'^\d{6}$').hasMatch(v) ? null : 'Enter a 6-digit pincode';

  static String? gst(String v) =>
      RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$').hasMatch(v.toUpperCase()) ? null : 'Enter a valid GSTIN';
}

/// Dropdown over [items], labelled with [itemLabel].
class PanelDropdown<T> extends StatelessWidget {
  const PanelDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.itemLabel,
    this.icon,
    this.required = false,
    this.hint,
    this.requiredMessage,
  });

  final String label;
  final T? value;
  final List<T> items;
  final String Function(T item)? itemLabel;
  final ValueChanged<T?>? onChanged;
  final IconData? icon;
  final bool required;
  final String? hint;

  /// The web rule's message (default "Please choose <label>").
  final String? requiredMessage;

  @override
  Widget build(BuildContext context) {
    final current = items.contains(value) ? value : null;
    return WebDropdownField<T>(
      initialValue: current,
      isExpanded: true,
      hint: hint == null ? null : Text(hint!),
      decoration: InputDecoration(
        labelText: _labelText(label, required),
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
      ),
      items: [
        for (final item in items)
          DropdownMenuItem<T>(
            value: item,
            child: Text(itemLabel?.call(item) ?? '$item', overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
      validator: (v) => required && v == null ? (requiredMessage ?? 'Please choose $label') : null,
    );
  }
}

/// Read-only field that opens a date (and optionally time) picker.
class PanelDateField extends StatelessWidget {
  const PanelDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.withTime = false,
    this.firstDate,
    this.lastDate,
    this.required = false,
    this.icon = Icons.event_outlined,
    this.clearable = true,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool withTime;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final bool required;
  final IconData icon;
  final bool clearable;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: value ?? now,
      firstDate: firstDate ?? DateTime(now.year - 10),
      lastDate: lastDate ?? DateTime(now.year + 10),
    );
    if (date == null || !context.mounted) return;
    if (!withTime) return onChanged(date);
    final time = await showTimePicker(
      context: context,
      initialTime: value == null ? TimeOfDay.now() : TimeOfDay.fromDateTime(value!),
    );
    final t = time ?? const TimeOfDay(hour: 10, minute: 0);
    onChanged(DateTime(date.year, date.month, date.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final text = value == null
        ? ''
        : DateFormat(withTime ? 'dd MMM yyyy, hh:mm a' : 'dd MMM yyyy').format(value!);
    return FormField<DateTime>(
      key: ValueKey('$label-$text'),
      initialValue: value,
      validator: (_) => required && value == null ? 'Please choose $label' : null,
      builder: (state) => InkWell(
        onTap: () => _pick(context),
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: _labelText(label, required),
            prefixIcon: Icon(icon, size: 20),
            errorText: state.errorText,
            suffixIcon: clearable && value != null
                ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => onChanged(null))
                : null,
          ),
          child: Text(text, style: AppFonts.panel(size: 14.5, color: context.panel.textPrimary)),
        ),
      ),
    );
  }
}

/// Labelled on/off switch row.
class PanelSwitchTile extends StatelessWidget {
  const PanelSwitchTile({super.key, required this.label, required this.value, required this.onChanged, this.subtitle});

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      dense: true,
      value: value,
      onChanged: onChanged,
      activeThumbColor: c.action,
      title: Text(label, style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary)),
      subtitle: subtitle == null ? null : Text(subtitle!, style: AppFonts.panel(size: 12, color: c.textMuted)),
    );
  }
}

/// Full-width primary button pinned to the bottom of a form screen
/// (use as `Scaffold.bottomNavigationBar`).
class SubmitBar extends StatelessWidget {
  const SubmitBar({super.key, required this.label, required this.onPressed, this.loading = false, this.icon, this.secondary});

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  /// Optional second button shown to the left (e.g. "Save draft").
  final Widget? secondary;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      decoration: BoxDecoration(color: c.bgCard, border: Border(top: BorderSide(color: c.borderSubtle))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                // The second button is as wide as its label needs (at least a
                // third of the bar, at most 55%), so "Live Preview" or "Import
                // Another File" stays on one line.
                if (secondary != null) ...[
                  ConstrainedBox(
                    constraints: BoxConstraints(minWidth: box.maxWidth * 0.3, maxWidth: box.maxWidth * 0.55),
                    child: IntrinsicWidth(child: secondary!),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    onPressed: loading ? null : onPressed,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.action,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: loading
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                        : Icon(icon ?? Icons.check_rounded, size: 20),
                    label: Text(label, style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks before a destructive or irreversible action. Returns true to proceed.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  bool destructive = false,
}) async {
  final c = context.panel;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title, style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: c.textPrimary)),
      content: Text(message, style: AppFonts.panel(size: 14, height: 1.45, color: c.textSecondary)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: destructive ? c.danger : c.action),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Asks for a short text (e.g. a rejection or cancellation reason).
/// Returns null when cancelled.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String label = 'Reason',
  String confirmLabel = 'Submit',
  bool required = true,
  String initial = '',
  int maxLines = 3,
}) async {
  final controller = TextEditingController(text: initial);
  final formKey = GlobalKey<FormState>();
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Form(
        key: formKey,
        child: PanelTextField(controller: controller, label: label, required: required, maxLines: maxLines),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (formKey.currentState!.validate()) Navigator.pop(ctx, controller.text.trim());
          },
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

/// Scrollable bottom sheet with a title, keyboard-safe padding and a drag handle.
Future<T?> showPanelSheet<T>(BuildContext context, {required String title, required Widget Function(BuildContext) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: context.panel.bgCard,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: AppFonts.panel(size: 18, weight: FontWeight.w700, color: ctx.panel.textPrimary)),
            const SizedBox(height: 14),
            builder(ctx),
          ],
        ),
      ),
    ),
  );
}

/// Runs a save / delete call, shows the error on failure and an optional
/// success message. Returns true on success.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (success != null && context.mounted) showSnack(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showErrorSnack(context, e);
    return false;
  }
}

/// Lets the user attach photos / documents, showing existing file URLs and
/// newly picked files with remove buttons.
class FilePickField extends StatelessWidget {
  const FilePickField({
    super.key,
    required this.label,
    required this.picked,
    required this.onPicked,
    this.existingUrls = const [],
    this.onRemoveExisting,
    this.imagesOnly = false,
    this.multiple = true,
    this.extensions,
  });

  final String label;
  final List<PickedUpload> picked;
  final ValueChanged<List<PickedUpload>> onPicked;
  final List<String> existingUrls;
  final ValueChanged<String>? onRemoveExisting;
  final bool imagesOnly;
  final bool multiple;
  final List<String>? extensions;

  Future<void> _add(BuildContext context, {bool camera = false, bool document = false}) async {
    try {
      final files = document
          ? await pickDocuments(multiple: multiple, extensions: extensions)
          : await pickImages(multiple: multiple && !camera, camera: camera);
      if (files.isEmpty) return;
      onPicked(multiple ? [...picked, ...files] : files.take(1).toList());
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not open the picker: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final canAdd = multiple || (picked.isEmpty && existingUrls.isEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary)),
        const SizedBox(height: 8),
        if (existingUrls.isNotEmpty || picked.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final url in existingUrls)
                _Thumb(
                  image: _looksLikeImage(url) ? AppNetworkImage(url, fit: BoxFit.cover) : null,
                  name: Uri.tryParse(url)?.pathSegments.lastOrNull ?? 'File',
                  onRemove: onRemoveExisting == null ? null : () => onRemoveExisting!(url),
                ),
              for (final f in picked)
                _Thumb(
                  name: f.name,
                  isNew: true,
                  onRemove: () => onPicked([...picked]..remove(f)),
                ),
            ],
          ),
        if (canAdd) ...[
          if (existingUrls.isNotEmpty || picked.isNotEmpty) const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _add(context),
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('Gallery'),
              ),
              OutlinedButton.icon(
                onPressed: () => _add(context, camera: true),
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Camera'),
              ),
              if (!imagesOnly)
                OutlinedButton.icon(
                  onPressed: () => _add(context, document: true),
                  icon: const Icon(Icons.attach_file_rounded, size: 18),
                  label: const Text('File'),
                ),
            ],
          ),
        ],
      ],
    );
  }

  static bool _looksLikeImage(String url) =>
      RegExp(r'\.(png|jpe?g|webp|gif|avif|bmp)(\?|$)', caseSensitive: false).hasMatch(url);
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.name, this.image, this.onRemove, this.isNew = false});

  final String name;
  final Widget? image;
  final VoidCallback? onRemove;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 84,
          height: 84,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isNew ? c.action : c.border),
          ),
          child: image ??
              Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(isNew ? Icons.upload_file_rounded : Icons.insert_drive_file_outlined, color: c.textMuted, size: 24),
                    const SizedBox(height: 4),
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppFonts.panel(size: 9.5, color: c.textMuted)),
                  ],
                ),
              ),
        ),
        if (onRemove != null)
          Positioned(
            top: -6,
            right: -6,
            child: InkWell(
              onTap: onRemove,
              customBorder: const CircleBorder(),
              child: CircleAvatar(radius: 11, backgroundColor: c.danger, child: const Icon(Icons.close, size: 14, color: Colors.white)),
            ),
          ),
      ],
    );
  }
}

/// Horizontal scrolling filter chips ("All", "Pending", …).
class ChipFilterBar extends StatelessWidget {
  const ChipFilterBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.labelOf,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;
  final String Function(String)? labelOf;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final o = options[i];
          final on = o == selected;
          return ChoiceChip(
            label: Text(labelOf?.call(o) ?? o),
            selected: on,
            onSelected: (_) => onSelected(o),
            selectedColor: c.actionSoft,
            labelStyle: AppFonts.panel(size: 12.5, weight: on ? FontWeight.w700 : FontWeight.w500, color: on ? c.action : c.textSecondary),
            side: BorderSide(color: on ? c.actionBorder : c.border),
            showCheckmark: false,
          );
        },
      ),
    );
  }
}
