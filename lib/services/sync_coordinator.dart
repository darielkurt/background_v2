import 'dart:async';
import 'package:flutter/widgets.dart';
import '../models/sync_task.dart';
import '../models/task_queue.dart';
import 'background_service.dart';
import 'connectivity_monitor.dart';
import 'notification_manager.dart';
import 'task_processor.dart';
import 'task_queue_storage.dart';
import 'watchdog_service.dart';

/// Central coordinator for foreground/background task processing
class SyncCoordinator with WidgetsBindingObserver {
  static SyncCoordinator? _instance;
  static SyncCoordinator get instance => _instance ??= SyncCoordinator._();

  SyncCoordinator._();

  final List<StreamSubscription> _subscriptions = [];
  ConnectivityMonitor? _connectivityMonitor;
  NotificationManager? _notificationManager;
  TaskProcessor? _foregroundProcessor;

  bool _isInitialized = false;
  bool _isAppInForeground = true;
  bool _isOnline = true;

  // Callbacks for UI updates
  void Function(TaskQueue queue)? onQueueUpdated;
  void Function(String event, Map<String, dynamic>? data)? onEvent;
  void Function(bool isOnline)? onConnectivityChanged;

  /// Initialize the coordinator (call once at app startup)
  Future<void> initialize() async {
    if (_isInitialized) return;

    // Initialize background service
    await BackgroundServiceManager.initialize();

    // Initialize watchdog service (for submit & forget scenario)
    await WatchdogService.initialize();

    // Initialize notification manager for foreground
    _notificationManager = NotificationManager();
    await _notificationManager!.initialize();

    // Initialize connectivity monitor
    _connectivityMonitor = ConnectivityMonitor(
      onConnectivityChanged: _handleConnectivityChange,
    );
    await _connectivityMonitor!.startMonitoring();
    _isOnline = _connectivityMonitor!.isOnline;

    // Listen for background service events
    _setupBackgroundListeners();

    // Observe app lifecycle
    WidgetsBinding.instance.addObserver(this);

    // Check if there's pending work from a previous session
    await _checkPendingWorkOnStartup();

    _isInitialized = true;
  }

  /// Check for pending work when app starts (handles submit & forget scenario)
  Future<void> _checkPendingWorkOnStartup() async {
    final queue = await TaskQueueStorage.load();

    // Recover any tasks stuck in inProgress (app was killed mid-task)
    int recoveredCount = 0;
    for (final task in queue.tasks) {
      if (task.status == TaskStatus.inProgress) {
        // For tasks with files that may have been partially uploaded,
        // mark as failed to avoid duplicate uploads
        if (task.filePath != null) {
          task.status = TaskStatus.failed;
          task.error = 'App was terminated mid-processing';
        } else {
          // API-only tasks are idempotent, safe to retry
          task.status = TaskStatus.pending;
        }
        recoveredCount++;
      }
    }

    if (recoveredCount > 0) {
      await TaskQueueStorage.save(queue);
      _notifyEvent('recoveredStuckTasks', {'count': recoveredCount});
    }

    if (queue.hasWork && _isOnline) {
      _notifyEvent('resumingPendingWork', {'pending': queue.pendingCount});
      // App is starting in foreground, so start foreground processing
      if (_isAppInForeground) {
        await _startForegroundProcessing();
      }
    }
  }

  /// Call this when app is launched from notification to ensure foreground takeover
  Future<void> handleNotificationLaunch() async {
    // Tell background service to pause (if running)
    BackgroundServiceManager.pauseProcessing();

    // Small delay to let background finish current operation
    await Future.delayed(const Duration(milliseconds: 300));

    // Cancel any progress notification since we're showing UI
    await _notificationManager?.cancelProgress();

    // Start foreground processing if there's work
    final queue = await TaskQueueStorage.load();
    if (queue.hasWork) {
      await _startForegroundProcessing();
    }
  }

  void _setupBackgroundListeners() {
    _subscriptions.add(
      BackgroundServiceManager.on('taskStarted').listen((data) {
        _notifyEvent('taskStarted', data);
        _refreshQueue();
      }),
    );

    _subscriptions.add(
      BackgroundServiceManager.on('taskCompleted').listen((data) {
        _notifyEvent('taskCompleted', data);
        _refreshQueue();
      }),
    );

    _subscriptions.add(
      BackgroundServiceManager.on('taskFailed').listen((data) {
        _notifyEvent('taskFailed', data);
        _refreshQueue();
      }),
    );

    _subscriptions.add(
      BackgroundServiceManager.on('allTasksComplete').listen((data) {
        _notifyEvent('allTasksComplete', data);
        _refreshQueue();
      }),
    );

    _subscriptions.add(
      BackgroundServiceManager.on('waitingForNetwork').listen((data) {
        _notifyEvent('waitingForNetwork', data);
      }),
    );

    _subscriptions.add(
      BackgroundServiceManager.on('connectivityChanged').listen((data) {
        final isOnline = data?['isOnline'] as bool? ?? false;
        _handleConnectivityChange(isOnline);
      }),
    );
  }

