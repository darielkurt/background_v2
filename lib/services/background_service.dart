import 'dart:async';
import 'dart:ui';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'connectivity_monitor.dart';
import 'notification_manager.dart';
import 'task_processor.dart';
import 'task_queue_storage.dart';

/// Top-level entry point for background isolate - MUST be outside any class
@pragma('vm:entry-point')
Future<void> onStart(ServiceInstance service) async {
  // Initialize for background isolate
  DartPluginRegistrant.ensureInitialized();

  // Initialize SharedPreferences access in background isolate
  final token = RootIsolateToken.instance;
  if (token != null) {
    await TaskQueueStorage.ensureInitializedInBackground(token);
  }

  // Set as foreground service on Android
  if (service is AndroidServiceInstance) {
    service.setAsForegroundService();
  }

  // Create and start the background handler
  final handler = BackgroundHandler(service);
  await handler.initialize();

  // Listen for commands from foreground
  service.on('startProcessing').listen((_) {
    handler.startProcessing();
  });

  service.on('pauseProcessing').listen((_) {
    handler.pauseProcessing();
  });

  service.on('resumeProcessing').listen((_) {
    handler.resumeProcessing();
  });

  service.on('stopService').listen((_) async {
    handler.stop();
    await service.stopSelf();
  });

  service.on('checkStatus').listen((_) {
    handler.sendStatus();
  });
}

/// Handles background processing logic
class BackgroundHandler {
  final ServiceInstance service;
  late final NotificationManager _notificationManager;
  late final ConnectivityMonitor _connectivityMonitor;
  TaskProcessor? _processor;

  BackgroundHandler(this.service);

  Future<void> initialize() async {
    _notificationManager = NotificationManager();
    await _notificationManager.initialize();

    _connectivityMonitor = ConnectivityMonitor(
      onConnectivityChanged: _onConnectivityChanged,
    );
    await _connectivityMonitor.startMonitoring();

    // Update notification to show ready
    if (service is AndroidServiceInstance) {
      (service as AndroidServiceInstance).setForegroundNotificationInfo(
        title: 'Sync Service',
        content: 'Ready',
      );
    }
  }

  void _onConnectivityChanged(bool isOnline) {
    service.invoke('connectivityChanged', {'isOnline': isOnline});

    if (isOnline && _processor != null && _processor!.isPaused) {
      // Resume processing when back online
      _processor!.resume();
    }
  }

  void startProcessing() {
    if (_processor != null && _processor!.isRunning) return;

    _processor = TaskProcessor(
      processorName: 'background',
      sendMessage: _handleProcessorMessage,
      checkConnectivity: _connectivityMonitor.checkConnectivity,
    );

    _processor!.start();
  }

  void pauseProcessing() {
    _processor?.pause();
  }

  void resumeProcessing() {
    if (_processor == null) {
      startProcessing();
    } else {
      _processor!.resume();
    }
  }

  void stop() {
    _processor?.stop();
    _connectivityMonitor.dispose();
  }

  void sendStatus() {
    service.invoke('statusUpdate', {
      'isRunning': _processor?.isRunning ?? false,
      'isPaused': _processor?.isPaused ?? false,
      'isOnline': _connectivityMonitor.isOnline,
    });
  }

  void _handleProcessorMessage(String event, Map<String, dynamic>? data) {
    // Forward to foreground
    service.invoke(event, data);

    // Update notification based on event
    switch (event) {
      case 'taskStarted':
        _notificationManager.updateProgress(
          completed: data?['completed'] ?? 0,
          total: data?['total'] ?? 0,
          currentTask: data?['taskName'] ?? 'Processing...',
        );
        break;

      case 'taskCompleted':
        _notificationManager.updateProgress(
          completed: data?['completed'] ?? 0,
          total: data?['total'] ?? 0,
          currentTask: 'Completed: ${data?['taskName']}',
        );
        break;

      case 'allTasksComplete':
        _notificationManager.showCompletion(
          totalCompleted: data?['completed'] ?? 0,
          totalFailed: data?['failed'] ?? 0,
        );
        break;

      case 'waitingForNetwork':
        _notificationManager.showWaitingForNetwork(
          pendingTasks: data?['pendingCount'] ?? 0,
        );
        break;
    }
  }
}

/// Manager for the background service - used from foreground
class BackgroundServiceManager {
  static final FlutterBackgroundService _service = FlutterBackgroundService();

  /// Initialize the background service (call once at app startup)
  static Future<void> initialize() async {
    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        autoStart: false, // Manual start for POC control
        isForegroundMode: true,
        notificationChannelId: NotificationManager.channelId,
        initialNotificationTitle: 'Sync Service',
        initialNotificationContent: 'Initializing...',
        foregroundServiceNotificationId: NotificationManager.progressNotificationId,
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onStart,
        onBackground: (_) => true, // iOS background fetch
      ),
    );
  }

  /// Check if service is running
  static Future<bool> isRunning() async {
    return await _service.isRunning();
  }

  /// Start the background service
  static Future<void> startService() async {
    final running = await isRunning();
    if (!running) {
      await _service.startService();
    }
  }

  /// Stop the background service
  static void stopService() {
    _service.invoke('stopService');
  }

  /// Tell background to start processing
  static void startProcessing() {
    _service.invoke('startProcessing');
  }

  /// Tell background to pause processing
  static void pauseProcessing() {
    _service.invoke('pauseProcessing');
  }

  /// Tell background to resume processing
  static void resumeProcessing() {
    _service.invoke('resumeProcessing');
  }

  /// Request status from background
  static void requestStatus() {
    _service.invoke('checkStatus');
  }

  /// Listen for events from background service
  static Stream<Map<String, dynamic>?> on(String event) {
    return _service.on(event);
  }
}
