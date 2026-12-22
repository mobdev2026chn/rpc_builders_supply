import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../widgets/common.dart';
import '../../../../widgets/motion.dart';
import '../../staff_nav.dart';
import '../../widgets/panel_form.dart' show confirmAction;
import '../../widgets/staff_widgets.dart';
import '../hr_models.dart';
import '../hr_repository.dart';
import '../hr_widgets.dart';
import 'face_api.dart';
import 'face_enrollment.dart';

// Face Attendance (mobile only; the face API of routes/faceAttendance.route.js).
//
// My Face: every employee's registration and their shift's selfie / location
// switches. HR and SuperAdmin (the server's `canManageFaces`) also get the
// Selfie Log (the verified selfie behind each punch and break) and Registered
// Faces, where a registration can be reset so the employee registers again.

class FaceAttendanceScreen extends StatefulWidget {
  const FaceAttendanceScreen({super.key, this.initialTab});

  /// 'me', 'logs' or 'faces'.
  final String? initialTab;

  @override
  State<FaceAttendanceScreen> createState() => _FaceAttendanceScreenState();
}

class _FaceAttendanceScreenState extends State<FaceAttendanceScreen> with TickerProviderStateMixin {
  FaceStatus? _status;
  Object? _error;
  TabController? _tabs;
  List<String> _keys = const ['me'];

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _tabs?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final status = await HrRepository.of(context).faceStatus();
      if (!mounted) return;
      final keys = status.canManageFaces ? const ['me', 'logs', 'faces'] : const ['me'];
      if (_tabs == null || keys.length != _keys.length) {
        final wanted = keys.indexOf(widget.initialTab ?? 'me');
        _tabs?.dispose();
        _tabs = TabController(length: keys.length, vsync: this, initialIndex: wanted < 0 ? 0 : wanted);
      }
      setState(() {
        _status = status;
        _keys = keys;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_status == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return RequireAccess(module: ModuleKeys.hr, title: 'Face Attendance', child: _scaffold(context));
  }

  Widget _scaffold(BuildContext context) {
    final status = _status;
    final tabbed = _keys.length > 1;
    String label(String key) => switch (key) {
      'logs' => 'Selfie Log',
      'faces' => 'Registered Faces',
      _ => 'My Face',
    };
    IconData icon(String key) => switch (key) {
      'logs' => Icons.photo_library_outlined,
      'faces' => Icons.groups_outlined,
      _ => Icons.face_retouching_natural_outlined,
    };

    return Scaffold(
      appBar: AppBar(
        title: const LiveTitle(Text('Face Attendance')),
        flexibleSpace: const AppBarSkyline(),
        bottom: tabbed
            ? TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [
                  for (final k in _keys)
                    Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [Icon(icon(k), size: 17), const SizedBox(width: 6), Text(label(k))],
                      ),
                    ),
                ],
              )
            : null,
      ),
      body: status == null
          ? (_error != null ? MessageView.error(_error!, onRetry: _load) : const LoadingView())
          : tabbed
          ? TabBarView(
              controller: _tabs,
              children: [
                _MyFaceTab(status: status, onChanged: _load),
                const _SelfieLogTab(),
                _RegisteredFacesTab(onReset: _load),
              ],
            )
          : _MyFaceTab(status: status, onChanged: _load),
    );
  }
}

// ─── My Face ──────────────────────────────────────────────────────────────────

class _MyFaceTab extends StatelessWidget {
  const _MyFaceTab({required this.status, required this.onChanged});
  final FaceStatus status;
  final Future<void> Function() onChanged;

