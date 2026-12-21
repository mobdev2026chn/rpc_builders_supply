import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'widgets/customer_widgets.dart';
import '../../core/theme/app_colors.dart';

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
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: WebColors.border)),
          ),
          child: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (i) =>
                widget.navigationShell.goBranch(i, initialLocation: i == index),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.grid_view_outlined),
                selectedIcon: Icon(Icons.grid_view_rounded),
                label: 'Products',
              ),
              NavigationDestination(
                icon: CartBadgeIcon(color: WebColors.textMuted),
                selectedIcon: CartBadgeIcon(color: WebColors.safety600, selected: true),
                label: 'Quote',
              ),
              NavigationDestination(
                icon: Icon(Icons.local_shipping_outlined),
                selectedIcon: Icon(Icons.local_shipping_rounded),
                label: 'Orders',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Account',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
