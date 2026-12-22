import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../widgets/staff_widgets.dart';
import 'hr_settings_models.dart';

// Form pieces of the HR Settings screens. They carry the web's own rule
// messages ("Enter branch name", "Please enter Grace (Mins)"), which the
// shared PanelTextField's "<label> is required" cannot.

/// A text input with the web's required message and an optional rule.
class SettingsTextField extends StatelessWidget {
  const SettingsTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.requiredMessage,
    this.validator,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
    this.maxLength,
    this.readOnly = false,
    this.enabled = true,
    this.onChanged,
    this.suffix,
    this.icon,
    this.focusNode,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;

  /// Shown when the field is empty or only spaces; null = optional.
  final String? requiredMessage;

  /// Runs on a non-empty value.
  final String? Function(String value)? validator;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final int? maxLength;
  final bool readOnly;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;
  final IconData? icon;
  final FocusNode? focusNode;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return TextFormField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType ?? (maxLines > 1 ? TextInputType.multiline : null),
      inputFormatters: inputFormatters,
      maxLines: maxLines,
      maxLength: maxLength,
      readOnly: readOnly,
      enabled: enabled,
      onChanged: onChanged,
      textCapitalization: textCapitalization,
      style: readOnly ? AppFonts.panel(size: 14.5, weight: FontWeight.w600, color: c.textPrimary) : null,
      decoration: InputDecoration(
        labelText: requiredMessage == null ? label : '$label *',
        hintText: hint,
        counterText: maxLength == null ? null : '',
        alignLabelWithHint: maxLines > 1,
        filled: readOnly ? true : null,
        fillColor: readOnly ? c.bgMuted : null,
        prefixIcon: icon == null ? null : Icon(icon, size: 20),
        suffixIcon: suffix,
      ),
      validator: (v) {
        final value = (v ?? '').trim();
        if (value.isEmpty) return requiredMessage;
        return validator?.call(value);
      },
    );
  }
}

/// Lets through only what the web's `strictNumericProps` / InputNumber
/// accept: digits, one dot when [decimal], a leading minus when [signed].
class NumericInputFormatter extends TextInputFormatter {
  NumericInputFormatter({this.decimal = false, this.signed = false});
  final bool decimal;
  final bool signed;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final sign = signed ? '-?' : '';
    final body = decimal ? r'\d*(\.\d*)?' : r'\d*';
    return RegExp('^$sign$body\$').hasMatch(newValue.text) ? newValue : oldValue;
  }
}

/// An antd InputNumber: numeric keyboard, the web's required message, and
/// a typed value outside [min]..[max] snaps to the bound when the field
/// loses focus.
class SettingsNumberField extends StatefulWidget {
  const SettingsNumberField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.requiredMessage,
    this.min,
    this.max,
    this.decimal = false,
    this.signed = false,
    this.validator,
    this.suffixText,
    this.readOnly = false,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? requiredMessage;
  final num? min;
  final num? max;
  final bool decimal;
  final bool signed;
  final String? Function(String value)? validator;
  final String? suffixText;
  final bool readOnly;

  @override
  State<SettingsNumberField> createState() => _SettingsNumberFieldState();
}

class _SettingsNumberFieldState extends State<SettingsNumberField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) return;
      final v = num.tryParse(widget.controller.text.trim());
      if (v == null) return;
      final clamped = clampInput(v, min: widget.min, max: widget.max);
      if (clamped != v) widget.controller.text = numText(clamped);
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return TextFormField(
      controller: widget.controller,
      focusNode: _focus,
      readOnly: widget.readOnly,
      keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal, signed: widget.signed),
      inputFormatters: [NumericInputFormatter(decimal: widget.decimal, signed: widget.signed)],
      style: widget.readOnly ? AppFonts.panel(size: 14.5, weight: FontWeight.w600, color: c.textPrimary) : null,
      decoration: InputDecoration(
        labelText: widget.requiredMessage == null ? widget.label : '${widget.label} *',
        hintText: widget.hint,
        suffixText: widget.suffixText,
        filled: widget.readOnly ? true : null,
        fillColor: widget.readOnly ? c.bgMuted : null,
      ),
      validator: (v) {
        final value = (v ?? '').trim();
        if (value.isEmpty || value == '-' || value == '.') {
          return widget.requiredMessage;
        }
        return widget.validator?.call(value);
      },
    );
  }
}

/// The parsed value of a number field, snapped to [min]..[max].
num? numberOf(TextEditingController controller, {num? min, num? max}) {
  final v = num.tryParse(controller.text.trim());
  if (v == null) return null;
  final out = clampInput(v, min: min, max: max);
  return out % 1 == 0 ? out.toInt() : out;
}

/// The orange monospace id of the web tables (`TPL-001`, `BRN-002`).
class SettingsIdText extends StatelessWidget {
  const SettingsIdText(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => Text(
    id.isEmpty ? '—' : id,
    style: AppFonts.mono(size: 12.5, weight: FontWeight.w700, color: idOrange),
  );
}

/// "1. Shift & Attendance Configuration" card of AddShiftTemplate.jsx: icon
/// tile, numbered title, subtitle and an optional action.
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    super.key,
    required this.number,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.action,
  });

  final int number;
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: idOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 18, color: idOrange),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$number. $title',
                      style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppFonts.panel(size: 12, color: c.textMuted)),
                  ],
                ),
              ),
            ],
          ),
          if (action != null) ...[const SizedBox(height: 10), Align(alignment: Alignment.centerLeft, child: action!)],
          const SizedBox(height: 14),
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
        ],
      ),
    );
  }
}

/// The small orange "+ Add …" button of the section headers.
class SettingsAddButton extends StatelessWidget {
  const SettingsAddButton({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: idOrange,
      foregroundColor: Colors.white,
      visualDensity: VisualDensity.compact,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      textStyle: AppFonts.panel(size: 13, weight: FontWeight.w600),
    ),
    icon: const Icon(Icons.add_rounded, size: 18),
    label: Text(label),
  );
}

/// A two-column row of form fields.
class FieldPair extends StatelessWidget {
  const FieldPair(this.left, this.right, {super.key});
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: left),
      const SizedBox(width: 10),
      Expanded(child: right),
    ],
  );
}