  Future<void> _register(BuildContext context) async {
    final done = await registerFace(context, HrRepository.of(context));
    if (done) await onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final enrolled = status.enrolled;
    return RefreshIndicator(
      onRefresh: onChanged,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          PanelCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _FacePhoto(url: status.enrollImageUrl, size: 84),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Face Registration',
                            style: AppFonts.panel(size: 16, weight: FontWeight.w700, color: c.textPrimary),
                          ),
                          const SizedBox(height: 6),
                          Pill(enrolled ? 'Registered' : 'Not registered', color: enrolled ? c.success : c.action),
                          if (enrolled) ...[
                            const SizedBox(height: 6),
                            MetaLine(Icons.event_available_outlined, 'Registered ${Fmt.dateTime(status.enrolledAt)}'),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  enrolled
                      ? 'Your face is checked live before every punch in, punch out and break. '
                            'To change it, ask HR to reset your registration.'
                      : 'Register your face once. After that, every punch in, punch out and break '
                            'is checked against it.',
                  style: AppFonts.panel(size: 13, height: 1.45, color: c.textSecondary),
                ),
                if (!enrolled) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => _register(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: c.action,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.face_retouching_natural_outlined, size: 19),
                    label: Text('Register Face', style: AppFonts.panel(size: 14, weight: FontWeight.w600)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          PanelCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PanelSectionTitle('Your Shift'),
                const SizedBox(height: 4),
                InfoRow(
                  'Selfie check',
                  status.allowSelfie ? 'Required for punches and breaks' : 'Not required',
                  icon: Icons.photo_camera_front_outlined,
                ),
                InfoRow(
                  'Location check',
                  status.allowGeolocation ? 'On (branch geofence)' : 'Off',
                  icon: Icons.location_on_outlined,
                ),
              ],
            ),
          ),
          if (!status.allowSelfie) ...[
            const SizedBox(height: 12),
            const NoticeBanner(
              text:
                  "Your shift doesn't ask for a selfie, so punches don't open the camera. "
                  'HR turns it on in HR Settings → Shift Templates → Allow Selfie.',
            ),
          ],
          const SizedBox(height: 12),
          const NoticeBanner(
            icon: Icons.tips_and_updates_outlined,
            text:
                'For a quick match: face a light with no window behind you, hold the phone at arm\'s '
                'length, keep your whole face inside the oval and remove sunglasses or a mask. '
                'Photos of a photo or a screen are refused.',
          ),
        ],
      ),
    );
  }
}

// ─── Selfie Log (HR) ─────────────────────────────────────────────────────────

class _SelfieLogTab extends StatefulWidget {
  const _SelfieLogTab();

  @override
  State<_SelfieLogTab> createState() => _SelfieLogTabState();
}

class _SelfieLogTabState extends State<_SelfieLogTab> with AutomaticKeepAliveClientMixin {
  late DateTimeRange _range;
  String _search = '';
  List<FaceLog>? _rows;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    final today = DateUtils.dateOnly(DateTime.now());
    _range = DateTimeRange(start: today, end: today);
    Future.microtask(_load);
  }

  Future<void> _load() async {
    try {
      final rows = await HrRepository.of(context).faceLogs(from: dateKey(_range.start), to: dateKey(_range.end));
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rows == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final res = await showCompactDateRangePicker(
      context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateUtils.dateOnly(now),
      initialRange: _range,
    );
    if (res == null || !mounted) return;
    final today = DateUtils.dateOnly(now);
    setState(() {
      _range = res.cleared || res.range == null ? DateTimeRange(start: today, end: today) : res.range!;
      _rows = null;
    });
    await _load();
  }

  String get _rangeLabel {
    final a = Fmt.date(_range.start);
    final b = Fmt.date(_range.end);
    return a == b ? a : '$a – $b';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final rows = _rows;
    final shown = rows?.where((r) => r.matches(_search)).toList() ?? const <FaceLog>[];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: Row(
            children: [
              Expanded(
                child: PanelSearchField(
                  hint: 'Search name, ID or action',
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _pickRange,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.calendar_month_outlined, size: 17),
                label: Text(_rangeLabel, style: AppFonts.panel(size: 12.5, weight: FontWeight.w600)),
              ),
            ],
          ),
        ),
        Expanded(
          child: rows == null
              ? (_error != null ? MessageView.error(_error!, onRetry: _load) : const LoadingView())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: shown.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 60),
                            TableEmpty(
                              icon: Icons.photo_library_outlined,
                              title: 'No selfies',
                              message: 'No face-verified punches or breaks for these dates.',
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
                          itemCount: shown.length,
                          itemBuilder: (_, i) => _SelfieLogCard(log: shown[i]),
                        ),
                ),
        ),
      ],
    );
  }
}

