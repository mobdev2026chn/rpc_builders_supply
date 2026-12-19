import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme/rpc_icons.dart';

/// The real logos of the services the app links to (WhatsApp, Instagram,
/// Facebook, …), drawn from the same SVG artwork the live website uses.
///
/// The integration logos (SendPulse, IndiaMART, Facebook, Instagram, Tally
/// Prime, WhatsApp) are the web's integration-page logos (`R3` in the live
/// bundle), path for path. X, YouTube and LinkedIn use the website's own
/// social marks, on their brand colours.
class BrandLogo extends StatelessWidget {
  const BrandLogo(this.brand, {super.key, this.size = 36});

  /// A WhatsApp logo, the usual size of an inline icon.
  const BrandLogo.whatsapp({super.key, this.size = 18}) : brand = 'whatsapp';

  /// sendpulse, indiamart, facebook, instagram, tally, whatsapp, twitter
  /// (or x), youtube or linkedin; case is ignored.
  final String brand;
  final double size;

  /// Whether [brand] has a logo here.
  static bool has(String brand) => _svgs.containsKey(_key(brand));

  static String _key(String brand) {
    final b = brand.trim().toLowerCase();
    return b == 'x' ? 'twitter' : b;
  }

  @override
  Widget build(BuildContext context) {
    final svg = _svgs[_key(brand)];
    if (svg == null) return Icon(Icons.public_rounded, size: size);
    // Like [Icon]: a size × size box with the logo centred, even when the
    // parent forces a bigger box.
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: SvgPicture.string(
          svg,
          width: size,
          height: size,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

/// A brand's mark in one colour, for logos on a brand-coloured button: the
/// website's own Instagram, Facebook, WhatsApp, X, YouTube and LinkedIn marks.
class BrandGlyph extends StatelessWidget {
  const BrandGlyph(
    this.brand, {
    super.key,
    this.size = 18,
    this.color = Colors.white,
  });

  final String brand;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final path = _glyphs[BrandLogo._key(brand)];
    if (path == null) {
      return Icon(Icons.public_rounded, size: size, color: color);
    }
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: SvgPicture.string(
          '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">$path</svg>',
          width: size,
          height: size,
          colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

/// An [Icon] that shows the real WhatsApp logo for [RpcIcons.whatsapp] and
/// the plain glyph for anything else.
class RpcIcon extends StatelessWidget {
  const RpcIcon(this.icon, {super.key, this.size, this.color});

  final IconData icon;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (icon == RpcIcons.whatsapp) {
      return BrandLogo(
        'whatsapp',
        size: size ?? IconTheme.of(context).size ?? 24,
      );
    }
    return Icon(icon, size: size, color: color);
  }
}

/// The website's one-colour social marks (24 × 24).
const _glyphs = <String, String>{
  'facebook':
      '<path d="M22 12c0-5.523-4.477-10-10-10S2 6.477 2 12c0 4.991 3.657 9.128 8.438 9.878v-6.987h-2.54V12h2.54V9.797c0-2.506 1.492-3.89 3.777-3.89 1.094 0 2.238.195 2.238.195v2.46h-1.26c-1.243 0-1.63.771-1.63 1.562V12h2.773l-.443 2.891h-2.33v6.987C18.343 21.128 22 16.991 22 12z"/>',
  'instagram':
      '<path d="M12 2.163c3.204 0 3.584.012 4.85.07 3.252.148 4.771 1.691 4.919 4.919.058 1.265.069 1.645.069 4.849 0 3.205-.012 3.584-.069 4.849-.149 3.225-1.664 4.771-4.919 4.919-1.266.058-1.644.07-4.85.07-3.204 0-3.584-.012-4.849-.07-3.26-.149-4.771-1.699-4.919-4.92-.058-1.265-.07-1.644-.07-4.849 0-3.204.013-3.583.07-4.849.149-3.227 1.664-4.771 4.919-4.919 1.266-.057 1.645-.069 4.849-.069zM12 0C8.741 0 8.333.014 7.053.072 2.695.272.273 2.69.073 7.052.014 8.333 0 8.741 0 12c0 3.259.014 3.668.072 4.948.2 4.358 2.618 6.78 6.98 6.98C8.333 23.986 8.741 24 12 24c3.259 0 3.668-.014 4.948-.072 4.354-.2 6.782-2.618 6.979-6.98.059-1.28.073-1.689.073-4.948 0-3.259-.014-3.667-.072-4.947-.196-4.354-2.617-6.78-6.979-6.98C15.668.014 15.259 0 12 0zm0 5.838a6.162 6.162 0 1 0 0 12.324 6.162 6.162 0 0 0 0-12.324zM12 16a4 4 0 1 1 0-8 4 4 0 0 1 0 8zm6.406-11.845a1.44 1.44 0 1 0 0 2.881 1.44 1.44 0 0 0 0-2.881z"/>',
  'whatsapp':
      '<path d="M17.472 14.382c-.297-.149-1.758-.867-2.03-.967-.273-.099-.471-.148-.67.15-.198.297-.767.966-.94 1.164-.173.199-.347.223-.644.075-.297-.15-1.255-.463-2.39-1.475-.883-.788-1.48-1.761-1.653-2.059-.173-.297-.018-.458.13-.606.134-.133.298-.347.446-.52.149-.174.198-.298.298-.497.099-.198.05-.371-.025-.52-.075-.149-.669-1.612-.916-2.207-.242-.579-.487-.5-.669-.51-.173-.008-.371-.01-.57-.01-.198 0-.52.074-.792.372-.272.297-1.04 1.016-1.04 2.479 0 1.462 1.065 2.875 1.213 3.074.149.198 2.096 3.2 5.077 4.487.709.306 1.262.489 1.694.626.712.226 1.36.194 1.872.118.571-.085 1.758-.719 2.006-1.413.248-.694.248-1.289.173-1.413-.074-.124-.272-.198-.57-.347z"/>'
      '<path d="M12.001 2C6.478 2 2 6.477 2 12c0 1.986.579 3.937 1.677 5.611L2 22l4.5-1.634A9.955 9.955 0 0 0 12.001 22C17.523 22 22 17.523 22 12S17.523 2 12.001 2zm0 18.166a8.14 8.14 0 0 1-4.15-1.136l-.298-.177-3.017 1.094 1.007-3.03-.194-.311a8.132 8.132 0 0 1-1.245-4.34c0-4.502 3.664-8.166 8.167-8.166 4.502 0 8.166 3.664 8.166 8.166 0 4.503-3.664 8.166-8.166 8.166z"/>',
  'twitter':
      '<path d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z"/>',
  'youtube':
      '<path d="M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.376.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.376-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.6 15.6V8.4l6.4 3.6-6.4 3.6z"/>',
  'linkedin':
      '<path d="M20.447 20.452h-3.554v-5.569c0-1.328-.027-3.037-1.852-3.037-1.853 0-2.136 1.445-2.136 2.939v5.667H9.351V9h3.414v1.561h.046c.477-.9 1.637-1.85 3.37-1.85 3.601 0 4.267 2.37 4.267 5.455v6.286zM5.337 7.433a2.062 2.062 0 1 1 0-4.124 2.062 2.062 0 0 1 0 4.124zM7.114 20.452H3.558V9h3.556v11.452z"/>',
};

const _svgs = <String, String>{
  'sendpulse': '''
<svg viewBox="0 0 36 36" fill="none" xmlns="http://www.w3.org/2000/svg">
<rect width="36" height="36" rx="8" fill="#00A3FF"/>
<path d="M8 18.5L28 9L21.5 28L17 21L8 18.5Z" fill="white"/>
<path d="M17 21L28 9L20.2 20.2L17 21Z" fill="#CBEBFF"/>
</svg>''',
  'indiamart': '''
<svg viewBox="0 0 36 36" fill="none" xmlns="http://www.w3.org/2000/svg">
<rect width="36" height="36" rx="8" fill="#2E3192"/>
<path d="M18 7L23.5 12.5L18 18L12.5 12.5L18 7Z" fill="#E31E24"/>
<path d="M24.5 13.5L30 19L24.5 24.5L19 19L24.5 13.5Z" fill="#00A651"/>
<path d="M18 20L23.5 25.5L18 31L12.5 25.5L18 20Z" fill="#00AEEF"/>
<path d="M11.5 13.5L17 19L11.5 24.5L6 19L11.5 13.5Z" fill="#FDC010"/>
<circle cx="18" cy="19" r="3.2" fill="#FFFFFF"/>
</svg>''',
  'facebook': '''
<svg viewBox="0 0 36 36" fill="none" xmlns="http://www.w3.org/2000/svg">
<circle cx="18" cy="18" r="18" fill="#1877F2"/>
<path d="M23.5 18.5H20.2V29.5H15.8V18.5H13.2V14.8H15.8V12.2C15.8 9.9 17.2 8.5 20.3 8.5H23.5V12.2H21.5C20.6 12.2 20.2 12.6 20.2 13.3V14.8H23.8L23.5 18.5Z" fill="white"/>
</svg>''',
  'instagram': '''
<svg viewBox="0 0 36 36" fill="none" xmlns="http://www.w3.org/2000/svg">
<defs>
<radialGradient id="ig-grad" cx="30%" cy="107%" r="130%">
<stop offset="0%" stop-color="#fdf497"/>
<stop offset="5%" stop-color="#fdf497"/>
<stop offset="45%" stop-color="#fd5949"/>
<stop offset="60%" stop-color="#d6249f"/>
<stop offset="90%" stop-color="#285AEB"/>
</radialGradient>
</defs>
<rect width="36" height="36" rx="9" fill="url(#ig-grad)"/>
<rect x="8.5" y="8.5" width="19" height="19" rx="5.5" stroke="#FFFFFF" stroke-width="2.2" fill="none"/>
<circle cx="18" cy="18" r="4.5" stroke="#FFFFFF" stroke-width="2.2" fill="none"/>
<circle cx="22.8" cy="13.2" r="1.3" fill="#FFFFFF"/>
</svg>''',
  'tally': '''
<svg viewBox="0 0 36 36" fill="none" xmlns="http://www.w3.org/2000/svg">
<rect width="36" height="36" rx="8" fill="#0A2240"/>
<path d="M9 11H27V15H20V26H16V15H9V11Z" fill="#F8B133"/>
<path d="M21 19L26 23L21 27V24H18V22H21V19Z" fill="#00D2B4"/>
</svg>''',
  'whatsapp': '''
<svg viewBox="0 0 36 36" fill="none" xmlns="http://www.w3.org/2000/svg">
<circle cx="18" cy="18" r="18" fill="#25D366"/>
<path fill-rule="evenodd" clip-rule="evenodd" d="M18 7.5C12.2 7.5 7.5 12.2 7.5 18C7.5 20.1 8.1 22 9.1 23.6L8 28L12.6 26.9C14.2 27.9 16 28.5 18 28.5C23.8 28.5 28.5 23.8 28.5 18C28.5 12.2 23.8 7.5 18 7.5ZM23.1 21.4C22.9 22 22 22.5 21.3 22.7C20.8 22.8 20.1 22.9 17.8 21.9C14.8 20.7 12.9 17.7 12.8 17.5C12.6 17.3 11.6 16 11.6 14.6C11.6 13.2 12.3 12.5 12.6 12.2C12.8 12 13.2 11.9 13.5 11.9C13.6 11.9 13.7 11.9 13.8 11.9C14.1 11.9 14.2 12 14.4 12.4C14.6 13 15.2 14.4 15.3 14.5C15.4 14.7 15.4 14.9 15.3 15.1C15.2 15.3 15.1 15.4 15 15.5C14.9 15.7 14.7 15.8 14.6 16C14.4 16.2 14.3 16.3 14.5 16.6C14.7 16.9 15.3 17.9 16.2 18.7C17.3 19.7 18.2 20 18.6 20.2C18.9 20.3 19.2 20.3 19.4 20C19.7 19.7 20 19.2 20.3 18.8C20.5 18.5 20.8 18.5 21.1 18.6C21.4 18.8 23.2 19.7 23.5 19.8C23.8 20 24 20.1 24.1 20.2C24.2 20.4 24.2 21 23.1 21.4Z" fill="white"/>
</svg>''',
  'twitter': '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
<rect width="24" height="24" rx="5.5" fill="#000000"/>
<g transform="translate(5 5) scale(0.5833)">
<path d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z" fill="#FFFFFF"/>
</g>
</svg>''',
  'youtube': '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
<path d="M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.376.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.376-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814z" fill="#FF0000"/>
<path d="M9.6 15.6V8.4l6.4 3.6-6.4 3.6z" fill="#FFFFFF"/>
</svg>''',
  'linkedin': '''
<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
<rect width="24" height="24" rx="4" fill="#0A66C2"/>
<g transform="translate(3 3) scale(0.75)">
<path d="M20.447 20.452h-3.554v-5.569c0-1.328-.027-3.037-1.852-3.037-1.853 0-2.136 1.445-2.136 2.939v5.667H9.351V9h3.414v1.561h.046c.477-.9 1.637-1.85 3.37-1.85 3.601 0 4.267 2.37 4.267 5.455v6.286zM5.337 7.433a2.062 2.062 0 1 1 0-4.124 2.062 2.062 0 0 1 0 4.124zM7.114 20.452H3.558V9h3.556v11.452z" fill="#FFFFFF"/>
</g>
</svg>''',
};
