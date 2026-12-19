import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// The web's select (Ant Design) for entry forms. The field looks like the
/// other inputs, with a down arrow. Tapping it opens the options in a card
/// right below the field (above it when there is no room below), as wide as
/// the field, with the chosen option on a soft orange background; the field
/// keeps its orange focus border while the list is open.
///
/// A drop-in for [DropdownButtonFormField]: the same items, initial value,
/// decoration, hint, validator and onChanged, and the same rule that a new
/// [initialValue] from the parent replaces the shown value.
class WebDropdownField<T> extends FormField<T> {
  WebDropdownField({
    super.key,
    required List<DropdownMenuItem<T>>? items,
    DropdownButtonBuilder? selectedItemBuilder,
    super.initialValue,
    Widget? hint,
    Widget? disabledHint,
    this.onChanged,
    VoidCallback? onTap,
    TextStyle? style,
    Widget? icon,
    double iconSize = 22,
    bool isDense = true,
    bool isExpanded = false,
    double? itemHeight,
    Color? dropdownColor,
    InputDecoration? decoration,
    super.onSaved,
    super.validator,
    AutovalidateMode? autovalidateMode,
    double? menuMaxHeight,
    BorderRadius? borderRadius,
  }) : super(
         autovalidateMode: autovalidateMode ?? AutovalidateMode.disabled,
         builder: (field) => _WebDropdownBody<T>(
           field: field,
           items: items ?? const [],
           selectedItemBuilder: selectedItemBuilder,
           hint: hint,
           disabledHint: disabledHint,
           enabled: onChanged != null && (items?.isNotEmpty ?? false),
           onTap: onTap,
           style: style,
           icon: icon,
           iconSize: iconSize,
           itemHeight: itemHeight,
           dropdownColor: dropdownColor,
           decoration: decoration ?? const InputDecoration(),
           menuMaxHeight: menuMaxHeight,
           borderRadius: borderRadius,
         ),
       );

  /// Called with the picked value (null-valued items included).
  final ValueChanged<T?>? onChanged;

  @override
  FormFieldState<T> createState() => _WebDropdownFieldState<T>();
}

class _WebDropdownFieldState<T> extends FormFieldState<T> {
  WebDropdownField<T> get _field => widget as WebDropdownField<T>;

  @override
  void didChange(T? value) {
    super.didChange(value);
    _field.onChanged?.call(value);
  }

  @override
  void didUpdateWidget(WebDropdownField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      setValue(widget.initialValue);
    }
  }

  @override
  void reset() {
    super.reset();
    _field.onChanged?.call(value);
  }
}

class _WebDropdownBody<T> extends StatefulWidget {
  const _WebDropdownBody({
    required this.field,
    required this.items,
    required this.selectedItemBuilder,
    required this.hint,
    required this.disabledHint,
    required this.enabled,
    required this.onTap,
    required this.style,
    required this.icon,
    required this.iconSize,
    required this.itemHeight,
    required this.dropdownColor,
    required this.decoration,
    required this.menuMaxHeight,
    required this.borderRadius,
  });

  final FormFieldState<T> field;
  final List<DropdownMenuItem<T>> items;
  final DropdownButtonBuilder? selectedItemBuilder;
  final Widget? hint;
  final Widget? disabledHint;
  final bool enabled;
  final VoidCallback? onTap;
  final TextStyle? style;
  final Widget? icon;
  final double iconSize;
  final double? itemHeight;
  final Color? dropdownColor;
  final InputDecoration decoration;
  final double? menuMaxHeight;
  final BorderRadius? borderRadius;

  @override
  State<_WebDropdownBody<T>> createState() => _WebDropdownBodyState<T>();
}

class _WebDropdownBodyState<T> extends State<_WebDropdownBody<T>> {
  final _box = GlobalKey();
  bool _open = false;