class _SelfieLogCard extends StatelessWidget {
  const _SelfieLogCard({required this.log});
  final FaceLog log;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    final distance = log.distance;
    return PanelCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FacePhoto(
            url: log.selfieUrl,
            size: 64,
            onTap: log.selfieUrl.isEmpty
                ? null
                : () => showFacePhoto(context, log.selfieUrl, '${log.employeeName} · ${faceActionLabel(log.action)}'),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  log.employeeName.isEmpty ? '—' : log.employeeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (log.employeeId.isNotEmpty) Pill(log.employeeId, color: const Color(0xFFD46B08), dense: true),
                    Pill(faceActionLabel(log.action), color: faceActionColor(log.action), dense: true),
                  ],
                ),
                const SizedBox(height: 6),
                MetaLine(Icons.schedule_rounded, Fmt.dateTime(log.at)),
                if (distance != null) ...[
                  const SizedBox(height: 3),
                  MetaLine(Icons.verified_user_outlined, 'Face match ${faceMatchPercent(distance)}%', color: c.success),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Colour of an action pill: green in, orange out, gold for breaks.
Color faceActionColor(String action) => switch (action) {
  FaceAction.punchIn => const Color(0xFF16A34A),
  FaceAction.punchOut => const Color(0xFFEA580C),
  _ => const Color(0xFFD97706),
};

/// The distance to the registered face as a closeness score: 0 → 100 %,
/// the 0.50 match limit → 50 %.
int faceMatchPercent(double distance) => ((1 - distance.clamp(0.0, 1.0)) * 100).round();

// ─── Registered Faces (HR) ───────────────────────────────────────────────────

class _RegisteredFacesTab extends StatefulWidget {
  const _RegisteredFacesTab({required this.onReset});

  /// Refreshes My Face, in case HR reset their own registration.
  final Future<void> Function() onReset;

  @override
  State<_RegisteredFacesTab> createState() => _RegisteredFacesTabState();
}

class _RegisteredFacesTabState extends State<_RegisteredFacesTab> with AutomaticKeepAliveClientMixin {
  String _search = '';
  List<FaceEnrollment>? _rows;
  Object? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    try {
      final rows = await HrRepository.of(context).faceEnrollments();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (_rows == null) {
        setState(() => _error = e);
      } else {
        showErrorSnack(context, e);
      }
    }
  }

  bool get _canReset {
    final p = staffPermissions(context, listen: false);
    return p.isSuperAdmin || p.canUpdate(ModuleKeys.hr, HrKeys.attendance);
  }

  Future<void> _reset(FaceEnrollment row) async {
    final who = [row.employeeName, if (row.employeeId.isNotEmpty) '(${row.employeeId})'].join(' ').trim();
    final ok = await confirmAction(
      context,
      title: 'Reset Face Registration',
      message: 'Clear the registered face of $who? They will register again before their next face-checked punch.',
      confirmLabel: 'Reset',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await HrRepository.of(context).resetFace(row.resetKey);
      if (mounted) showSnack(context, 'Face registration cleared for $who.');
    } catch (e) {
      if (mounted) showWebError(context, e, 'Could not reset the face registration.');
    }
    await _load();
    await widget.onReset();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = context.panel;
    final rows = _rows;
    final shown = rows?.where((r) => r.matches(_search)).toList() ?? const <FaceEnrollment>[];
    final canReset = _canReset;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
          child: PanelSearchField(hint: 'Search name or employee ID', onChanged: (v) => setState(() => _search = v)),
        ),
        Expanded(
          child: rows == null
              ? (_error != null ? MessageView.error(_error!, onRetry: _load) : const LoadingView())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: shown.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 60),
                            TableEmpty(
                              icon: Icons.groups_outlined,
                              title: 'No registered faces',
                              message: 'Employees register their face from the punch card or Face Attendance.',
                            ),
                          ],
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final row = shown[i];
                            return PanelCard(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
                              child: Row(
                                children: [
                                  _FacePhoto(
                                    url: row.enrollImageUrl,
                                    size: 56,
                                    onTap: row.enrollImageUrl.isEmpty
                                        ? null
                                        : () => showFacePhoto(context, row.enrollImageUrl, row.employeeName),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          row.employeeName.isEmpty ? '—' : row.employeeName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppFonts.panel(
                                            size: 14,
                                            weight: FontWeight.w700,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                        if (row.employeeId.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Pill(row.employeeId, color: const Color(0xFFD46B08), dense: true),
                                        ],
                                        const SizedBox(height: 5),
                                        MetaLine(
                                          Icons.event_available_outlined,
                                          'Registered ${Fmt.dateTime(row.enrolledAt)}',
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (canReset)
                                    IconButton(
                                      tooltip: 'Reset face',
                                      onPressed: () => _reset(row),
                                      icon: Icon(Icons.restart_alt_rounded, color: c.danger),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
        ),
      ],
    );
  }
}

// ─── Shared ───────────────────────────────────────────────────────────────────

class _FacePhoto extends StatelessWidget {
  const _FacePhoto({required this.url, required this.size, this.onTap});
  final String url;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.panel;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.bgMuted,
          borderRadius: BorderRadius.circular(size * 0.22),
          border: Border.all(color: c.border),
        ),
        child: url.isEmpty
            ? Icon(Icons.face_outlined, size: size * 0.5, color: c.textSubtle)
            : AppNetworkImage(url, fit: BoxFit.cover, placeholderIcon: Icons.face_outlined),
      ),
    );
  }
}

/// A selfie full screen, pinch to zoom.
Future<void> showFacePhoto(BuildContext context, String url, String title) {
  final c = context.panel;
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppFonts.panel(size: 14, weight: FontWeight.w700, color: c.textPrimary),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Flexible(
            child: InteractiveViewer(
              maxScale: 5,
              child: AppNetworkImage(url, fit: BoxFit.contain, placeholderIcon: Icons.face_outlined),
            ),
          ),
        ],
      ),
    ),
  );
}
