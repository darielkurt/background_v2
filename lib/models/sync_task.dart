enum TaskStatus { pending, inProgress, completed, failed }

class SyncTask {
  final String id;
  final String name;
  final int delaySeconds;
  final String? filePath;
  TaskStatus status;
  String? error;
  final DateTime createdAt;
  DateTime? completedAt;

  SyncTask({
    required this.id,
    required this.name,
    required this.delaySeconds,
    this.filePath,
    this.status = TaskStatus.pending,
    this.error,
    DateTime? createdAt,
    this.completedAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'delaySeconds': delaySeconds,
        'filePath': filePath,
        'status': status.index,
        'error': error,
        'createdAt': createdAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
      };

  factory SyncTask.fromJson(Map<String, dynamic> json) => SyncTask(
        id: json['id'] as String,
        name: json['name'] as String,
        delaySeconds: json['delaySeconds'] as int,
        filePath: json['filePath'] as String?,
        status: TaskStatus.values[json['status'] as int],
        error: json['error'] as String?,
        createdAt: DateTime.parse(json['createdAt'] as String),
        completedAt: json['completedAt'] != null
            ? DateTime.parse(json['completedAt'] as String)
            : null,
      );

  SyncTask copyWith({
    String? id,
    String? name,
    int? delaySeconds,
    String? filePath,
    TaskStatus? status,
    String? error,
    DateTime? createdAt,
    DateTime? completedAt,
  }) =>
      SyncTask(
        id: id ?? this.id,
        name: name ?? this.name,
        delaySeconds: delaySeconds ?? this.delaySeconds,
        filePath: filePath ?? this.filePath,
        status: status ?? this.status,
        error: error ?? this.error,
        createdAt: createdAt ?? this.createdAt,
        completedAt: completedAt ?? this.completedAt,
      );

  @override
  String toString() => 'SyncTask(id: $id, name: $name, status: $status)';
}
