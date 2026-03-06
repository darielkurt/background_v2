import 'package:flutter/services.dart';
import 'package:workmanager/workmanager.dart';
import '../models/sync_task.dart' as models;
import 'background_service.dart';
import 'notification_manager.dart';
import 'task_queue_storage.dart';

const String watchdogTaskName = 'syncWatchdog';
const String watchdogUniqueId = 'com.example.background_v2.watchdog';

/// Top-level callback for WorkManager - MUST be outside any class
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      // Initialize for background isolate
      final token = RootIsolateToken.instance;
      if (token != null) {
        await TaskQueueStorage.ensureInitializedInBackground(token);
      }

      // Check if there's pending work
      final queue = await TaskQueueStorage.load();

      // Recover any tasks stuck in inProgress (app was killed mid-task)
      int recoveredCount = 0;
      for (final task in queue.tasks) {
        if (task.status == models.TaskStatus.inProgress) {
          // For tasks with files that may have been partially uploaded,
          // mark as failed to avoid duplicate uploads
          if (task.filePath != null) {
            task.status = models.TaskStatus.failed;
            task.error = 'App was terminated mid-processing';
          } else {
            // API-only tasks are idempotent, safe to retry
            task.status = models.TaskStatus.pending;
          }
          recoveredCount++;
        }
      }
      if (recoveredCount > 0) {
        await TaskQueueStorage.save(queue);
      }

      if (!queue.hasWork) {
        return true; // No work, success
      }

      // There's pending work - start the background service
      await BackgroundServiceManager.initialize();

      final isRunning = await BackgroundServiceManager.isRunning();
      if (!isRunning) {
        // Show notification that we're resuming
        final notificationManager = NotificationManager();
        await notificationManager.initialize();
        await notificationManager.updateProgress(
          completed: queue.completedCount,
          total: queue.tasks.length,
          currentTask: 'Resuming sync...',
        );

        // Start the service
        await BackgroundServiceManager.startService();

        // Give it time to initialize
        await Future.delayed(const Duration(seconds: 1));

        // Tell it to start processing
        BackgroundServiceManager.startProcessing();
      }

      return true;
    } catch (e) {
      return false;
    }
  });
}

class WatchdogService {
  static bool _initialized = false;

  /// Initialize WorkManager watchdog
  static Future<void> initialize() async {
    if (_initialized) return;

    await Workmanager().initialize(
      callbackDispatcher,
      isInDebugMode: true, // Set to false in production
    );

    _initialized = true;
  }

  /// Schedule a watchdog task that triggers when network is available
  /// This will wake up the app when connectivity is restored
  static Future<void> scheduleNetworkWatchdog() async {
    if (!_initialized) await initialize();

    // Cancel any existing watchdog
    await Workmanager().cancelByUniqueName(watchdogUniqueId);

    // Schedule a one-time task with network constraint
    // This will run when network becomes available
    await Workmanager().registerOneOffTask(
      watchdogUniqueId,
      watchdogTaskName,
      constraints: Constraints(
        networkType: NetworkType.connected,
      ),
      existingWorkPolicy: ExistingWorkPolicy.replace,
      backoffPolicy: BackoffPolicy.linear,
      backoffPolicyDelay: const Duration(seconds: 10),
    );
  }

  /// Schedule periodic watchdog (backup mechanism)
  static Future<void> schedulePeriodicWatchdog() async {
    if (!_initialized) await initialize();

    await Workmanager().registerPeriodicTask(
      '${watchdogUniqueId}_periodic',
      '${watchdogTaskName}_periodic',
      frequency: const Duration(minutes: 15), // Minimum on Android
      constraints: Constraints(
        networkType: NetworkType.connected,
      ),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  }

  /// Cancel all watchdog tasks
  static Future<void> cancelAll() async {
    await Workmanager().cancelAll();
  }
}
