# Background Sync POC - Technical Architecture

## Overview

This POC demonstrates background task processing in Flutter with:
- Foreground/background isolate coordination
- Offline-first task queuing
- Persistent notifications
- Survival across app termination

---

## Core Concepts

### 1. Dart Isolates

Flutter runs on isolates - independent execution contexts with their own memory. The key isolates in this app:

```
┌─────────────────────────────────────────────────────────────────┐
│                        MAIN ISOLATE                             │
│  (UI thread - runs when app is in foreground)                   │
│                                                                 │
│  - Renders UI                                                   │
│  - Handles user input                                           │
│  - Runs SyncCoordinator                                         │
│  - Runs foreground TaskProcessor                                │
└─────────────────────────────────────────────────────────────────┘
                              │
                    invoke() / on()
                              │
┌─────────────────────────────────────────────────────────────────┐
│                     BACKGROUND ISOLATE                          │
│  (Spawned by flutter_background_service)                        │
│                                                                 │
│  - Runs independently of UI                                     │
│  - Survives app backgrounding                                   │
│  - Runs background TaskProcessor                                │
│  - Updates notifications                                        │
└─────────────────────────────────────────────────────────────────┘
```

**Key limitation**: Isolates don't share memory. They communicate via message passing.

### 2. Android Foreground Service

`flutter_background_service` wraps Android's Foreground Service:

- **Foreground Service**: A service that shows a persistent notification and has higher priority than background processes
- **Why needed**: Android kills background processes aggressively. Foreground services survive longer.
- **Limitation**: Still killed when app is force-stopped or under extreme memory pressure

```xml
<!-- AndroidManifest.xml -->
<service
    android:name="id.flutter.flutter_background_service.BackgroundService"
    android:foregroundServiceType="dataSync"
    android:exported="false" />
```

### 3. WorkManager (Watchdog)

WorkManager is Android's job scheduler for deferrable, guaranteed work:

- **Survives process death**: Unlike foreground services, WorkManager tasks persist across app kills
- **Constraint-based**: Can trigger when network becomes available
- **Trade-off**: Minimum 15-minute intervals, not real-time

We use it as a "watchdog" - a safety net that restarts processing if the foreground service was killed.

---

## Architecture Diagram

```
┌──────────────────────────────────────────────────────────────────────────┐
│                              USER                                        │
│                           (taps button)                                  │
└──────────────────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
┌──────────────────────────────────────────────────────────────────────────┐
│                            HOME SCREEN                                   │
│                         (lib/ui/home_screen.dart)                        │
│                                                                          │
│  - Shows task queue status                                               │
│  - "Queue 4 Tasks" button                                                │
│  - Event log                                                             │
└──────────────────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
┌──────────────────────────────────────────────────────────────────────────┐
│                          SYNC COORDINATOR                                │
│                   (lib/services/sync_coordinator.dart)                   │
│                                                                          │
│  RESPONSIBILITIES:                                                       │
│  - Central orchestrator for all sync operations                          │
│  - Listens to app lifecycle (foreground/background)                      │
│  - Decides which processor runs (foreground vs background)               │
│  - Handles foreground ↔ background handoff                               │
│  - Schedules watchdog tasks                                              │
│                                                                          │
│  KEY METHODS:                                                            │
│  - queueTasks() → adds tasks, starts processing                          │
│  - _handleAppForeground() → pauses background, starts foreground         │
│  - _handleAppBackground() → stops foreground, starts background          │
└──────────────────────────────────────────────────────────────────────────┘
                    │                               │
                    ▼                               ▼
┌────────────────────────────┐    ┌────────────────────────────────────────┐
│   FOREGROUND PROCESSOR     │    │       BACKGROUND SERVICE               │
│   (runs in main isolate)   │    │    (runs in background isolate)        │
│                            │    │                                        │
│  - Active when app visible │    │  - Active when app backgrounded        │
│  - Direct UI updates       │    │  - Updates via notifications           │
│  - Lower latency           │    │  - Survives app backgrounding          │
└────────────────────────────┘    └────────────────────────────────────────┘
                    │                               │
                    └───────────────┬───────────────┘
                                    ▼
┌──────────────────────────────────────────────────────────────────────────┐
│                          TASK PROCESSOR                                  │
│                    (lib/services/task_processor.dart)                    │
│                                                                          │
│  SHARED LOGIC (same code runs in both isolates):                         │
│  - Loads queue from SharedPreferences                                    │
│  - Checks connectivity                                                   │
│  - Processes tasks sequentially                                          │
│  - Sends progress events via callback                                    │
│                                                                          │
│  MOCK API CALL:                                                          │
│  await Future.delayed(Duration(seconds: task.delaySeconds));             │
└──────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌──────────────────────────────────────────────────────────────────────────┐
│                       TASK QUEUE STORAGE                                 │
│                 (lib/services/task_queue_storage.dart)                   │
│                                                                          │
│  - Persists queue to SharedPreferences                                   │
│  - JSON serialization                                                    │
│  - reload() before reads (cross-isolate sync)                            │
└──────────────────────────────────────────────────────────────────────────┘
                                    │
                                    ▼
┌──────────────────────────────────────────────────────────────────────────┐
│                        SHARED PREFERENCES                                │
│                      (on-disk key-value store)                           │
│                                                                          │
│  - Single source of truth for task queue                                 │
│  - Survives app termination                                              │
│  - Accessible from both isolates                                         │
└──────────────────────────────────────────────────────────────────────────┘
```

---

## Communication Between Isolates

### Method: `invoke()` and `on()`

`flutter_background_service` provides bidirectional message passing:

