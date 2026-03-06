import 'dart:convert';
import 'sync_task.dart';

class TaskQueue {
  List<SyncTask> tasks;
  bool isProcessing;
  String? activeProcessor; // "foreground" or "background"

  TaskQueue({
    List<SyncTask>? tasks,
    this.isProcessing = false,
    this.activeProcessor,
  }) : tasks = tasks ?? [];

  factory TaskQueue.empty() => TaskQueue();

  Map<String, dynamic> toJson() => {
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'isProcessing': isProcessing,
        'activeProcessor': activeProcessor,
      };

  factory TaskQueue.fromJson(Map<String, dynamic> json) => TaskQueue(
        tasks: (json['tasks'] as List<dynamic>)
            .map((t) => SyncTask.fromJson(t as Map<String, dynamic>))
            .toList(),
        isProcessing: json['isProcessing'] as bool? ?? false,
        activeProcessor: json['activeProcessor'] as String?,
      );

  String toJsonString() => jsonEncode(toJson());

  factory TaskQueue.fromJsonString(String jsonStr) =>
      TaskQueue.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);

  int get pendingCount => tasks.where((t) => t.status == TaskStatus.pending).length;
  int get inProgressCount => tasks.where((t) => t.status == TaskStatus.inProgress).length;
  int get completedCount => tasks.where((t) => t.status == TaskStatus.completed).length;
  int get failedCount => tasks.where((t) => t.status == TaskStatus.failed).length;

  SyncTask? get nextPendingTask =>
      tasks.cast<SyncTask?>().firstWhere((t) => t!.status == TaskStatus.pending, orElse: () => null);

  bool get hasWork => pendingCount > 0 || inProgressCount > 0;

  @override
  String toString() =>
      'TaskQueue(total: ${tasks.length}, pending: $pendingCount, inProgress: $inProgressCount, completed: $completedCount, failed: $failedCount)';
}
