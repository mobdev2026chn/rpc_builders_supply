import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/rpc_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/uploads.dart';
import '../../../widgets/common.dart';
import '../vendors/module_kit.dart';
import '../widgets/panel_form.dart';
import '../widgets/staff_widgets.dart';
import 'home_api.dart';
import 'website_common.dart';

// Home Page management (Frontend/src/pages/panel/websitemanagement/AdminHome.jsx):
// hero banners, testimonial videos, customer reviews and inquiry numbers.

const _blue = Color(0xFF2563EB);
const _orange = Color(0xFFEA580C);
const _maxBannerBytes = 5 * 1024 * 1024;
const _maxVideoBytes = 50 * 1024 * 1024;
const _videoExtensions = ['mp4', 'mov', 'webm'];

class WebsiteHomeScreen extends StatefulWidget {
  const WebsiteHomeScreen({super.key});

  @override
  State<WebsiteHomeScreen> createState() => _WebsiteHomeScreenState();
}

class _WebsiteHomeScreenState extends State<WebsiteHomeScreen> {
  final _bannersKey = GlobalKey<WebsiteAsyncListState<HeroBanner>>();
  final _videosKey = GlobalKey<WebsiteAsyncListState<TestimonialVideo>>();
  final _reviewsKey = GlobalKey<WebsiteAsyncListState<CustomerReview>>();
  HomeRepository? _repoCache;

  HomeRepository get _repo => _repoCache ??= HomeRepository(context.read<ApiClient>());

