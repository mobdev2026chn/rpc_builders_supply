import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/common.dart';
import '../widgets/staff_widgets.dart';
import 'product_form_logic.dart';

// Inputs of the product form: the web's option select (`J5`: pick from a
// list or type new comma-separated options), the ordered product image
// gallery (hero + children) and the single-file uploads.

/// Option select with "add your own" (web `J5`), as a field that opens a
/// bottom sheet. [multiple] keeps several values; otherwise one.
class ProductOptionField extends StatelessWidget {
  const ProductOptionField({
    super.key,
    required this.label,
    required this.values,
    required this.options,
    required this.onChanged,
    this.placeholder,
    this.multiple = false,
    this.requiredMessage,
    this.required = false,
  });

  final String label;
  final List<String> values;
  final List<String> options;
  final ValueChanged<List<String>> onChanged;
  final String? placeholder;
  final bool multiple;

  /// Validation message when no value is chosen (null: optional).
  final String? requiredMessage;

  /// Shows the required mark on the label.
  final bool required;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FormField<List<String>>(
      validator: (_) => requiredMessage != null && values.isEmpty ? requiredMessage : null,
      builder: (state) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          final picked = await showProductOptionSheet(
            context,
            title: label,
            options: pickerOptions(options, values),
            selected: values,
            multiple: multiple,
          );
          if (picked == null) return;
          onChanged(picked);
          state.didChange(picked);
        },
        child: InputDecorator(
          isEmpty: values.isEmpty,
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            hintText: placeholder,
            errorText: state.errorText,
            suffixIcon: const Icon(Icons.expand_more_rounded),
          ),
          child: values.isEmpty
              ? null
              : multiple
              ? Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final v in values) Pill(v, color: c.info, dense: true)],
                )
              : Text(
                  values.first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 14, color: c.textPrimary),
                ),
        ),
      ),
    );
  }
}

/// Bottom sheet listing [options] (check or radio) with a box to add new
/// options. Returns the new selection, or null when dismissed.
Future<List<String>?> showProductOptionSheet(
  BuildContext context, {
  required String title,
  required List<String> options,
  required List<String> selected,
  required bool multiple,
}) {
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _OptionSheet(title: title, options: options, selected: selected, multiple: multiple),
  );
}

class _OptionSheet extends StatefulWidget {
  const _OptionSheet({required this.title, required this.options, required this.selected, required this.multiple});
  final String title;
  final List<String> options;
  final List<String> selected;
  final bool multiple;

  @override
  State<_OptionSheet> createState() => _OptionSheetState();
}

class _OptionSheetState extends State<_OptionSheet> {
  late final List<String> _options = [...widget.options];
  late final List<String> _selected = [...widget.selected];
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// The web's "Add" button: comma-separated options are added and selected
  /// (all of them in multiple mode, the first one otherwise).
  void _add() {
    final parts = formOptions(_input.text.trim());
    if (parts.isEmpty) return;
    setState(() {
      for (final p in parts) {
        if (!_options.any((o) => o.toLowerCase() == p.toLowerCase())) _options.add(p);
      }
      _input.clear();
    });
    if (widget.multiple) {
      setState(() {
        for (final p in parts) {
          if (!_selected.contains(p)) _selected.add(p);
        }
      });
    } else {
      Navigator.of(context).pop([parts.first]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final inset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.75;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                  ),
                  if (_selected.isNotEmpty)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(const <String>[]),
                      child: const Text('Clear'),
                    ),
                  if (widget.multiple)
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                      onPressed: () => Navigator.of(context).pop(_selected),
                      child: const Text('Done'),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _add(),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Type option or comma-separated options...',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: c.action, foregroundColor: Colors.white),
                    onPressed: _add,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add'),
                  ),
                ],
              ),
            ),
            Flexible(
              child: _options.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No data',
                        textAlign: TextAlign.center,
                        style: AppFonts.panel(size: 13, color: c.textMuted),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        for (final o in _options)
                          widget.multiple
                              ? CheckboxListTile(
                                  dense: true,
                                  value: _selected.contains(o),
                                  activeColor: c.action,
                                  title: Text(o),
                                  onChanged: (on) => setState(() {
                                    if (on == true) {
                                      _selected.add(o);
                                    } else {
                                      _selected.remove(o);
                                    }
                                  }),
                                )
                              : ListTile(
                                  dense: true,
                                  title: Text(o),
                                  trailing: _selected.contains(o)
                                      ? Icon(Icons.check_rounded, color: c.action)
                                      : null,
                                  onTap: () => Navigator.of(context).pop([o]),
                                ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Product images (max 5, first = hero) ────────────────────────────────────

/// The web's product image gallery: first image is the Hero, the rest are
/// children; each tile can be removed, moved left / right or made the Hero.
class ProductImagesField extends StatelessWidget {
  const ProductImagesField({super.key, required this.images, required this.onChanged});
  final List<ProductImageSlot> images;
  final ValueChanged<List<ProductImageSlot>> onChanged;

  static const max = 5;

  Future<void> _add(BuildContext context) async {
    final c = context.panel;
    final camera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.photo_library_outlined, color: c.action),
              title: const Text('Gallery'),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
            ListTile(
              leading: Icon(Icons.photo_camera_outlined, color: c.action),
              title: const Text('Camera'),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      ),
    );
    if (camera == null) return;
    try {
      final files = await pickImages(multiple: !camera, camera: camera);
      if (files.isEmpty) return;
      // Like the web's upload list, anything past five images is dropped.
      onChanged([...images, ...files.map(ProductImageSlot.picked)].take(max).toList());
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not open the picker: $e');
    }
  }

  void _move(int index, int by) {
    final to = index + by;
    if (to < 0 || to >= images.length) return;
    final list = [...images];
    final item = list.removeAt(index);
    list.insert(to, item);
    onChanged(list);
  }

  void _makeHero(int index) {
    if (index <= 0) return;
    final list = [...images];
    final item = list.removeAt(index);
    onChanged([item, ...list]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Product Images (Max 5)',
          style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < images.length; i++)
              _ImageTile(
                slot: images[i],
                index: i,
                last: i == images.length - 1,
                onRemove: () => onChanged([...images]..removeAt(i)),
                onLeft: () => _move(i, -1),
                onRight: () => _move(i, 1),
                onHero: () => _makeHero(i),
              ),
            if (images.length < max)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _add(context),
                child: Container(
                  width: 104,
                  height: 116,
                  decoration: BoxDecoration(
                    color: c.bgMuted,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_rounded, color: c.action, size: 22),
                      const SizedBox(height: 6),
                      Text(
                        'Upload',
                        style: AppFonts.panel(size: 12, weight: FontWeight.w600, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '${images.length}/5 uploaded · PNG, JPG, WEBP · First image is the Hero Image; '
          'use ★ or arrows to customize Hero & Child order',
          style: AppFonts.panel(size: 12, color: c.textMuted, height: 1.35),
        ),
      ],
    );
  }
}