```dart
// MAIN ISOLATE → BACKGROUND ISOLATE
BackgroundServiceManager.startProcessing();
// internally calls: service.invoke('startProcessing');

// BACKGROUND ISOLATE → MAIN ISOLATE
service.invoke('taskCompleted', {'taskId': '123', 'name': 'Task 1'});

// MAIN ISOLATE listens:
BackgroundServiceManager.on('taskCompleted').listen((data) {
  print('Task completed: ${data?['name']}');
});
```

### Data Flow

```
┌─────────────┐                              ┌─────────────┐
│   MAIN      │   invoke('startProcessing')  │ BACKGROUND  │
│   ISOLATE   │ ──────────────────────────►  │   ISOLATE   │
│             │                              │             │
│             │   invoke('taskCompleted',    │             │
│             │   {'taskId': '123'})         │             │
│             │ ◄──────────────────────────  │             │
└─────────────┘                              └─────────────┘
```

### Shared State via SharedPreferences

Since isolates can't share memory, both read/write to the same SharedPreferences file:

```dart
// IMPORTANT: Always reload before reading
final prefs = await SharedPreferences.getInstance();
await prefs.reload();  // Get latest data written by other isolate
final json = prefs.getString('task_queue');
```

---

## Foreground ↔ Background Handoff

### App Goes to Background

```
1. User presses home button
           │
           ▼
2. AppLifecycleState.paused detected
           │
           ▼
3. SyncCoordinator._handleAppBackground()
           │
           ├──► Stop foreground processor
           │
           ├──► Start background service (if not running)
           │
           └──► service.invoke('resumeProcessing')
                        │
                        ▼
4. Background isolate receives message, starts TaskProcessor
           │
           ▼
5. Tasks continue processing with notification updates
```

### App Returns to Foreground

```
1. User opens app
           │
           ▼
2. AppLifecycleState.resumed detected
           │
           ▼
3. SyncCoordinator._handleAppForeground()
           │
           ├──► service.invoke('pauseProcessing')
           │            │
           │            ▼
           │    Background processor pauses
           │    (finishes current task first)
           │
           ├──► Wait 500ms for clean handoff
           │
           ├──► Cancel progress notification
           │
           └──► Start foreground processor
                        │
                        ▼
4. Foreground processor loads queue from SharedPreferences
           │
           ▼
5. Continues from where background left off
```

### Why Foreground Takes Priority

1. **Efficiency**: UI thread can update state directly without message passing
2. **User Experience**: Lower latency for progress updates
3. **Battery**: No need for persistent notification when UI is visible

---

## Watchdog Service (Submit & Forget)

### The Problem

When app is **force-killed**:
- Main isolate dies
- Background isolate dies
- Foreground service is terminated
- Tasks are stuck in SharedPreferences

### The Solution: WorkManager

WorkManager tasks survive process death because they're scheduled at the OS level:

```dart
await Workmanager().registerOneOffTask(
  'syncWatchdog',
  'syncWatchdog',
  constraints: Constraints(
    networkType: NetworkType.connected,  // Trigger when online
  ),
);
```

### Flow

```
1. User queues tasks while OFFLINE
           │
           ▼
2. Tasks saved to SharedPreferences
           │
           ▼
3. Watchdog scheduled with network constraint
           │
           ▼
4. User FORCE KILLS app
           │
           ▼
5. All isolates die, but:
   - Tasks persist in SharedPreferences
   - WorkManager task persists in Android's job scheduler
           │
           ▼
6. Network becomes available
           │
           ▼
7. Android triggers WorkManager callback
           │
           ▼
8. callbackDispatcher() runs:
   ├──► Load queue from SharedPreferences
   ├──► Show notification "Resuming sync..."
   ├──► Start background service
   └──► service.invoke('startProcessing')
           │
           ▼
9. Tasks process, notifications update
           │
           ▼
10. User sees "Sync Complete" notification
```

---

## File Reference

| File | Purpose |
|------|---------|
| `lib/main.dart` | App entry, initializes SyncCoordinator |
| `lib/models/sync_task.dart` | Task data model with status enum |
| `lib/models/task_queue.dart` | Queue wrapper with helper methods |
| `lib/services/sync_coordinator.dart` | Central orchestrator, lifecycle handling |
| `lib/services/background_service.dart` | Background isolate setup and handler |
| `lib/services/task_processor.dart` | Core processing logic (shared) |
| `lib/services/task_queue_storage.dart` | SharedPreferences wrapper |
| `lib/services/connectivity_monitor.dart` | Network state monitoring |
| `lib/services/notification_manager.dart` | Notification updates |
| `lib/services/watchdog_service.dart` | WorkManager watchdog for app kill scenario |
| `lib/ui/home_screen.dart` | Main UI |

---

## Key Takeaways

1. **Isolates don't share memory** → Use message passing (`invoke`/`on`) and SharedPreferences

2. **Foreground services survive backgrounding** → Use `flutter_background_service` for continuous processing

3. **Foreground services DON'T survive force-kill** → Use WorkManager as a watchdog

4. **Single processor at a time** → Prevents race conditions on SharedPreferences

5. **SharedPreferences needs `reload()`** → Each isolate has its own cache

6. **Foreground takes priority** → Better UX, more efficient

---

## Limitations & Production Considerations

| This POC | Production |
|----------|------------|
| SharedPreferences | SQLite/Drift for complex queries |
| No retry logic | Exponential backoff, max retries |
| connectivity_plus only | Verify actual internet (not just wifi connected) |
| Always-on foreground service | Smart start/stop based on queue |
| Mock API delays | Real HTTP with proper error handling |
| Debug WorkManager | Disable debug mode |
