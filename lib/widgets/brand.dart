import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

export 'blueprint_background.dart';

/// White rounded tile holding the RPC cube logo (".admin-login-logo-wrap").
class BrandLogoTile extends StatelessWidget {
  const BrandLogoTile({super.key, this.size = 44, this.radius = 14, this.dark = false});

  final double size;
  final double radius;

  /// Dark theme: navy tile (the web login's dark `.admin-login-logo-wrap`).
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF111E38) : Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: dark ? const Color(0x1FFFFFFF) : const Color(0xFFCBD5E1)),
        boxShadow: [
          BoxShadow(
            color: dark ? const Color(0x66000000) : const Color(0x140F172A),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Image.asset('assets/images/logo.png', fit: BoxFit.contain),
    );
  }
}

/// Logo + "RPC Builder Supply" wordmark with a small caps tagline.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.tagline = 'BUILDERS SUPPLY', this.dark = false, this.logoSize = 44});

  final String tagline;
  final bool dark;
  final double logoSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandLogoTile(size: logoSize, dark: dark),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'RPC Builder Supply',
              style: AppFonts.panel(
                size: 15,
                weight: FontWeight.w800,
                letterSpacing: -0.3,
                color: dark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              tagline,
              style: AppFonts.panel(
                size: 9,
                weight: FontWeight.w800,
                letterSpacing: 1.3,
                color: dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Orange gradient CTA used on the login screens
/// (linear-gradient(110deg, #ea580c, #f97316, #c2410c)).
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.height = 52,
    this.textStyle,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final double height;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    return Opacity(
      opacity: enabled ? 1 : 0.7,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: const LinearGradient(
            begin: Alignment(-1, -0.4),
            end: Alignment(1, 0.4),
            colors: [Color(0xFFEA580C), Color(0xFFF97316), Color(0xFFC2410C)],
            stops: [0, 0.45, 1],
          ),
          boxShadow: const [BoxShadow(color: Color(0x4DEA580C), blurRadius: 24, offset: Offset(0, 10))],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: enabled ? onPressed : null,
            child: Center(
              child: loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // A label too long for a narrow button shortens with "…".
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                textStyle ??
                                AppFonts.panel(size: 15, weight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                        if (icon != null) ...[
                          const SizedBox(width: 8),
                          Icon(icon, size: 18, color: Colors.white),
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
