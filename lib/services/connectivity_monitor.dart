import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';

class ConnectivityMonitor {
  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  final void Function(bool isOnline) onConnectivityChanged;
  bool _lastKnownState = true;

  ConnectivityMonitor({required this.onConnectivityChanged});

  /// Check current connectivity state
  Future<bool> checkConnectivity() async {
    final result = await _connectivity.checkConnectivity();
    return _isOnline(result);
  }

  /// Start monitoring connectivity changes
  Future<void> startMonitoring() async {
    // Check initial state
    final result = await _connectivity.checkConnectivity();
    _lastKnownState = _isOnline(result);
    onConnectivityChanged(_lastKnownState);

    // Listen for changes
    _subscription = _connectivity.onConnectivityChanged.listen((result) {
      final isOnline = _isOnline(result);
      // Only notify on actual change
      if (isOnline != _lastKnownState) {
        _lastKnownState = isOnline;
        onConnectivityChanged(isOnline);
      }
    });
  }

  bool _isOnline(List<ConnectivityResult> result) {
    return result.isNotEmpty && !result.contains(ConnectivityResult.none);
  }

  bool get isOnline => _lastKnownState;

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
