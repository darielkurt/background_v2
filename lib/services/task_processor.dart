import 'dart:async';
import '../models/sync_task.dart';
import '../models/task_queue.dart';
import 'task_queue_storage.dart';
import 'sync_api_service.dart';

/// Callback type for sending messages to the other isolate or UI
typedef MessageCallback = void Function(String event, Map<String, dynamic>? data);

/// Core task processing logic - used by both foreground and background
class TaskProcessor {
  final String processorName; // "foreground" or "background"
  final MessageCallback sendMessage;
  final Future<bool> Function() checkConnectivity;
  final SyncApiService _apiService = SyncApiService();

  bool _isRunning = false;
  bool _isPaused = false;
  Completer<void>? _currentTaskCompleter;

  TaskProcessor({
    required this.processorName,
    required this.sendMessage,
    required this.checkConnectivity,
  });

  bool get isRunning => _isRunning;
  bool get isPaused => _isPaused;

  /// Start processing tasks
  Future<void> start() async {
    if (_isRunning) return;
    _isRunning = true;
    _isPaused = false;

    sendMessage('processorStarted', {'processor': processorName});
    await _processLoop();
  }

  /// Pause processing (allows current task to complete)
  void pause() {
    _isPaused = true;
    sendMessage('processorPaused', {'processor': processorName});
  }

  /// Resume processing
  void resume() {
    if (!_isRunning) {
      start();
      return;
    }
    _isPaused = false;
    sendMessage('processorResumed', {'processor': processorName});
  }

  /// Stop processing completely
  void stop() {
    _isRunning = false;
    _isPaused = false;
    sendMessage('processorStopped', {'processor': processorName});
  }

  Future<void> _processLoop() async {
    while (_isRunning && !_isPaused) {
      final queue = await TaskQueueStorage.load();

      // Update active processor
      queue.activeProcessor = processorName;
      queue.isProcessing = true;
      await TaskQueueStorage.save(queue);

      // Find next pending task
      final pendingTask = queue.nextPendingTask;

      if (pendingTask == null) {
        // No more tasks
        queue.isProcessing = false;
        queue.activeProcessor = null;
        await TaskQueueStorage.save(queue);

        sendMessage('allTasksComplete', {
          'processor': processorName,
          'completed': queue.completedCount,
          'failed': queue.failedCount,
        });

        _isRunning = false;
        return;
      }

      // Check connectivity
      final isOnline = await checkConnectivity();
      if (!isOnline) {
        queue.isProcessing = false;
        await TaskQueueStorage.save(queue);

        sendMessage('waitingForNetwork', {
          'processor': processorName,
          'taskId': pendingTask.id,
          'taskName': pendingTask.name,
          'pendingCount': queue.pendingCount,
        });

        // Wait a bit before checking again
        await Future.delayed(const Duration(seconds: 2));
        continue;
      }

      // Process the task
      await _processTask(pendingTask, queue);
    }

    // Mark as not processing when paused/stopped
    final queue = await TaskQueueStorage.load();
    if (queue.activeProcessor == processorName) {
      queue.isProcessing = false;
      queue.activeProcessor = null;
      await TaskQueueStorage.save(queue);
    }
  }

  Future<void> _processTask(SyncTask task, TaskQueue queue) async {
    // Mark as in progress
    final taskIndex = queue.tasks.indexWhere((t) => t.id == task.id);
    if (taskIndex == -1) return;

    queue.tasks[taskIndex].status = TaskStatus.inProgress;
    await TaskQueueStorage.save(queue);

    sendMessage('taskStarted', {
      'processor': processorName,
      'taskId': task.id,
      'taskName': task.name,
      'completed': queue.completedCount,
      'total': queue.tasks.length,
    });

    try {
      _currentTaskCompleter = Completer<void>();

      // Step 1: Upload file first (if exists)
      if (task.filePath != null) {
        await Future.any([
          _apiService.uploadFile(task),
          _currentTaskCompleter!.future,
        ]);

        // Check if cancelled during upload
        if (!_isRunning || _currentTaskCompleter!.isCompleted) {
          final freshQueue = await TaskQueueStorage.load();
          final idx = freshQueue.tasks.indexWhere((t) => t.id == task.id);
          if (idx != -1 && freshQueue.tasks[idx].status == TaskStatus.inProgress) {
            freshQueue.tasks[idx].status = TaskStatus.pending;
            await TaskQueueStorage.save(freshQueue);
          }
          return;
        }
      }

      // Step 2: Then do PUT API call
      await Future.any([
        _apiService.submitTask(task),
        _currentTaskCompleter!.future,
      ]);

      // Check if we were stopped mid-task
      if (!_isRunning) {
        // Revert to pending so it can be picked up later
        final freshQueue = await TaskQueueStorage.load();
        final idx = freshQueue.tasks.indexWhere((t) => t.id == task.id);
        if (idx != -1 && freshQueue.tasks[idx].status == TaskStatus.inProgress) {
          freshQueue.tasks[idx].status = TaskStatus.pending;
          await TaskQueueStorage.save(freshQueue);
        }
        return;
      }

      // Mark as completed
      final freshQueue = await TaskQueueStorage.load();
      final idx = freshQueue.tasks.indexWhere((t) => t.id == task.id);
      if (idx != -1) {
        freshQueue.tasks[idx].status = TaskStatus.completed;
        freshQueue.tasks[idx].completedAt = DateTime.now();
        await TaskQueueStorage.save(freshQueue);

        sendMessage('taskCompleted', {
          'processor': processorName,
          'taskId': task.id,
          'taskName': task.name,
          'completed': freshQueue.completedCount,
          'total': freshQueue.tasks.length,
        });
      }
    } catch (e) {
      // Mark as failed
      final freshQueue = await TaskQueueStorage.load();
      final idx = freshQueue.tasks.indexWhere((t) => t.id == task.id);
      if (idx != -1) {
        freshQueue.tasks[idx].status = TaskStatus.failed;
        freshQueue.tasks[idx].error = e.toString();
        await TaskQueueStorage.save(freshQueue);

        sendMessage('taskFailed', {
          'processor': processorName,
          'taskId': task.id,
          'taskName': task.name,
          'error': e.toString(),
        });
      }
    } finally {
      _currentTaskCompleter = null;
    }
  }
}
