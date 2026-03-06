import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationManager {
  static const String channelId = 'background_sync_channel';
  static const String channelName = 'Background Sync';
  static const int progressNotificationId = 888;
  static const int completionNotificationId = 889;

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  /// Callback for when notification is tapped (set from main.dart)
  static void Function()? onNotificationTap;

  /// Check if app was launched from notification (call before runApp)
  static Future<bool> checkLaunchNotification() async {
    final plugin = FlutterLocalNotificationsPlugin();
    final details = await plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp ?? false;
  }

  Future<void> initialize() async {
    if (_initialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: _handleNotificationTap,
    );

    // Create notification channel
    await _createChannel();
    _initialized = true;
  }

  Future<void> _createChannel() async {
    const channel = AndroidNotificationChannel(
      channelId,
      channelName,
      description: 'Shows progress of background sync tasks',
      importance: Importance.low, // Low to avoid sound on each update
    );

    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  void _handleNotificationTap(NotificationResponse response) {
    // Trigger the callback if set (handles foreground tap)
    onNotificationTap?.call();
  }

  /// Update progress notification
  Future<void> updateProgress({
    required int completed,
    required int total,
    required String currentTask,
  }) async {
    if (!_initialized) await initialize();

    await _plugin.show(
      progressNotificationId,
      'Syncing Tasks',
      '$currentTask ($completed/$total)',
      NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription: 'Shows progress of background sync tasks',
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          showProgress: true,
          maxProgress: total,
          progress: completed,
          autoCancel: false,
        ),
      ),
    );
  }

  /// Show completion notification
  Future<void> showCompletion({
    required int totalCompleted,
    required int totalFailed,
  }) async {
    if (!_initialized) await initialize();

    // Cancel progress notification
    await _plugin.cancel(progressNotificationId);

    final message = totalFailed > 0
        ? '$totalCompleted completed, $totalFailed failed'
        : 'All $totalCompleted tasks completed successfully';

    await _plugin.show(
      completionNotificationId,
      'Sync Complete',
      message,
      NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription: 'Shows progress of background sync tasks',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          autoCancel: true,
        ),
      ),
    );
  }

  /// Show waiting for network notification
  Future<void> showWaitingForNetwork({required int pendingTasks}) async {
    if (!_initialized) await initialize();

    await _plugin.show(
      progressNotificationId,
      'Waiting for Network',
      '$pendingTasks tasks pending - will resume when online',
      NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription: 'Shows progress of background sync tasks',
          importance: Importance.low,
          priority: Priority.low,
          ongoing: true,
          autoCancel: false,
        ),
      ),
    );
  }

  /// Cancel all notifications
  Future<void> cancelAll() async {
    await _plugin.cancelAll();
  }

  /// Cancel progress notification only
  Future<void> cancelProgress() async {
    await _plugin.cancel(progressNotificationId);
  }
}
