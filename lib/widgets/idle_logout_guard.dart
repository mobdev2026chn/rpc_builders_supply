import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../state/idle_logout_controller.dart';

/// Wraps the app root to record staff user activity, check elapsed idle time on
/// app resume, and present the blocking self-timer modal over any active route
/// when [IdleLogoutController.warningOpen] becomes true.
class IdleLogoutGuard extends StatefulWidget {
  const IdleLogoutGuard({super.key, required this.controller, required this.child});

  final IdleLogoutController controller;
  final Widget child;

  @override
  State<IdleLogoutGuard> createState() => _IdleLogoutGuardState();
}

class _IdleLogoutGuardState extends State<IdleLogoutGuard> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.controller.checkInactivity();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final warning = widget.controller.warningOpen;
        final c = context.panel;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => widget.controller.recordActivity(),
          onPointerMove: (_) => widget.controller.recordActivity(),
          onPointerSignal: (_) => widget.controller.recordActivity(),
          child: Stack(
            children: [
              widget.child,
              if (warning)
                Positioned.fill(
                  child: PopScope(
                    canPop: false,
                    child: Material(
                      color: Colors.black54,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: c.bgCard,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: c.borderSubtle),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.25),
                                    blurRadius: 24,
                                    offset: const Offset(0, 12),
                                  ),
                                ],
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Inactivity Detected — Auto Logout Timer',
                                      style: AppFonts.panel(
                                        size: 16.5,
                                        weight: FontWeight.w700,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text.rich(
                                      TextSpan(
                                        style: AppFonts.panel(size: 13.5, height: 1.45, color: c.textPrimary),
                                        children: [
                                          const TextSpan(
                                            text:
                                                'No activity has been detected on your screen. You will be automatically '
                                                'logged out in ',
                                          ),
                                          TextSpan(
                                            text: '${widget.controller.remainingSeconds}s',
                                            style: AppFonts.panel(
                                              size: 16,
                                              weight: FontWeight.w800,
                                              color: c.action,
                                            ),
                                          ),
                                          const TextSpan(text: '.'),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      'Tap "I\'m Back (Keep Working)" before the timer reaches 0 to cancel logout.',
                                      style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
                                    ),
                                    const SizedBox(height: 16),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: c.action,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                        ),
                                        onPressed: widget.controller.acknowledgeBack,
                                        child: const Text(
                                          "I'm Back (Keep Working)",
                                          style: TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
