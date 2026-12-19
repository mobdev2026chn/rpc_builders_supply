import 'package:flutter/material.dart';

import 'common.dart';

/// Loads data with [load] and renders loading / error / data states.
/// The builder receives a `reload` callback for pull-to-refresh and for
/// refreshing after a mutation.
class AsyncBuilder<T> extends StatefulWidget {
  const AsyncBuilder({
    super.key,
    required this.load,
    required this.builder,
    this.loading,
    this.frame,
  });

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  final Widget? loading;

  /// Wraps the loading and error views, e.g. in a Scaffold with an AppBar
  /// when [builder] returns its own Scaffold (keeps the back button).
  final Widget Function(Widget child)? frame;

  @override
  State<AsyncBuilder<T>> createState() => AsyncBuilderState<T>();
}

class AsyncBuilderState<T> extends State<AsyncBuilder<T>> {
  T? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> reload() => _run(keepData: true);

  Future<void> _run({bool keepData = false}) async {
    setState(() {
      _loading = true;
      if (!keepData) _error = null;
    });
    try {
      final data = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
      if (keepData && _data != null) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data != null) return widget.builder(context, data, reload);
    final frame = widget.frame ?? (Widget child) => child;
    if (_loading) return widget.loading ?? frame(const LoadingView());
    return frame(MessageView.error(_error ?? 'Error', onRetry: () => _run()));
  }
}
