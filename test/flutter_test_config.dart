import 'dart:async';

import 'package:rpc_builders_supply/widgets/motion.dart';

/// Runs before every test file. The app bar's live dot and skyline move
/// forever, which would keep `pumpAndSettle` from ever settling, so tests
/// show them still.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AmbientMotion.enabled = false;
  await testMain();
}
