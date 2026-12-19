import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/tamil_nadu_districts.dart';
import '../../../widgets/web_dropdown.dart';

/// Form building blocks styled like the website's customer modals
/// (CustomerAuthModal / CustomerProfileModal): xs-semibold slate labels,
/// rounded-xl inputs with a slate-200 border and an orange focus ring.
class WebFieldLabel extends StatelessWidget {
  const WebFieldLabel(this.text, {super.key, this.required = false});

  final String text;
  final bool required;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text.rich(
        TextSpan(
          text: text,
          style: AppFonts.body(size: 12.5, weight: FontWeight.w600, color: WebColors.slate700),
          children: [
            if (required)
              TextSpan(text: ' *', style: AppFonts.body(size: 12.5, color: WebColors.danger)),
          ],
        ),
      ),
    );
  }
}

InputDecoration webInputDecoration({
  required String hint,
  IconData? icon,
  Color? iconColor,
  Widget? suffix,
}) {
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: AppFonts.body(size: 14, color: WebColors.slate400),
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    prefixIcon: icon == null ? null : Icon(icon, size: 18, color: iconColor ?? WebColors.slate400),
    suffixIcon: suffix,
    border: border(WebColors.slate200),
    enabledBorder: border(WebColors.slate200),
    focusedBorder: border(WebColors.safety500, 1.6),
    errorBorder: border(WebColors.danger),
    focusedErrorBorder: border(WebColors.danger, 1.6),
    errorStyle: AppFonts.body(size: 11.5, color: const Color(0xFFDC2626)),
  );
}

TextStyle get webInputText => AppFonts.body(size: 14, color: WebColors.slate900);

/// Delivery District (Tamil Nadu) picker — required at sign-up because it
/// drives lead routing and dispatch planning on the backend.
class DistrictDropdown extends StatelessWidget {
  const DistrictDropdown({super.key, required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = tamilNaduDistricts.contains(value) ? value : null;
    return WebDropdownField<String>(
      initialValue: current,
      isExpanded: true,
      menuMaxHeight: 380,
      icon: const Icon(Icons.keyboard_arrow_down_rounded, color: WebColors.slate400),
      style: webInputText,
      borderRadius: BorderRadius.circular(12),
      decoration: webInputDecoration(
        hint: 'Select District',
        icon: Icons.location_on_outlined,
        iconColor: WebColors.safety500,
      ),
      items: [
        for (final d in tamilNaduDistricts)
          DropdownMenuItem(value: d, child: Text(d, overflow: TextOverflow.ellipsis)),
      ],
      validator: (v) =>
          (v == null || v.isEmpty) ? 'Please select your Delivery District in Tamil Nadu.' : null,
      onChanged: onChanged,
    );
  }
}

/// Red / green inline alerts used inside the customer forms.
class WebAlert extends StatelessWidget {
  const WebAlert.error(this.message, {super.key}) : success = false;
  const WebAlert.success(this.message, {super.key}) : success = true;

  final String message;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final bg = success ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2);
    final border = success ? const Color(0xFFA7F3D0) : const Color(0xFFFECACA);
    final fg = success ? const Color(0xFF047857) : const Color(0xFFB91C1C);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (success)
            const Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF059669))
          else
            Text('Error:', style: AppFonts.body(size: 12.5, weight: FontWeight.w700, color: fg)),
          const SizedBox(width: 8),
          Expanded(child: Text(message, style: AppFonts.body(size: 12.5, color: fg, height: 1.4))),
        ],
      ),
    );
  }
}
