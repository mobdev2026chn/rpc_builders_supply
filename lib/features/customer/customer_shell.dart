import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import 'widgets/customer_widgets.dart';

/// Bottom-tab frame for signed-in customers: Home · Products · Quote ·
/// Orders · Account (the website's navbar destinations, as mobile tabs).
class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  late final List<int> _history = [
    0,
    if (widget.navigationShell.currentIndex != 0) widget.navigationShell.currentIndex,
  ];
  bool _popping = false;

  @override
  void didUpdateWidget(covariant CustomerShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.navigationShell.currentIndex;
    if (_popping || next == _history.last) return;
    if (next == 0) {
      _history
        ..clear()
        ..add(0);
    } else {
      _history.remove(next);
      _history.add(next);
    }
  }

  void _handleBack() {
    if (_history.length <= 1) return;
    setState(() {
      _history.removeLast();
      _popping = true;
    });
    widget.navigationShell.goBranch(_history.last);
    _popping = false;
  }

  @override
  Widget build(BuildContext context) {
    final index = widget.navigationShell.currentIndex;
    return PopScope(
      canPop: _history.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        body: widget.navigationShell,
        bottomNavigationBar: _CustomerPillNavBar(
          selectedIndex: index,
          onSelect: (i) => widget.navigationShell.goBranch(i, initialLocation: i == index),
        ),
      ),
    );
  }
}

/// Preserves each customer tab's navigation & scroll state like `IndexedStack`,
/// while adding a smooth cross-fade + subtle directional slide on tab change.
class CustomerBranchContainer extends StatefulWidget {
  const CustomerBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<CustomerBranchContainer> createState() => _CustomerBranchContainerState();
}

class _CustomerBranchContainerState extends State<CustomerBranchContainer> {
  late int _prevIndex = widget.currentIndex;
  late int _dir = 1;
  bool _transitioning = false;

  @override
  void didUpdateWidget(covariant CustomerBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _prevIndex = oldWidget.currentIndex;
      _dir = widget.currentIndex >= oldWidget.currentIndex ? 1 : -1;
      _transitioning = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          _BranchLayer(
            active: i == widget.currentIndex,
            keepVisibleDuringTransition: _transitioning && (i == widget.currentIndex || i == _prevIndex),
            enterOffsetX: i == widget.currentIndex ? 0.03 * _dir : -0.02 * _dir,
            onEnd: i == widget.currentIndex
                ? () {
                    if (mounted && _transitioning) setState(() => _transitioning = false);
                  }
                : null,
            child: widget.children[i],
          ),
      ],
    );
  }
}

class _BranchLayer extends StatelessWidget {
  const _BranchLayer({
    required this.active,
    required this.keepVisibleDuringTransition,
    required this.enterOffsetX,
    required this.child,
    this.onEnd,
  });