class _ImageTile extends StatelessWidget {
  const _ImageTile({
    required this.slot,
    required this.index,
    required this.last,
    required this.onRemove,
    required this.onLeft,
    required this.onRight,
    required this.onHero,
  });

  final ProductImageSlot slot;
  final int index;
  final bool last;
  final VoidCallback onRemove;
  final VoidCallback onLeft;
  final VoidCallback onRight;
  final VoidCallback onHero;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final hero = index == 0;
    final file = slot.file;
    return Container(
      width: 104,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.bgCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: hero ? c.action : c.border, width: hero ? 2 : 1),
      ),
      child: Column(
        children: [
          Stack(
            children: [
              SizedBox(
                width: double.infinity,
                height: 78,
                child: file != null
                    ? _PickedPreview(file: file)
                    : AppNetworkImage(slot.existing!.url, fit: BoxFit.cover),
              ),
              Positioned(
                top: 4,
                left: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: hero ? c.action : const Color(0xB80F172A),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    hero ? '★ HERO' : 'Child $index',
                    style: AppFonts.panel(size: 9.5, weight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: InkWell(
                  onTap: onRemove,
                  child: Tooltip(
                    message: 'Remove image',
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Icon(Icons.delete_outline_rounded, size: 15, color: c.danger),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Container(
            color: hero ? c.action.withValues(alpha: 0.06) : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _TileButton(
                  tooltip: 'Move left',
                  icon: Icons.chevron_left_rounded,
                  onTap: index == 0 ? null : onLeft,
                ),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: hero
                        ? Text('Main', style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: c.action))
                        : InkWell(
                            onTap: onHero,
                            child: Tooltip(
                              message: 'Set as Hero Image',
                              child: Text(
                                '★ Hero',
                                style: AppFonts.panel(size: 10.5, weight: FontWeight.w700, color: c.action),
                              ),
                            ),
                          ),
                  ),
                ),
                _TileButton(
                  tooltip: 'Move right',
                  icon: Icons.chevron_right_rounded,
                  onTap: last ? null : onRight,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact arrow button for the image tiles (disabled when [onTap] is null).
class _TileButton extends StatelessWidget {
  const _TileButton({required this.tooltip, required this.icon, required this.onTap});
  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(icon, size: 16, color: onTap == null ? c.textSubtle : c.textSecondary),
        ),
      ),
    );
  }
}

class _PickedPreview extends StatefulWidget {
  const _PickedPreview({required this.file});
  final PickedUpload file;

  @override
  State<_PickedPreview> createState() => _PickedPreviewState();
}

class _PickedPreviewState extends State<_PickedPreview> {
  late Future<Uint8List> _bytes = widget.file.file.readAsBytes();

  @override
  void didUpdateWidget(covariant _PickedPreview old) {
    super.didUpdateWidget(old);
    if (old.file != widget.file) _bytes = widget.file.file.readAsBytes();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) => snap.hasData
          ? Image.memory(snap.data!, fit: BoxFit.cover)
          : Container(
              color: c.bgMuted,
              child: Icon(Icons.image_outlined, color: c.textMuted),
            ),
    );
  }
}

// ─── Test report / brochure / video ──────────────────────────────────────────

/// One-file upload (web: Upload button + the file name below). The web has
/// no remove action here; picking again replaces the file.
class ProductSingleFileField extends StatelessWidget {
  const ProductSingleFileField({
    super.key,
    required this.label,
    required this.buttonLabel,
    required this.icon,
    required this.media,
    required this.onPick,
  });

  final String label;
  final String buttonLabel;
  final IconData icon;
  final SingleMediaValue media;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final picked = media.picked;
    final name = picked?.name ?? media.existing?.name ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onPick,
          icon: const Icon(Icons.upload_rounded, size: 18),
          label: Text(buttonLabel),
        ),
        if (name.isNotEmpty) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(icon, size: 16, color: c.action),
              const SizedBox(width: 6),
              Expanded(
                child: picked == null
                    ? Text(name, style: AppFonts.panel(size: 12, color: c.textMuted))
                    : FutureBuilder<int>(
                        future: picked.length(),
                        builder: (context, snap) => Text(
                          // The web shows the size of a newly chosen video.
                          snap.hasData && label == 'Product Video'
                              ? '$name (${(snap.data! / (1024 * 1024)).toStringAsFixed(1)} MB)'
                              : name,
                          style: AppFonts.panel(size: 12, color: c.textMuted),
                        ),
                      ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
