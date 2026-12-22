import 'package:flutter/material.dart';

/// Loads a Dart `deferred as` library on demand (TDS-36) while showing a
/// loading indicator on first visit, caching completion so subsequent builds
/// render synchronously with no flicker, and offering a retry button on error.
class DeferredScreenLoader extends StatefulWidget {
  const DeferredScreenLoader({
    super.key,
    required this.libraryKey,
    required this.loadLibrary,
    required this.builder,
  });

  /// Stable identifier for the deferred library (used to cache load status).
  final Object libraryKey;

  /// Typically `some_deferred_lib.loadLibrary`.
  final Future<void> Function() loadLibrary;

  /// Builds the screen once [loadLibrary] has completed.
  final WidgetBuilder builder;

  static final Set<Object> _loaded = <Object>{};
  static final Map<Object, Future<void>> _inFlight = <Object, Future<void>>{};

  /// Clears cached load state (tests only).
  @visibleForTesting
  static void resetCacheForTest() {
    _loaded.clear();
    _inFlight.clear();
  }

  @override
  State<DeferredScreenLoader> createState() => _DeferredScreenLoaderState();
}

class _DeferredScreenLoaderState extends State<DeferredScreenLoader> {
  Object? _error;

  @override
  void initState() {
    super.initState();
    _ensureLoaded();
  }

  @override
  void didUpdateWidget(covariant DeferredScreenLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.libraryKey != widget.libraryKey) {
      _error = null;
      _ensureLoaded();
    }
  }

  void _ensureLoaded() {
    final key = widget.libraryKey;
    if (DeferredScreenLoader._loaded.contains(key)) return;
    final future = DeferredScreenLoader._inFlight.putIfAbsent(
      key,
      () => widget.loadLibrary(),
    );
    future.then((_) {
      DeferredScreenLoader._loaded.add(key);
      DeferredScreenLoader._inFlight.remove(key);
      if (mounted && widget.libraryKey == key) {
        setState(() => _error = null);
      }
    }).catchError((Object err) {
      DeferredScreenLoader._inFlight.remove(key);
      if (mounted && widget.libraryKey == key) {
        setState(() => _error = err);
      }
    });
  }

  void _retry() {
    setState(() => _error = null);
    _ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    if (DeferredScreenLoader._loaded.contains(widget.libraryKey)) {
      return widget.builder(context);
    }
    if (_error != null) {
      final theme = Theme.of(context);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded,
                  size: 40, color: theme.colorScheme.error),
              const SizedBox(height: 12),
              Text(
                'تعذر تحميل الصفحة. تأكد من الاتصال وحاول مرة أخرى.',
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _retry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
    }
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 12),
          Text('جارٍ تحميل الصفحة…'),
        ],
      ),
    );
  }
}