  final bool active;
  final bool keepVisibleDuringTransition;
  final double enterOffsetX;
  final Widget child;
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: !active && !keepVisibleDuringTransition,
      child: TickerMode(
        enabled: active,
        child: IgnorePointer(
          ignoring: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: ExcludeFocus(
              excluding: !active,
              child: AnimatedSlide(
                offset: active ? Offset.zero : Offset(enterOffsetX, 0),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: active ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  onEnd: onEnd,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItemData {
  const _NavItemData({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.isCart = false,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool isCart;
}

class _CustomerPillNavBar extends StatefulWidget {
  const _CustomerPillNavBar({
    required this.selectedIndex,
    required this.onSelect,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  static const _items = <_NavItemData>[
    _NavItemData(
      label: 'Home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    _NavItemData(
      label: 'Products',
      icon: Icons.grid_view_outlined,
      selectedIcon: Icons.grid_view_rounded,
    ),
    _NavItemData(
      label: 'Quote',
      icon: Icons.request_quote_outlined,
      selectedIcon: Icons.request_quote_rounded,
      isCart: true,
    ),
    _NavItemData(
      label: 'Orders',
      icon: Icons.local_shipping_outlined,
      selectedIcon: Icons.local_shipping_rounded,
    ),
    _NavItemData(
      label: 'Account',
      icon: Icons.person_outline_rounded,
      selectedIcon: Icons.person_rounded,
    ),
  ];

  @override
  State<_CustomerPillNavBar> createState() => _CustomerPillNavBarState();
}

class _CustomerPillNavBarState extends State<_CustomerPillNavBar> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _ctrl,
    curve: Curves.easeOutCubic,
  );

  late List<double> _startWeights = _targetWeights(widget.selectedIndex);
  late List<double> _endWeights = _targetWeights(widget.selectedIndex);

  static List<double> _targetWeights(int activeIndex) => [
    for (var i = 0; i < _CustomerPillNavBar._items.length; i++) i == activeIndex ? 1.0 : 0.0,
  ];

  @override
  void didUpdateWidget(covariant _CustomerPillNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      final t = _curve.value;
      _startWeights = [
        for (var i = 0; i < _startWeights.length; i++)
          lerpDouble(_startWeights[i], _endWeights[i], t)!,
      ];
      _endWeights = _targetWeights(widget.selectedIndex);
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  double _measureTextWidth(String text, TextStyle style, TextScaler scaler) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    return tp.width;
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [WebColors.brand900, Color(0xFF0A1B3D)],
              ),
              borderRadius: BorderRadius.circular(34),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              boxShadow: [
                BoxShadow(
                  color: WebColors.brand900.withValues(alpha: 0.24),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxW = constraints.maxWidth;
                final compact = maxW < 340;
                final idleW = compact ? 38.0 : 48.0;
                final activePadH = compact ? 11.0 : 15.0;
                final gap = compact ? 5.0 : 7.0;
                final activeIconSize = compact ? 20.0 : 21.0;
                final labelStyle = AppFonts.body(
                  size: compact ? 12.5 : 13.5,
                  weight: FontWeight.w700,
                  color: Colors.white,
                );
                final maxActiveW = math.max(idleW, maxW - idleW * (_CustomerPillNavBar._items.length - 1));
                final activeWidths = [
                  for (final item in _CustomerPillNavBar._items)
                    () {
                      final textW = _measureTextWidth(item.label, labelStyle, textScaler);
                      final natural = activePadH * 2 + activeIconSize + gap + textW + 2;
                      return natural.clamp(idleW, maxActiveW);
                    }(),
                ];

                List<double> slotLeftsFor(List<double> w) {
                  final widths = [
                    for (var i = 0; i < w.length; i++) lerpDouble(idleW, activeWidths[i], w[i])!,
                  ];
                  final total = widths.fold<double>(0, (s, v) => s + v);
                  final spacing = math.max(0.0, maxW - total) / (w.length - 1);
                  final lefts = <double>[0];
                  for (var i = 1; i < w.length; i++) {
                    lefts.add(lefts[i - 1] + widths[i - 1] + spacing);
                  }
                  return lefts;
                }

                return AnimatedBuilder(
                  animation: _curve,
                  builder: (context, _) {
                    final t = _ctrl.isAnimating || _ctrl.isCompleted ? _curve.value : 1.0;
                    final weights = [
                      for (var i = 0; i < _CustomerPillNavBar._items.length; i++)
                        lerpDouble(_startWeights[i], _endWeights[i], t)!.clamp(0.0, 1.0),
                    ];
                    final widths = [
                      for (var i = 0; i < weights.length; i++) lerpDouble(idleW, activeWidths[i], weights[i])!,
                    ];
                    final totalW = widths.fold<double>(0, (s, v) => s + v);
                    final spacing = math.max(0.0, maxW - totalW) / (weights.length - 1);

                    // Compute pill indicator bounds interpolated between start and end layouts.
                    final startLefts = slotLeftsFor(_startWeights);
                    final endLefts = slotLeftsFor(_endWeights);
                    double pillCenterX = 0;
                    double pillW = idleW;
                    double weightedPos(List<double> w, List<double> lefts) {
                      var numSum = 0.0;
                      var den = 0.0;
                      for (var i = 0; i < w.length; i++) {
                        final wi = lerpDouble(idleW, activeWidths[i], w[i])!;
                        numSum += w[i] * (lefts[i] + wi / 2);
                        den += w[i];
                      }
                      return den == 0 ? 0 : numSum / den;
                    }

                    double weightedWidth(List<double> w) {
                      var numSum = 0.0;
                      var den = 0.0;
                      for (var i = 0; i < w.length; i++) {
                        final wi = lerpDouble(idleW, activeWidths[i], w[i])!;
                        numSum += w[i] * wi;
                        den += w[i];
                      }
                      return den == 0 ? idleW : numSum / den;
                    }

                    final sCenter = weightedPos(_startWeights, startLefts);
                    final eCenter = weightedPos(_endWeights, endLefts);
                    final sWidth = weightedWidth(_startWeights);
                    final eWidth = weightedWidth(_endWeights);
                    pillCenterX = lerpDouble(sCenter, eCenter, t)!;
                    pillW = lerpDouble(sWidth, eWidth, t)!;
                    final pillLeft = (pillCenterX - pillW / 2).clamp(0.0, math.max(0.0, maxW - pillW)).toDouble();

                    return Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Positioned(
                          left: pillLeft,
                          top: 0,
                          bottom: 0,
                          width: pillW,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: WebColors.safety400.withValues(alpha: 0.34)),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < _CustomerPillNavBar._items.length; i++) ...[
                              if (i > 0) SizedBox(width: spacing),
                              SizedBox(
                                width: widths[i],
                                height: 46,
                                child: _PillNavItem(
                                  item: _CustomerPillNavBar._items[i],
                                  weight: weights[i],
                                  selected: i == widget.selectedIndex,
                                  compact: compact,
                                  gap: gap,
                                  labelStyle: labelStyle,
                                  onTap: () => widget.onSelect(i),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _PillNavItem extends StatelessWidget {
  const _PillNavItem({
    required this.item,
    required this.weight,
    required this.selected,
    required this.compact,
    required this.gap,
    required this.labelStyle,
    required this.onTap,
  });

  final _NavItemData item;
  final double weight;
  final bool selected;
  final bool compact;
  final double gap;
  final TextStyle labelStyle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final idleColor = Colors.white.withValues(alpha: 0.84);
    final iconColor = Color.lerp(idleColor, WebColors.safety400, weight)!;
    final iconSize = lerpDouble(compact ? 21.0 : 22.0, compact ? 20.0 : 21.0, weight)!;
    final useFilled = weight >= 0.5;
    final Widget iconWidget = item.isCart
        ? CartBadgeIcon(
            color: iconColor,
            selected: useFilled,
          )
        : Icon(
            useFilled ? item.selectedIcon : item.icon,
            size: iconSize,
            color: iconColor,
          );

    return Tooltip(
      message: item.label,
      child: Semantics(
        button: true,
        selected: selected,
        label: item.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(24),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Transform.scale(
                    scale: 1.0 + 0.06 * weight,
                    child: iconWidget,
                  ),
                  if (weight > 0.01) ...[
                    ClipRect(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: weight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(width: gap),
                            Opacity(
                              opacity: weight,
                              child: Text(
                                item.label,
                                maxLines: 1,
                                softWrap: false,
                                style: labelStyle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