  void _handleConnectivityChange(bool isOnline) {
    _isOnline = isOnline;
    onConnectivityChanged?.call(isOnline);

    if (isOnline && _isAppInForeground) {
      // Resume foreground processing if we have pending tasks
      _checkAndStartForegroundProcessing();
    }
  }

  Future<void> _checkAndStartForegroundProcessing() async {
    final queue = await TaskQueueStorage.load();
    if (queue.hasWork && _isOnline) {
      await _startForegroundProcessing();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _handleAppForeground();
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
        _handleAppBackground();
        break;
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        // App may be terminated, let background handle it
        _handleAppBackground();
        break;
    }
  }

  Future<void> _handleAppForeground() async {
    if (_isAppInForeground) return;
    _isAppInForeground = true;

    _notifyEvent('appForeground', null);

    // Tell background to pause
    BackgroundServiceManager.pauseProcessing();

    // Small delay to let background finish current operation
    await Future.delayed(const Duration(milliseconds: 500));

    // Cancel progress notification since we're showing UI
    await _notificationManager?.cancelProgress();

    // Refresh queue state
    await _refreshQueue();

    // Take over processing in foreground if there's work
    final queue = await TaskQueueStorage.load();
    if (queue.hasWork) {
      await _startForegroundProcessing();
    }
  }

  Future<void> _handleAppBackground() async {
    if (!_isAppInForeground) return;
    _isAppInForeground = false;

    _notifyEvent('appBackground', null);

    // Stop foreground processing
    _foregroundProcessor?.stop();
    _foregroundProcessor = null;

    // Check if there's work to do
    final queue = await TaskQueueStorage.load();
    if (!queue.hasWork) return;

    // Ensure background service is running and processing
    final isRunning = await BackgroundServiceManager.isRunning();
    if (!isRunning) {
      await BackgroundServiceManager.startService();
      // Give it time to initialize
      await Future.delayed(const Duration(milliseconds: 500));
    }

    BackgroundServiceManager.resumeProcessing();
  }

  /// Queue new tasks for processing
  Future<void> queueTasks(List<SyncTask> tasks) async {
    final queue = await TaskQueueStorage.load();
    queue.tasks.addAll(tasks);
    await TaskQueueStorage.save(queue);

    _notifyEvent('tasksQueued', {'count': tasks.length});
    await _refreshQueue();

    // Schedule watchdog as safety net (handles app kill scenario)
    await WatchdogService.scheduleNetworkWatchdog();

    // Start processing based on app state
    if (_isAppInForeground) {
      await _startForegroundProcessing();
    } else {
      await _startBackgroundProcessing();
    }
  }

  Future<void> _startForegroundProcessing() async {
    if (_foregroundProcessor != null && _foregroundProcessor!.isRunning) return;

    _foregroundProcessor = TaskProcessor(
      processorName: 'foreground',
      sendMessage: _handleForegroundMessage,
      checkConnectivity: () async => _connectivityMonitor?.checkConnectivity() ?? Future.value(true),
    );

    _foregroundProcessor!.start();
  }

  Future<void> _startBackgroundProcessing() async {
    final isRunning = await BackgroundServiceManager.isRunning();
    if (!isRunning) {
      await BackgroundServiceManager.startService();
      await Future.delayed(const Duration(milliseconds: 500));
    }
    BackgroundServiceManager.startProcessing();
  }

  void _handleForegroundMessage(String event, Map<String, dynamic>? data) {
    _notifyEvent(event, data);
    _refreshQueue();
  }

  void _notifyEvent(String event, Map<String, dynamic>? data) {
    onEvent?.call(event, data);
  }

  Future<void> _refreshQueue() async {
    final queue = await TaskQueueStorage.load();
    onQueueUpdated?.call(queue);
  }

  /// Get current queue state
  Future<TaskQueue> getQueue() async {
    return await TaskQueueStorage.load();
  }

  /// Clear all tasks
  Future<void> clearTasks() async {
    _foregroundProcessor?.stop();
    BackgroundServiceManager.pauseProcessing();

    await TaskQueueStorage.clear();
    await WatchdogService.cancelAll();
    await _refreshQueue();
  }

  /// Check if app is in foreground
  bool get isAppInForeground => _isAppInForeground;

  /// Check if online
  bool get isOnline => _isOnline;

  /// Dispose resources
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _connectivityMonitor?.dispose();
    _foregroundProcessor?.stop();
    _instance = null;
  }
}
