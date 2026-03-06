import 'dart:math';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/sync_task.dart';
import '../models/task_queue.dart';
import '../services/sync_coordinator.dart';

class HomeScreen extends StatefulWidget {
  final bool launchedFromNotification;

  const HomeScreen({super.key, this.launchedFromNotification = false});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  TaskQueue _queue = TaskQueue.empty();
  bool _isOnline = true;
  final List<String> _eventLog = [];
  final ImagePicker _picker = ImagePicker();
  String? _selectedFilePath;

  @override
  void initState() {
    super.initState();
    _setupCoordinator();

    // Log if app was launched from notification
    if (widget.launchedFromNotification) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _addToLog('App launched from notification');
      });
    }
  }

  Future<void> _setupCoordinator() async {
    final coordinator = SyncCoordinator.instance;

    coordinator.onQueueUpdated = (queue) {
      setState(() => _queue = queue);
    };

    coordinator.onConnectivityChanged = (isOnline) {
      setState(() => _isOnline = isOnline);
      _addToLog(isOnline ? 'Online' : 'Offline');
    };

    coordinator.onEvent = (event, data) {
      _addToLog('$event: ${data ?? ''}');
    };

    // Load initial state
    _queue = await coordinator.getQueue();
    _isOnline = coordinator.isOnline;
    setState(() {});
  }

  void _addToLog(String message) {
    setState(() {
      _eventLog.insert(0, '[${_formatTime(DateTime.now())}] $message');
      // Keep only last 50 entries
      if (_eventLog.length > 50) {
        _eventLog.removeLast();
      }
    });
  }

  String _formatTime(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
  }

  Future<void> _pickImage() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      setState(() {
        _selectedFilePath = image.path;
      });
      _addToLog('Selected: ${image.name}');
    }
  }

  Future<void> _queue4Tasks() async {
    final tasks = List.generate(4, (i) {
      final delay = Random().nextInt(3) + 2; // 2-4 seconds each
      return SyncTask(
        id: '${DateTime.now().millisecondsSinceEpoch}_$i',
        name: 'Task ${i + 1}',
        delaySeconds: delay,
        filePath: _selectedFilePath,
      );
    });

    await SyncCoordinator.instance.queueTasks(tasks);

    // Clear selected file after queuing
    setState(() {
      _selectedFilePath = null;
    });
  }

  Future<void> _clearTasks() async {
    await SyncCoordinator.instance.clearTasks();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Background Sync POC'),
        actions: [
          _buildConnectionIndicator(),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        children: [
          _buildStatusCard(),
          _buildTaskList(),
          _buildEventLog(),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.extended(
            heroTag: 'pick_image',
            onPressed: _pickImage,
            label: Text(_selectedFilePath != null
                ? _selectedFilePath!.split('/').last
                : 'Pick Image'),
            icon: Icon(_selectedFilePath != null ? Icons.check : Icons.image),
            backgroundColor:
                _selectedFilePath != null ? Colors.green : null,
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'queue_tasks',
            onPressed: _queue4Tasks,
            label: const Text('Queue 4 Tasks'),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionIndicator() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          _isOnline ? Icons.wifi : Icons.wifi_off,
          color: _isOnline ? Colors.green : Colors.red,
        ),
        const SizedBox(width: 4),
        Text(
          _isOnline ? 'Online' : 'Offline',
          style: TextStyle(
            color: _isOnline ? Colors.green : Colors.red,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusCard() {
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Queue Status',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (_queue.tasks.isNotEmpty)
                  TextButton.icon(
                    onPressed: _clearTasks,
                    icon: const Icon(Icons.clear_all, size: 18),
                    label: const Text('Clear'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildStatusBadge('Pending', _queue.pendingCount, Colors.grey),
                _buildStatusBadge('In Progress', _queue.inProgressCount, Colors.blue),
                _buildStatusBadge('Completed', _queue.completedCount, Colors.green),
                _buildStatusBadge('Failed', _queue.failedCount, Colors.red),
              ],
            ),
            if (_queue.activeProcessor != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.memory, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    'Active processor: ${_queue.activeProcessor}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String label, int count, Color color) {
    return Column(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.2),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Text(
              '$count',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _buildTaskList() {
    if (_queue.tasks.isEmpty) {
      return Expanded(
        flex: 2,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.inbox, size: 64, color: Colors.grey[400]),
              const SizedBox(height: 16),
              Text(
                'No tasks in queue',
                style: TextStyle(color: Colors.grey[600], fontSize: 16),
              ),
              const SizedBox(height: 8),
              Text(
                'Tap the button below to queue 4 tasks',
                style: TextStyle(color: Colors.grey[500], fontSize: 14),
              ),
            ],
          ),
        ),
      );
    }

    return Expanded(
      flex: 2,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _queue.tasks.length,
        itemBuilder: (context, index) {
          final task = _queue.tasks[index];
          return _buildTaskCard(task);
        },
      ),
    );
  }

  Widget _buildTaskCard(SyncTask task) {
    final (icon, color) = switch (task.status) {
      TaskStatus.pending => (Icons.schedule, Colors.grey),
      TaskStatus.inProgress => (Icons.sync, Colors.blue),
      TaskStatus.completed => (Icons.check_circle, Colors.green),
      TaskStatus.failed => (Icons.error, Colors.red),
    };

    return Card(
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Row(
          children: [
            Text(task.name),
            if (task.filePath != null) ...[
              const SizedBox(width: 8),
              const Icon(Icons.attach_file, size: 16, color: Colors.grey),
            ],
          ],
        ),
        subtitle: Text(
          task.status == TaskStatus.inProgress
              ? 'Processing${task.filePath != null ? ' (uploading file)' : ''}...'
              : task.status.name,
        ),
        trailing: task.completedAt != null
            ? Text(
                _formatTime(task.completedAt!),
                style: Theme.of(context).textTheme.bodySmall,
              )
            : null,
      ),
    );
  }

  Widget _buildEventLog() {
    return Expanded(
      flex: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Event Log',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                TextButton(
                  onPressed: () => setState(() => _eventLog.clear()),
                  child: const Text('Clear'),
                ),
              ],
            ),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: _eventLog.isEmpty
                  ? Center(
                      child: Text(
                        'No events yet',
                        style: TextStyle(color: Colors.grey[500]),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _eventLog.length,
                      itemBuilder: (context, index) {
                        return Text(
                          _eventLog[index],
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