  /// Confirm, delete, then show the web's success text and reload.
  Future<void> _remove({
    required String title,
    required String message,
    required String confirmLabel,
    required String success,
    required Future<void> Function() action,
    required GlobalKey<WebsiteAsyncListState> list,
  }) async {
    final ok = await confirmAction(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runAction(context, action, success: success);
    if (done) await list.currentState?.reload();
  }

  // ── Hero banners ──
  Future<void> _openBanner(HeroBanner? banner) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _HeroBannerFormPage(repo: _repo, banner: banner),
      ),
    );
    if (saved == true) await _bannersKey.currentState?.reload();
  }

  Future<void> _deleteBanner(HeroBanner b) => _remove(
    title: 'Remove Banner',
    message: 'Remove "${b.title}"?',
    confirmLabel: 'Remove',
    success: 'Banner "${b.title}" removed successfully.',
    action: () => _repo.deleteHeroBanner(b.id),
    list: _bannersKey,
  );

  // ── Videos ──
  Future<void> _openVideo(TestimonialVideo? video) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _VideoFormPage(repo: _repo, video: video),
      ),
    );
    if (saved == true) await _videosKey.currentState?.reload();
  }

  Future<void> _deleteVideo(TestimonialVideo v) => _remove(
    title: 'Remove Video',
    message: 'Remove video for "${v.customerName}"?',
    confirmLabel: 'Remove',
    success: 'Video from "${v.customerName}" removed successfully.',
    action: () => _repo.deleteTestimonialVideo(v.id),
    list: _videosKey,
  );

  // ── Reviews ──
  Future<void> _openReview(CustomerReview? review) async {
    final saved = await showPanelSheet<bool>(
      context,
      title: review == null ? 'New Customer Review' : 'Edit Review',
      builder: (ctx) => _ReviewForm(repo: _repo, review: review),
    );
    if (saved == true) await _reviewsKey.currentState?.reload();
  }

  Future<void> _deleteReview(CustomerReview r) => _remove(
    title: 'Remove Review',
    message: 'Remove review from ${r.name}?',
    confirmLabel: 'Remove',
    success: 'Review from "${r.name}" removed successfully.',
    action: () => _repo.deleteReview(r.id),
    list: _reviewsKey,
  );

  @override
  Widget build(BuildContext context) {
    final perms = WebsitePerms.of(context, WebsiteSub.home);
    return RequireAccess(
      module: kWebsiteModule,
      submodule: WebsiteSub.home,
      title: 'Home Page Management',
      child: WebsiteTabbedPage(
        title: 'Home Page Management',
        tabs: [
          WebsiteTab(
            label: 'Hero Banners',
            icon: Icons.view_carousel_outlined,
            fabLabel: perms.canCreate ? 'Add Hero Banner' : null,
            onFab: perms.canCreate ? () => _openBanner(null) : null,
            child: _KeepAlive(
              child: WebsiteAsyncList<HeroBanner>(
                key: _bannersKey,
                load: _repo.heroBanners,
                emptyIcon: Icons.view_carousel_outlined,
                emptyTitle: 'No hero banners yet',
                itemBuilder: (context, b, _) => _HeroBannerCard(
                  banner: b,
                  actions: [
                    if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, () => _openBanner(b)),
                    if (perms.canDelete)
                      CardAction(
                        'Delete',
                        Icons.delete_outline_rounded,
                        () => _deleteBanner(b),
                        destructive: true,
                      ),
                  ],
                ),
              ),
            ),
          ),
          WebsiteTab(
            label: 'Testimonial Videos',
            icon: Icons.videocam_outlined,
            fabLabel: perms.canCreate ? 'Add Video Testimonial' : null,
            onFab: perms.canCreate ? () => _openVideo(null) : null,
            child: _KeepAlive(
              child: WebsiteAsyncList<TestimonialVideo>(
                key: _videosKey,
                load: _repo.testimonialVideos,
                emptyIcon: Icons.videocam_off_outlined,
                emptyTitle: 'No video testimonials yet',
                itemBuilder: (context, v, _) => WebsiteItemCard(
                  leading: WebsiteThumb(url: v.videoUrl, icon: Icons.videocam_outlined, size: 64),
                  title: v.customerName,
                  body: v.city.isEmpty
                      ? null
                      : Row(
                          children: [
                            Icon(Icons.location_on_outlined, size: 14, color: context.panel.textMuted),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                v.city,
                                style: AppFonts.panel(size: 12.5, color: context.panel.textMuted),
                              ),
                            ),
                          ],
                        ),
                  actions: [
                    if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, () => _openVideo(v)),
                    if (perms.canDelete)
                      CardAction(
                        'Delete',
                        Icons.delete_outline_rounded,
                        () => _deleteVideo(v),
                        destructive: true,
                      ),
                  ],
                ),
              ),
            ),
          ),
          WebsiteTab(
            label: 'Reviews',
            icon: Icons.reviews_outlined,
            fabLabel: perms.canCreate ? 'Add Review' : null,
            onFab: perms.canCreate ? () => _openReview(null) : null,
            child: _KeepAlive(
              child: WebsiteAsyncList<CustomerReview>(
                key: _reviewsKey,
                load: _repo.reviews,
                emptyIcon: Icons.rate_review_outlined,
                emptyTitle: 'No reviews yet',
                itemBuilder: (context, r, _) => _ReviewCard(
                  review: r,
                  actions: [
                    if (perms.canUpdate) CardAction('Edit', Icons.edit_outlined, () => _openReview(r)),
                    if (perms.canDelete)
                      CardAction(
                        'Delete',
                        Icons.delete_outline_rounded,
                        () => _deleteReview(r),
                        destructive: true,
                      ),
                  ],
                ),
              ),
            ),
          ),
          WebsiteTab(
            label: 'Inquiry Numbers',
            icon: Icons.phone_in_talk_outlined,
            child: _KeepAlive(child: _NumbersTab(repo: _repo, canDelete: perms.canDelete)),
          ),
        ],
      ),
    );
  }
}

Future<void> _copy(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showSnack(context, message);
}

Future<void> _call(BuildContext context, String phone) async {
  await launchUrl(Uri(scheme: 'tel', path: phone));
}

/// Keeps a tab's list (and scroll position) alive while switching tabs.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Hero banners
// ═══════════════════════════════════════════════════════════════════════════

