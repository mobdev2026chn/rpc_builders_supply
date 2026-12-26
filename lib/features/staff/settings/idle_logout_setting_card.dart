import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../state/idle_logout_controller.dart';
import '../../../widgets/common.dart';
import '../widgets/staff_widgets.dart';
import 'settings_repository.dart';
import 'settings_widgets.dart';

/// System Settings -> Configurations -> Security & Roles:
/// Employee Idle Auto-Logout with dynamic daily limit (SuperAdmin only).
class IdleLogoutSettingCard extends StatefulWidget {
  const IdleLogoutSettingCard({super.key});

  @override
  State<IdleLogoutSettingCard> createState() => _IdleLogoutSettingCardState();
}

class _IdleLogoutSettingCardState extends State<IdleLogoutSettingCard> {
  late final SettingsRepository _repo = SettingsRepository.of(context);

  bool _loaded = false;
  bool _started = false;
  bool _saving = false;
  Object? _error;

  bool _enabled = false;
  late final TextEditingController _timeout = TextEditingController(text: '15');
  late final TextEditingController _warning = TextEditingController(text: '30');
  late final TextEditingController _limit = TextEditingController(text: '5');

  @override
  void dispose() {
    _timeout.dispose();
    _warning.dispose();
    _limit.dispose();
    super.dispose();
  }

  int _parseInt(String text, {required int fallback, required int min, required int max}) {
    final n = int.tryParse(text.trim());
    if (n == null || n <= 0) return fallback;
    return n.clamp(min, max);
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final raw = await _repo.crm();
      if (!mounted) return;
      final cfg = IdleLogoutConfig.fromJson(raw);
      setState(() {
        _enabled = cfg.enabled;
        _timeout.text = '${cfg.timeoutMinutes}';
        _warning.text = '${cfg.warningSeconds}';
        _limit.text = '${cfg.dailyLimit}';
        _loaded = true;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _save() async {
    final cfg = IdleLogoutConfig(
      enabled: _enabled,
      timeoutMinutes: _parseInt(_timeout.text, fallback: 15, min: 1, max: 1440),
      warningSeconds: _parseInt(_warning.text, fallback: 30, min: 5, max: 600),
      dailyLimit: _parseInt(_limit.text, fallback: 5, min: 1, max: 100),
    );
    setState(() {
      _saving = true;
      _timeout.text = '${cfg.timeoutMinutes}';
      _warning.text = '${cfg.warningSeconds}';
      _limit.text = '${cfg.dailyLimit}';
    });
    try {
      await _repo.saveCrm(cfg.toJson());
      if (!mounted) return;
      showSnack(context, 'Idle auto-logout settings saved.');
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!staffPermissions(context).isSuperAdmin) return const SizedBox.shrink();
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
    final c = context.panel;
    final warningVal = _parseInt(_warning.text, fallback: 30, min: 5, max: 600);
    final limitVal = _parseInt(_limit.text, fallback: 5, min: 1, max: 100);

    return PanelCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SettingsSubheading('Employee Idle Auto-Logout', icon: Icons.lock_outline_rounded, color: c.action),
              ),
              if (_loaded)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.action,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save_outlined, size: 16),
                  label: const Text('Save'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!_loaded && _error != null)
            MessageView.error(_error!, onRetry: _load)
          else if (!_loaded)
            const Padding(padding: EdgeInsets.all(20), child: LoadingView())
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Enable Idle Auto-Logout',
                        style: AppFonts.panel(size: 14, weight: FontWeight.w600, color: c.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Automatically logs out inactive Sales & Purchase employee sessions after the configured time, '
                        'up to the daily limit. Once the limit is reached, an unlock OTP is sent to SuperAdmin login.',
                        style: AppFonts.panel(size: 12.5, height: 1.4, color: c.textMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch.adaptive(
                  value: _enabled,
                  activeThumbColor: c.action,
                  onChanged: _saving ? null : (v) => setState(() => _enabled = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _numField(
              c,
              controller: _timeout,
              label: 'Idle Timeout Limit (Minutes)',
              suffix: 'min',
              help: 'Inactivity duration before the self-timer warning modal appears.',
            ),
            const SizedBox(height: 10),
            _numField(
              c,
              controller: _warning,
              label: 'Self-Timer Countdown (Seconds)',
              suffix: 'sec',
              help: 'Employee must tap "I\'m Back" during this countdown to cancel logout.',
            ),
            const SizedBox(height: 10),
            _numField(
              c,
              controller: _limit,
              label: 'Daily Auto-Logout Limit',
              suffix: 'times / day',
              help: 'Maximum automatic idle logouts per employee per day (resets daily).',
            ),
            const SizedBox(height: 12),
            SettingsBanner(
              _enabled
                  ? 'Active (Sales & Purchase only): Inactive employees are warned for ${warningVal}s and '
                      'auto-logged out up to $limitVal time${limitVal == 1 ? '' : 's'} per day; '
                      'reaching the limit sends an unlock OTP to SuperAdmin.'
                  : 'Disabled: Employee sessions remain active regardless of screen inactivity.',
              icon: _enabled ? Icons.schedule_rounded : Icons.info_outline_rounded,
              color: _enabled ? c.warning : c.info,
            ),
          ],
        ],
      ),
    );
  }

  Widget _numField(
    PanelColors c, {
    required TextEditingController controller,
    required String label,
    required String suffix,
    required String help,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: AppFonts.mono(size: 14, color: c.textPrimary),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: label,
            suffixText: suffix,
            suffixStyle: AppFonts.panel(size: 12, color: c.textMuted),
          ),
        ),
        const SizedBox(height: 4),
        Text(help, style: AppFonts.panel(size: 11, color: c.textMuted)),
      ],
    );
  }
}
