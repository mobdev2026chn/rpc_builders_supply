import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import 'motion.dart';

/// Image loader for backend media. Product / banner images are absolute S3
/// URLs, but a failed S3 upload leaves a `data:image/...;base64,` string in
/// the record, so both are supported.
class AppNetworkImage extends StatelessWidget {
  const AppNetworkImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.placeholderIcon = Icons.image_outlined,
    this.background,
    this.iconColor,
  });

  final String? url;
  final BoxFit fit;
  final double? width;
  final double? height;
  final IconData placeholderIcon;
  final Color? background;
  final Color? iconColor;

  static final Map<String, Uint8List> _dataUriCache = {};

  @override
  Widget build(BuildContext context) {
    final resolved = AppConfig.resolveMediaUrl(url);
    if (resolved == null) return _placeholder(context);

    if (resolved.startsWith('data:')) {
      final bytes = _decodeDataUri(resolved);
      if (bytes == null) return _placeholder(context);
      return Image.memory(
        bytes,
        fit: fit,
        width: width,
        height: height,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _placeholder(context),
      );
    }

    return CachedNetworkImage(
      imageUrl: resolved,
      fit: fit,
      width: width,
      height: height,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, _) => _placeholder(context, loading: true),
      errorWidget: (_, _, _) => _placeholder(context),
    );
  }

  static Uint8List? _decodeDataUri(String uri) {
    final cached = _dataUriCache[uri];
    if (cached != null) return cached;
    try {
      final comma = uri.indexOf(',');
      if (comma < 0) return null;
      final bytes = base64Decode(uri.substring(comma + 1));
      if (_dataUriCache.length > 40) _dataUriCache.clear();
      _dataUriCache[uri] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _placeholder(BuildContext context, {bool loading = false}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      color: background ?? scheme.surfaceContainerHighest.withValues(alpha: 0.5),
      alignment: Alignment.center,
      child: loading
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: scheme.outline),
            )
          : Icon(placeholderIcon, size: 28, color: iconColor ?? scheme.outline),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const TruckLoader(),
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(message!, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      ),
    );
  }
}

/// Full-area message with an icon, used for errors and empty lists. The icon
/// is lowered into place with a small bounce, like a load set down by a
/// crane, and the words fade in under it.
class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.iconColor,
  });

  factory MessageView.error(Object error, {VoidCallback? onRetry}) {
    final message = error is ApiException ? error.message : 'Something went wrong. Please try again.';
    final offline = error is ApiException && error.isNetwork;
    return MessageView(
      icon: offline ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
      title: offline ? 'You are offline' : 'Could not load',
      message: message,
      actionLabel: onRetry == null ? null : 'Try again',
      onAction: onRetry,
    );
  }

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = iconColor ?? theme.colorScheme.secondary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: motionDuration(context, 650),
          builder: (context, t, words) {
            final drop = Curves.easeOutBack.transform(const Interval(0, 0.7).transform(t));
            final fade = Curves.easeOut.transform(const Interval(0.35, 1).transform(t));
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  opacity: const Interval(0, 0.3).transform(t),
                  child: Transform.translate(
                    offset: Offset(0, -22 * (1 - drop)),
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(icon, size: 30, color: color),
                    ),
                  ),
                ),
                Opacity(
                  opacity: fade,
                  child: Transform.translate(offset: Offset(0, 8 * (1 - fade)), child: words),
                ),
              ],
            );
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 18),
                ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Colour tones used by status badges (the web uses amber / blue / purple /
/// cyan / indigo / emerald / rose / slate tailwind tones).
enum Tone { amber, blue, purple, cyan, indigo, emerald, rose, slate, orange }

class ToneColors {
  const ToneColors(this.bg, this.fg, this.border);
  final Color bg;
  final Color fg;
  final Color border;

  static ToneColors of(Tone tone, {bool dark = false}) {
    if (dark) {
      final fg = switch (tone) {
        Tone.amber => const Color(0xFFFBBF24),
        Tone.blue => const Color(0xFF60A5FA),
        Tone.purple => const Color(0xFFC084FC),
        Tone.cyan => const Color(0xFF22D3EE),
        Tone.indigo => const Color(0xFF818CF8),
        Tone.emerald => const Color(0xFF34D399),
        Tone.rose => const Color(0xFFFB7185),
        Tone.slate => const Color(0xFF94A3B8),
        Tone.orange => const Color(0xFFFB923C),
      };
      return ToneColors(fg.withValues(alpha: 0.14), fg, fg.withValues(alpha: 0.35));
    }
    return switch (tone) {
      Tone.amber => const ToneColors(Color(0xFFFFFBEB), Color(0xFFB45309), Color(0xFFFDE68A)),
      Tone.blue => const ToneColors(Color(0xFFEFF6FF), Color(0xFF1D4ED8), Color(0xFFBFDBFE)),
      Tone.purple => const ToneColors(Color(0xFFFAF5FF), Color(0xFF7E22CE), Color(0xFFE9D5FF)),
      Tone.cyan => const ToneColors(Color(0xFFECFEFF), Color(0xFF0E7490), Color(0xFFA5F3FC)),
      Tone.indigo => const ToneColors(Color(0xFFEEF2FF), Color(0xFF4338CA), Color(0xFFC7D2FE)),
      Tone.emerald => const ToneColors(Color(0xFFECFDF5), Color(0xFF047857), Color(0xFFA7F3D0)),
      Tone.rose => const ToneColors(Color(0xFFFFF1F2), Color(0xFFBE123C), Color(0xFFFECDD3)),
      Tone.slate => const ToneColors(Color(0xFFF8FAFC), Color(0xFF475569), Color(0xFFE2E8F0)),
      Tone.orange => const ToneColors(Color(0xFFFFF7ED), Color(0xFFC2410C), Color(0xFFFED7AA)),
    };
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.label, required this.tone, this.dense = false, this.icon});

  final String label;
  final Tone tone;
  final bool dense;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = ToneColors.of(tone, dark: dark);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 7 : 9, vertical: dense ? 2.5 : 4),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 11 : 12, color: c.fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: c.fg,
                  fontWeight: FontWeight.w700,
                  fontSize: dense ? 10.5 : 11.5,
                ),
          ),
        ],
      ),
    );
  }
}

/// Shows a snackbar for an error thrown by an API call.
void showErrorSnack(BuildContext context, Object error) {
  final message = error is ApiException ? error.message : 'Something went wrong. Please try again.';
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