class _HeroBannerCard extends StatelessWidget {
  const _HeroBannerCard({required this.banner, required this.actions});
  final HeroBanner banner;
  final List<CardAction> actions;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final tone = banner.isOrange ? _orange : _blue;
    return PanelCard(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          WebsiteBannerImage(url: banner.image, icon: Icons.view_carousel_outlined),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (banner.eyebrow.isNotEmpty) ...[
                        Pill(banner.eyebrow, color: _orange, dense: true),
                        const SizedBox(height: 6),
                      ],
                      Text(
                        banner.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppFonts.panel(size: 15, weight: FontWeight.w700, color: c.textPrimary),
                      ),
                      if (banner.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          banner.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppFonts.panel(size: 12.5, color: c.textMuted, height: 1.35),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty) WebsiteActionsMenu(actions: actions),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (banner.ctaLabel.isNotEmpty) Pill(banner.ctaLabel, color: tone, dense: true),
                Pill('↗ ${banner.ctaHref}', color: const Color(0xFF7C3AED), dense: true),
                Pill('Theme: ${banner.isOrange ? 'Orange' : 'Blue'}', color: tone, dense: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroBannerFormPage extends StatefulWidget {
  const _HeroBannerFormPage({required this.repo, this.banner});
  final HomeRepository repo;
  final HeroBanner? banner;

  @override
  State<_HeroBannerFormPage> createState() => _HeroBannerFormPageState();
}

class _HeroBannerFormPageState extends State<_HeroBannerFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final _eyebrow = TextEditingController(text: widget.banner?.eyebrow ?? '');
  late final _title = TextEditingController(text: widget.banner?.title ?? '');
  late final _subtitle = TextEditingController(text: widget.banner?.subtitle ?? '');
  late final _ctaLabel = TextEditingController(text: widget.banner?.ctaLabel ?? '');
  late bool _orange = widget.banner?.isOrange ?? false;
  late String _href = widget.banner?.ctaHref ?? '/products';
  late String _existingImage = widget.banner?.image ?? '';
  PickedUpload? _image;
  bool _saving = false;

  bool get _isNew => widget.banner == null;

  @override
  void dispose() {
    _eyebrow.dispose();
    _title.dispose();
    _subtitle.dispose();
    _ctaLabel.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_title.text.isEmpty) {
      showSnack(context, 'Please add a title before saving.');
      return;
    }
    final image = _image;
    if (image == null && _existingImage.isEmpty) {
      showSnack(context, 'Please add an image before saving.');
      return;
    }
    if (image != null) {
      if (!image.isImage) {
        showSnack(context, 'Please upload an image file');
        return;
      }
      if (await image.length() > _maxBannerBytes) {
        if (mounted) showSnack(context, 'Image must be smaller than 5MB');
        return;
      }
    }
    if (!mounted) return;
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => widget.repo.saveHeroBanner(
        id: widget.banner?.id,
        title: _title.text.trim(),
        eyebrow: _eyebrow.text.trim(),
        subtitle: _subtitle.text.trim(),
        orange: _orange,
        ctaLabel: _ctaLabel.text.trim(),
        ctaHref: _href,
        image: image,
      ),
      success: _isNew ? 'Hero banner added successfully!' : 'Hero banner updated successfully!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final links = [
      ...homeBannerLinks.map((o) => o.value),
      if (!homeBannerLinks.any((o) => o.value == _href)) _href,
    ];
    String linkLabel(String v) {
      for (final o in homeBannerLinks) {
        if (o.value == v) return '${o.label}  ($v)';
      }
      return v;
    }

    return PopScope(
      canPop: !_saving,
      child: WebsiteFormPage(
        title: _isNew ? 'New Hero Banner' : 'Edit Hero Banner',
        formKey: _formKey,
        saving: _saving,
        onSubmit: _save,
        children: [
          FormSection(
            title: 'Image *',
            children: [
              if (_image != null)
                _PickedImagePreview(upload: _image!)
              else if (_existingImage.isNotEmpty)
                WebsiteBannerImage(url: _existingImage)
              else
                const HintText('No image selected'),
              SingleImageField(
                label: _image != null || _existingImage.isNotEmpty ? 'Replace Image' : 'Upload Image',
                existingUrl: _existingImage,
                picked: _image,
                onPicked: (f) => setState(() => _image = f),
                onRemoveExisting: () => setState(() => _existingImage = ''),
              ),
              const HintText('Recommended: 1600×700px or wider, landscape. Max 5MB.'),
            ],
          ),
          PanelCard(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                  PanelTextField(
                    controller: _eyebrow,
                    label: 'Eyebrow (small label above title)',
                    hint: 'e.g. Premium Cement',
                  ),
                  PanelTextField(
                    controller: _title,
                    label: 'Title *',
                    hint: 'e.g. Strong Foundations Start Here',
                  ),
                  PanelTextField(controller: _subtitle, label: 'Subtitle', hint: 'Enter subtitle', maxLines: 2),
                  PanelDropdown<bool>(
                    label: 'Theme (Button & Overlay Color)',
                    value: _orange,
                    items: const [false, true],
                    itemLabel: (o) => o ? '● Safety (Orange)' : '● Brand (Blue)',
                    onChanged: _saving ? null : (v) => setState(() => _orange = v ?? false),
                  ),
                  PanelTextField(controller: _ctaLabel, label: 'Button Label', hint: 'e.g. Shop Materials'),
                  PanelDropdown<String>(
                    label: 'Button Target Route / Page',
                    value: _href,
                    items: links,
                    itemLabel: linkLabel,
                    icon: Icons.link_rounded,
                    onChanged: _saving ? null : (v) => setState(() => _href = v ?? '/products'),
                  ),
                  const HintText(
                    'Select the website page to navigate to when the user clicks the banner CTA button',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Preview of a newly picked image (FilePickField only shows its name).
class _PickedImagePreview extends StatelessWidget {
  const _PickedImagePreview({required this.upload});
  final PickedUpload upload;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: 16 / 7,
        child: FutureBuilder(
          future: upload.file.readAsBytes(),
          builder: (context, snap) {
            final bytes = snap.data;
            if (bytes == null) {
              return Container(
                color: c.bgMuted,
                alignment: Alignment.center,
                child: const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              );
            }
            return Image.memory(
              bytes,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                color: c.bgMuted,
                child: Icon(Icons.broken_image_outlined, color: c.textMuted),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Testimonial videos
// ═══════════════════════════════════════════════════════════════════════════

class _VideoFormPage extends StatefulWidget {
  const _VideoFormPage({required this.repo, this.video});
  final HomeRepository repo;
  final TestimonialVideo? video;

  @override
  State<_VideoFormPage> createState() => _VideoFormPageState();
}

class _VideoFormPageState extends State<_VideoFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.video?.customerName ?? '');
  late final _city = TextEditingController(text: widget.video?.city ?? '');
  PickedUpload? _file;
  bool _saving = false;

  bool get _isNew => widget.video == null;

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_name.text.trim().isEmpty) {
      showSnack(context, 'Please add a customer name before saving.');
      return;
    }
    final file = _file;
    if (file == null && (_isNew || widget.video!.videoUrl.isEmpty)) {
      showSnack(context, 'Please upload a video file before saving.');
      return;
    }
    if (file != null) {
      if (!_videoExtensions.contains(file.extension)) {
        showSnack(context, 'Please upload a video file');
        return;
      }
      if (await file.length() > _maxVideoBytes) {
        if (mounted) showSnack(context, 'Video is larger than 50MB — please upload a smaller clip.');
        return;
      }
    }
    if (!mounted) return;
    setState(() => _saving = true);
    final ok = await runAction(
      context,
      () => widget.repo.saveTestimonialVideo(
        id: widget.video?.id,
        customerName: _name.text.trim(),
        city: _city.text.trim(),
        video: file,
      ),
      success: _isNew ? 'Video testimonial added!' : 'Video testimonial updated!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: WebsiteFormPage(
        title: _isNew ? 'New Video Testimonial' : 'Edit Video Testimonial',
        formKey: _formKey,
        saving: _saving,
        onSubmit: _save,
        children: [
          FormSection(
            title: 'Upload Video Clip *',
            children: [
              _VideoPickField(
                existingUrl: widget.video?.videoUrl ?? '',
                existingName: widget.video?.fileName ?? '',
                picked: _file,
                enabled: !_saving,
                onPicked: (f) => setState(() => _file = f),
              ),
              const HintText('MP4, up to 50MB. Portrait clips work best.'),
            ],
          ),
          PanelCard(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                PanelTextField(controller: _name, label: 'Customer Name *', hint: 'Enter customer name'),
                PanelTextField(controller: _city, label: 'City', hint: 'Enter city'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks one video from the gallery, the camera or device storage.
/// (Playback is not available in the app; the clip is shown by name.)
class _VideoPickField extends StatelessWidget {
  const _VideoPickField({
    required this.existingUrl,
    required this.existingName,
    required this.picked,
    required this.onPicked,
    this.enabled = true,
  });

  final String existingUrl;
  final String existingName;
  final PickedUpload? picked;
  final ValueChanged<PickedUpload?> onPicked;
  final bool enabled;

  Future<void> _pick(BuildContext context, {ImageSource? source}) async {
    try {
      PickedUpload? file;
      if (source != null) {
        final x = await ImagePicker().pickVideo(source: source, maxDuration: const Duration(minutes: 3));
        if (x != null) file = PickedUpload(x);
      } else {
        final files = await pickDocuments(extensions: _videoExtensions);
        if (files.isNotEmpty) file = files.first;
      }
      if (file != null) onPicked(file);
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not open the picker: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final hasNew = picked != null;
    final hasExisting = existingUrl.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bgMuted,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: hasNew ? c.action : c.borderSubtle),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: (hasNew || hasExisting ? c.action : c.textMuted).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  hasNew || hasExisting ? Icons.play_circle_outline_rounded : Icons.videocam_outlined,
                  color: hasNew || hasExisting ? c.action : c.textMuted,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasNew
                          ? 'New clip selected'
                          : hasExisting
                          ? 'Current clip'
                          : 'No video selected',
                      style: AppFonts.panel(size: 13.5, weight: FontWeight.w700, color: c.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasNew ? picked!.name : (hasExisting ? existingName : 'Choose a clip to upload'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppFonts.mono(size: 11, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              if (hasNew)
                IconButton(
                  tooltip: 'Remove',
                  onPressed: enabled ? () => onPicked(null) : null,
                  icon: Icon(Icons.close_rounded, color: c.danger),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: enabled ? () => _pick(context, source: ImageSource.gallery) : null,
              icon: const Icon(Icons.video_library_outlined, size: 18),
              label: Text(hasNew || hasExisting ? 'Replace from gallery' : 'Gallery'),
            ),
            OutlinedButton.icon(
              onPressed: enabled ? () => _pick(context, source: ImageSource.camera) : null,
              icon: const Icon(Icons.videocam_outlined, size: 18),
              label: const Text('Record'),
            ),
            OutlinedButton.icon(
              onPressed: enabled ? () => _pick(context) : null,
              icon: const Icon(Icons.attach_file_rounded, size: 18),
              label: const Text('File'),
            ),
          ],
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Reviews
// ═══════════════════════════════════════════════════════════════════════════

class _Stars extends StatelessWidget {
  const _Stars({required this.rating, this.size = 16, this.onChanged});
  final int rating;
  final double size;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFF59E0B);
    final muted = context.panel.border;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          onChanged == null
              ? Icon(
                  i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: size,
                  color: i <= rating ? gold : muted,
                )
              : IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '$i star${i == 1 ? '' : 's'}',
                  onPressed: () => onChanged!(i),
                  icon: Icon(
                    i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: size,
                    color: i <= rating ? gold : muted,
                  ),
                ),
      ],
    );
  }
}

/// A review card as on the web: avatar, name, "role · location", the
/// (read-only) rating and the quote, clamped to 4 lines with "more".
class _ReviewCard extends StatefulWidget {
  const _ReviewCard({required this.review, required this.actions});
  final CustomerReview review;
  final List<CardAction> actions;

  @override
  State<_ReviewCard> createState() => _ReviewCardState();
}

class _ReviewCardState extends State<_ReviewCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final r = widget.review;
    final meta = '${r.role.isEmpty ? 'Customer' : r.role}${r.location.isNotEmpty ? ' · ${r.location}' : ''}';
    final style = AppFonts.panel(size: 13, color: c.textSecondary, height: 1.45).copyWith(fontStyle: FontStyle.italic);
    final quote = '"${r.quote}"';
    return WebsiteItemCard(
      leading: _Avatar(name: r.name, url: r.avatar),
      title: r.name,
      subtitle: meta,
      actions: widget.actions,
      pills: [_Stars(rating: r.rating, size: 15)],
      body: LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            text: TextSpan(text: quote, style: style),
            maxLines: 4,
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: box.maxWidth);
          final overflows = painter.didExceedMaxLines;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                quote,
                maxLines: _expanded ? null : 4,
                overflow: _expanded ? null : TextOverflow.ellipsis,
                style: style,
              ),
              if (overflows && !_expanded)
                InkWell(
                  onTap: () => setState(() => _expanded = true),
                  child: Text('more', style: AppFonts.panel(size: 12.5, weight: FontWeight.w600, color: c.action)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.name, required this.url});
  final String name;
  final String url;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return Container(
      width: 46,
      height: 46,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.actionSoft,
        border: Border.all(color: c.actionBorder),
      ),
      child: url.isNotEmpty
          ? AppNetworkImage(url, fit: BoxFit.cover, placeholderIcon: Icons.person_outline_rounded)
          : Center(
              child: Text(
                (name.isEmpty ? 'C' : name)[0].toUpperCase(),
                style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.action),
              ),
            ),
    );
  }
}

class _ReviewForm extends StatefulWidget {
  const _ReviewForm({required this.repo, this.review});
  final HomeRepository repo;
  final CustomerReview? review;

  @override
  State<_ReviewForm> createState() => _ReviewFormState();
}

class _ReviewFormState extends State<_ReviewForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.review?.name ?? '');
  late final _location = TextEditingController(text: widget.review?.location ?? 'Erode');
  late final _quote = TextEditingController(text: widget.review?.quote ?? '');
  late String _role = widget.review?.role ?? 'Contractor';
  late int _rating = widget.review?.rating ?? 5;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _quote.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.isEmpty || _quote.text.isEmpty) {
      showSnack(context, 'Please add a customer name and a review before saving.');
      return;
    }
    setState(() => _saving = true);
    final isNew = widget.review == null;
    final ok = await runAction(
      context,
      () => widget.repo.saveReview(
        id: widget.review?.id,
        name: _name.text.trim(),
        role: _role,
        location: _location.text.trim(),
        rating: _rating,
        quote: _quote.text.trim(),
        avatar: widget.review?.avatar ?? '',
      ),
      success: isNew ? 'Customer review added!' : 'Customer review updated!',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final roles = [...homeReviewRoles, if (!homeReviewRoles.contains(_role)) _role];
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTextField(
            controller: _name,
            label: 'Customer Name *',
            hint: 'e.g. R. Senthil Kumar',
          ),
          const SizedBox(height: 12),
          PanelDropdown<String>(
            label: 'Role',
            value: _role,
            items: roles,
            onChanged: _saving ? null : (v) => setState(() => _role = v ?? 'Contractor'),
          ),
          const SizedBox(height: 12),
          PanelTextField(
            controller: _location,
            label: 'Location',
            hint: 'e.g. Erode, Tamil Nadu',
          ),
          const SizedBox(height: 12),
          Text(
            'Rating (1-5)',
            style: AppFonts.panel(size: 13, weight: FontWeight.w600, color: c.textSecondary),
          ),
          _Stars(rating: _rating, size: 28, onChanged: _saving ? null : (v) => setState(() => _rating = v)),
          const SizedBox(height: 8),
          PanelTextField(
            controller: _quote,
            label: 'Review Quote *',
            hint: 'What does the customer say about RPC Builders Supply?',
            maxLines: 4,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: c.action,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                  )
                : const Icon(Icons.check_rounded, size: 20),
            label: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Inquiry (quest) numbers
// ═══════════════════════════════════════════════════════════════════════════

/// The web's received time: `toLocaleDateString('en-IN', {day: '2-digit',
/// month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit'})`.
String questNumberDate(DateTime? d) {
  if (d == null) return '—';
  return DateFormat('dd MMM yyyy, hh:mm a').format(d).replaceAll('AM', 'am').replaceAll('PM', 'pm');
}

/// The Inquiry Numbers search: phone contains the trimmed, lower-cased text.
List<QuestNumberEntry> filterQuestNumbers(List<QuestNumberEntry> all, String query) {
  final q = query.toLowerCase().trim();
  if (query.isEmpty) return all;
  return all.where((n) => n.phone.toLowerCase().contains(q)).toList();
}

/// Inquiry Numbers tab (web `jOe`): Total Numbers Collected / Received Today,
/// search, Copy All Numbers and the numbers table (10 per page).
class _NumbersTab extends StatefulWidget {
  const _NumbersTab({required this.repo, required this.canDelete});
  final HomeRepository repo;
  final bool canDelete;

  @override
  State<_NumbersTab> createState() => _NumbersTabState();
}

class _NumbersTabState extends State<_NumbersTab> {
  static const _pageSize = 10;
  List<QuestNumberEntry>? _all;
  Object? _error;
  bool _loading = true;
  String _query = '';
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final list = await widget.repo.questNumbers();
      if (!mounted) return;
      setState(() {
        _all = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_all != null) {
        showErrorSnack(context, e);
      } else {
        setState(() => _error = e);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _delete(QuestNumberEntry n) async {
    final ok = await confirmAction(
      context,
      title: 'Remove Number',
      message: 'Delete ${n.phone}?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final done = await runAction(
      context,
      () => widget.repo.deleteQuestNumber(n.id),
      success: 'Contact number "${n.phone}" removed successfully.',
    );
    if (done) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    if (all == null) {
      return _loading ? const LoadingView() : MessageView.error(_error ?? 'Error', onRetry: _load);
    }
    final c = context.panel;
    final today = all.where((n) => n.isToday).length;
    final visible = filterQuestNumbers(all, _query);
    final pages = (visible.length / _pageSize).ceil();
    final page = pages == 0 ? 0 : _page.clamp(0, pages - 1);
    final rows = visible.skip(page * _pageSize).take(_pageSize).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
        children: [
          Row(
            children: [
              Expanded(
                child: KpiTile(
                  label: 'Total Numbers Collected',
                  value: '${all.length}',
                  icon: RpcIcons.call,
                  color: c.action,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: KpiTile(
                  label: 'Received Today',
                  value: '$today',
                  icon: Icons.check_circle_outline_rounded,
                  color: c.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          PanelSearchField(
            hint: 'Search by phone number...',
            onChanged: (v) => setState(() {
              _query = v;
              _page = 0;
            }),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: all.isEmpty
                ? null
                : () => _copy(
                    context,
                    all.map((n) => n.phone).where((p) => p.isNotEmpty).join('\n'),
                    'Copied ${all.length} numbers to clipboard!',
                  ),
            icon: const Icon(Icons.copy_all_rounded, size: 18),
            label: const Text('Copy All Numbers'),
          ),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            const PanelCard(child: InlineEmpty('No inquiry contact numbers yet'))
          else
            for (var i = 0; i < rows.length; i++) ...[
              _NumberCard(
                serial: i + 1,
                entry: rows[i],
                onDelete: widget.canDelete ? () => _delete(rows[i]) : null,
              ),
              const SizedBox(height: 8),
            ],
          if (visible.isNotEmpty)
            Row(
              children: [
                Expanded(
                  child: Text('Total ${visible.length} numbers', style: AppFonts.panel(size: 12, color: c.textMuted)),
                ),
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Text('${page + 1} / $pages', style: AppFonts.panel(size: 12.5, color: c.textSecondary)),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// One row of the numbers table: #, the phone (tap to call, copy) and the
/// received date & time, with Delete.
class _NumberCard extends StatelessWidget {
  const _NumberCard({required this.serial, required this.entry, this.onDelete});
  final int serial;
  final QuestNumberEntry entry;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text('$serial', style: AppFonts.panel(size: 12, weight: FontWeight.w500, color: c.textMuted)),
          ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: c.actionSoft, borderRadius: BorderRadius.circular(8)),
            child: Icon(RpcIcons.call, size: 17, color: c.action),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: entry.phone.isEmpty ? null : () => _call(context, entry.phone),
                  child: Text(
                    entry.phone.isEmpty ? '—' : entry.phone,
                    style: AppFonts.panel(size: 15, weight: FontWeight.w600, color: c.textPrimary),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  questNumberDate(entry.createdAt),
                  style: AppFonts.panel(size: 11.5, color: c.textMuted),
                ),
              ],
            ),
          ),
          if (entry.phone.isNotEmpty)
            IconButton(
              tooltip: 'Copy Phone Number',
              visualDensity: VisualDensity.compact,
              onPressed: () => _copy(context, entry.phone, 'Copied ${entry.phone} to clipboard!'),
              icon: Icon(Icons.copy_rounded, size: 19, color: c.textMuted),
            ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Delete',
              visualDensity: VisualDensity.compact,
              onPressed: onDelete,
              icon: Icon(Icons.delete_outline_rounded, size: 20, color: c.danger),
            ),
        ],
      ),
    );
  }
}
