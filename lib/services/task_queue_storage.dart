import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/task_queue.dart';

class TaskQueueStorage {
  static const String _key = 'sync_task_queue_v1';

  /// Call this in background isolate before using SharedPreferences
  static Future<void> ensureInitializedInBackground(RootIsolateToken token) async {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
  }

  /// Load the task queue from SharedPreferences
  /// Always reloads to get latest changes from other isolate
  static Future<TaskQueue> load() async {
    final prefs = await SharedPreferences.getInstance();
    // Reload to get latest data written by other isolate
    await prefs.reload();

    final json = prefs.getString(_key);
    if (json == null || json.isEmpty) {
      return TaskQueue.empty();
    }

    try {
      return TaskQueue.fromJsonString(json);
    } catch (e) {
      // If corrupted, return empty queue
      return TaskQueue.empty();
    }
  }

  /// Save the task queue to SharedPreferences
  static Future<void> save(TaskQueue queue) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, queue.toJsonString());
  }

  /// Clear all tasks
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
