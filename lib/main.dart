import 'package:flutter/material.dart';
import 'services/notification_manager.dart';
import 'services/sync_coordinator.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  bool launchedFromNotification = false;
  String? initError;

  try {
    // Check if app was launched from notification
    launchedFromNotification = await NotificationManager.checkLaunchNotification();

    // Initialize the sync coordinator
    await SyncCoordinator.instance.initialize();

    // Handle notification launch - ensure foreground takes over from background
    if (launchedFromNotification) {
      await SyncCoordinator.instance.handleNotificationLaunch();
    }

    // Set up notification tap handler for when app is already running
    NotificationManager.onNotificationTap = () {
      // When notification is tapped while app is in background, this triggers
      // along with lifecycle changes that handle the handoff
    };
  } catch (e) {
    initError = e.toString();
    debugPrint('Initialization error: $e');
  }

  runApp(MyApp(
    launchedFromNotification: launchedFromNotification,
    initError: initError,
  ));
}

class MyApp extends StatelessWidget {
  final bool launchedFromNotification;
  final String? initError;

  const MyApp({
    super.key,
    this.launchedFromNotification = false,
    this.initError,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Background Sync POC',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: initError != null
          ? _ErrorScreen(error: initError!)
          : HomeScreen(launchedFromNotification: launchedFromNotification),
    );
  }
}

class _ErrorScreen extends StatelessWidget {
  final String error;

  const _ErrorScreen({required this.error});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Initialization Error')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              const Text(
                'Failed to initialize app',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
