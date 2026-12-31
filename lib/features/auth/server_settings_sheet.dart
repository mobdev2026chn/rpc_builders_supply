import 'package:flutter/material.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';

/// Hidden developer sheet (long-press the logo on the sign-in screen) to point
/// the app at a different backend without rebuilding.
Future<void> showServerSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (_) => const _ServerSettingsSheet(),
  );
}

class _ServerSettingsSheet extends StatefulWidget {
  const _ServerSettingsSheet();

  @override
  State<_ServerSettingsSheet> createState() => _ServerSettingsSheetState();
}

class _ServerSettingsSheetState extends State<_ServerSettingsSheet> {
  late final TextEditingController _url = TextEditingController(text: AppConfig.apiBaseUrl);

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      // Scrolls when a tall keyboard leaves too little room.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Server settings',
              style: AppFonts.panel(size: 20, weight: FontWeight.w700, color: const Color(0xFF0F172A)),
            ),
            const SizedBox(height: 6),
            Text(
              'API base URL of the RPC backend (the same value as VITE_BACKEND_API_URL / VITE_PROD_API_URL on the web).',
              style: AppFonts.panel(size: 13, color: const Color(0xFF64748B)),
            ),
            const SizedBox(height: 16),
            // One tap for hosted or local server; any other URL can be typed below.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, url) in const [
                  ('Local (5006)', AppConfig.localApiBaseUrl),
                  ('Production', AppConfig.productionApiBaseUrl),
                  ('Dev', AppConfig.devApiBaseUrl),
                ])
                  ChoiceChip(
                    label: Text('$label · ${Uri.parse(url).host}'),
                    selected: AppConfig.normalize(_url.text) == url,
                    selectedColor: const Color(0x1FEA580C),
                    onSelected: (_) => setState(() => _url.text = url),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _url,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: 'https://your-host/api',
                prefixIcon: Icon(Icons.dns_outlined),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Build default: ${AppConfig.defaultApiBaseUrl}',
              style: AppFonts.panel(size: 12, color: const Color(0xFF94A3B8)),
            ),
            if (AppConfig.normalize(_url.text) == AppConfig.localApiBaseUrl) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFED7AA)),
                ),
                child: Text(
                  'USB phone: run "adb reverse tcp:5006 tcp:5006" so localhost:5006 reaches your PC backend.',
                  style: AppFonts.panel(size: 11.5, color: const Color(0xFF9A3412)),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      await AppConfig.reset();
                      if (context.mounted) {
                        Navigator.pop(context);
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text('Server reset to ${AppConfig.apiBaseUrl}')));
                      }
                    },
                    child: const Text('Reset'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEA580C),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      if (_url.text.trim().isEmpty) return;
                      await AppConfig.save(_url.text);
                      if (context.mounted) {
                        Navigator.pop(context);
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text('Server set to ${AppConfig.apiBaseUrl}')));
                      }
                    },
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