  Future<void> _show() async {
    if (_open) return;
    widget.onTap?.call();
    // Close the keyboard first so the list has the room the field will have.
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      await Future<void>.delayed(const Duration(milliseconds: 280));
      if (!mounted) return;
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    final navigator = Navigator.of(context);
    final box = _box.currentContext?.findRenderObject() as RenderBox?;
    final overlay = navigator.overlay?.context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null || !box.attached) return;
    final anchor = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    setState(() => _open = true);
    final picked = await navigator.push(
      _WebDropdownRoute<T>(
        anchor: anchor,
        items: widget.items,
        current: widget.field.value,
        style: _textStyle(context),
        itemHeight: widget.itemHeight,
        maxHeight: widget.menuMaxHeight,
        color: widget.dropdownColor,
        radius: widget.borderRadius,
        themes: InheritedTheme.capture(from: context, to: navigator.context),
        barrierLabel: MaterialLocalizations.of(
          context,
        ).modalBarrierDismissLabel,
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (picked == null) return;
    picked.item.onTap?.call();
    widget.field.didChange(picked.item.value);
  }

  TextStyle _textStyle(BuildContext context) =>
      widget.style ??
      Theme.of(context).textTheme.titleMedium ??
      const TextStyle(fontSize: 15);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final field = widget.field;
    final items = widget.items;
    final index = items.indexWhere((i) => i.value == field.value);
    final hint = widget.enabled
        ? widget.hint
        : (widget.disabledHint ?? widget.hint);
    final isEmpty = index < 0 && hint == null;
    final style = _textStyle(context);

    Widget? shown;
    if (index >= 0) {
      final built = widget.selectedItemBuilder?.call(context);
      shown = built != null && index < built.length
          ? built[index]
          : items[index].child;
    } else if (hint != null) {
      shown = DefaultTextStyle.merge(
        style: TextStyle(color: theme.hintColor),
        child: hint,
      );
    }

    final arrow = widget.icon ?? const Icon(Icons.keyboard_arrow_down_rounded);
    return Semantics(
      button: true,
      enabled: widget.enabled,
      child: MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled ? _show : null,
          child: InputDecorator(
            key: _box,
            decoration: widget.decoration.copyWith(
              errorText: field.errorText,
              enabled: widget.decoration.enabled && widget.enabled,
            ),
            isEmpty: isEmpty,
            isFocused: _open,
            baseStyle: style,
            child: DefaultTextStyle.merge(
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: shown ?? const SizedBox(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconTheme.merge(
                    data: IconThemeData(
                      size: widget.iconSize,
                      color: widget.enabled
                          ? (_open ? context.panel.action : theme.hintColor)
                          : theme.disabledColor,
                    ),
                    child: arrow,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A picked item (its value may be null, so the route returns this).
class _Picked<T> {
  const _Picked(this.item);
  final DropdownMenuItem<T> item;
}

class _WebDropdownRoute<T> extends PopupRoute<_Picked<T>> {
  _WebDropdownRoute({
    required this.anchor,
    required this.items,
    required this.current,
    required this.style,
    required this.itemHeight,
    required this.maxHeight,
    required this.color,
    required this.radius,
    required this.themes,
    required this.barrierLabel,
  });

  /// The field, in the navigator's overlay coordinates.
  final Rect anchor;
  final List<DropdownMenuItem<T>> items;
  final T? current;
  final TextStyle style;
  final double? itemHeight;
  final double? maxHeight;
  final Color? color;
  final BorderRadius? radius;
  final CapturedThemes themes;

  @override
  final String? barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 160);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 110);

  static const _gap = 6.0;
  static const _edge = 8.0;
  static const _rowHeight = 44.0;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final media = MediaQuery.of(context);
        final top = media.padding.top + _edge;
        final bottom =
            constraints.maxHeight -
            math.max(media.viewInsets.bottom, media.padding.bottom) -
            _edge;
        final cap = maxHeight ?? 300;
        final wanted = math.min(
          cap,
          items.length * (itemHeight ?? _rowHeight) + 8,
        );
        final spaceBelow = bottom - (anchor.bottom + _gap);
        final spaceAbove = anchor.top - _gap - top;
        final below = spaceBelow >= wanted || spaceBelow >= spaceAbove;
        final height = math.max(
          0.0,
          math.min(cap, below ? spaceBelow : spaceAbove),
        );
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        final menu = themes.wrap(
          _WebDropdownMenu<T>(
            items: items,
            current: current,
            style: style,
            itemHeight: itemHeight,
            color: color,
            radius: radius,
          ),
        );
        return Stack(
          children: [
            Positioned(
              left: anchor.left,
              width: anchor.width,
              top: below ? anchor.bottom + _gap : null,
              bottom: below
                  ? null
                  : constraints.maxHeight - (anchor.top - _gap),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: height),
                child: AnimatedBuilder(
                  animation: curve,
                  builder: (context, child) => Opacity(
                    opacity: curve.value,
                    child: Transform.translate(
                      offset: Offset(0, (1 - curve.value) * (below ? -8 : 8)),
                      child: child,
                    ),
                  ),
                  child: menu,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _WebDropdownMenu<T> extends StatefulWidget {
  const _WebDropdownMenu({
    required this.items,
    required this.current,
    required this.style,
    required this.itemHeight,
    required this.color,
    required this.radius,
  });
  final List<DropdownMenuItem<T>> items;
  final T? current;
  final TextStyle style;
  final double? itemHeight;
  final Color? color;
  final BorderRadius? radius;

  @override
  State<_WebDropdownMenu<T>> createState() => _WebDropdownMenuState<T>();
}

class _WebDropdownMenuState<T> extends State<_WebDropdownMenu<T>> {
  final _selected = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Open with the chosen option in view, as the web list does.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _selected.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(target, alignment: 0.4);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final radius = widget.radius ?? BorderRadius.circular(12);
    // The web's chosen option: soft orange, semibold.
    final chosenBg = c.isDark
        ? c.action.withValues(alpha: 0.28)
        : const Color(0xFFFED7AA);
    return Material(
      color: widget.color ?? c.bgCard,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: c.isDark ? 0.5 : 0.18),
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(4),
        children: [
          for (final item in widget.items)
            Builder(
              builder: (context) {
                final chosen = item.value == widget.current;
                return Padding(
                  key: chosen ? _selected : null,
                  padding: const EdgeInsets.symmetric(vertical: 1),
                  child: Material(
                    color: chosen ? chosenBg : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: item.enabled
                          ? () => Navigator.of(context).pop(_Picked<T>(item))
                          : null,
                      highlightColor: c.bgMuted,
                      splashColor: c.bgMuted,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight:
                              widget.itemHeight ?? _WebDropdownRoute._rowHeight,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: DefaultTextStyle.merge(
                              style: widget.style.copyWith(
                                fontWeight: chosen ? FontWeight.w600 : null,
                                color: item.enabled
                                    ? c.textPrimary
                                    : c.textSubtle,
                              ),
                              child: item.child,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
