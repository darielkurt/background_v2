# Success Criteria - Background Task Processing

## Overview
This document defines success criteria for the background task processing system, organized by scenario complexity and platform differences.

---

## 1. BASIC (Happy Path)

### 1.1 Simple Foreground Processing
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks
2. Wait for processing to complete

**Expected Results:**
- [ ] All 4 tasks show `pending` status initially
- [ ] Tasks process sequentially (1 at a time) in FIFO order
- [ ] Each task transitions: `pending` → `inProgress` → `completed`
- [ ] UI updates in real-time showing progress
- [ ] Final state: 4 tasks `completed`
- [ ] No notifications shown (app is in foreground)

---

### 1.2 Simple Background Processing
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks
2. Immediately move app to background
3. Wait for processing to complete
4. Return to foreground

**Expected Results:**
- [ ] Foreground processor stops gracefully
- [ ] Background processor picks up remaining tasks
- [ ] Progress notification appears showing "Syncing Tasks (X/4)"
- [ ] Notification updates as each task completes
- [ ] Completion notification appears: "All 4 tasks completed successfully"
- [ ] When returning to foreground, UI shows all 4 tasks `completed`

---

### 1.3 Foreground Processing with File Attachments
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks, each with a file attachment (e.g., images)
2. Wait for processing to complete

**Expected Results:**
- [ ] All 4 tasks show `pending` status initially
- [ ] For each task: file uploads first, then API call executes
- [ ] Tasks process sequentially in FIFO order
- [ ] Each task transitions: `pending` → `inProgress` → `completed`
- [ ] UI updates in real-time showing progress
- [ ] File handles released after each upload
- [ ] Final state: 4 tasks `completed`

---

## 2. COMMON (Frequently Occurring)

### 2.1 Foreground ↔ Background Handoff (Mid-Processing)
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks
2. Wait for 1-2 tasks to complete
3. Move app to background
4. Wait for 1-2 more tasks to process
5. Return to foreground
6. Wait for remaining tasks

**Expected Results:**
- [ ] No duplicate task processing (each task processed exactly once)
- [ ] No tasks "lost" during handoff
- [ ] Smooth transition: foreground pauses, background resumes
- [ ] When returning: background pauses, foreground resumes
- [ ] Progress notification cancelled when returning to foreground
- [ ] Task ordering preserved (FIFO maintained across handoffs)
- [ ] All 4 tasks eventually `completed`

---

### 2.2 Offline → Online (While in Foreground)
**Preconditions:** App in foreground, Offline
**Steps:**
1. Queue 4 tasks
2. Observe "waiting for network" state
3. Go online
4. Wait for completion

**Expected Results:**
- [ ] Tasks queued successfully while offline
- [ ] Processor shows "waiting for network" state
- [ ] UI shows offline indicator
- [ ] When online: processing resumes automatically
- [ ] Task ordering preserved (FIFO)
- [ ] All 4 tasks `completed`

---

### 2.3 Multiple Queue Operations
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks
2. While processing, queue 4 more tasks
3. Wait for all to complete

**Expected Results:**
- [ ] Second batch added to queue seamlessly
- [ ] All 8 tasks processed sequentially in FIFO order
- [ ] First batch (tasks 1-4) completes before second batch (tasks 5-8)
- [ ] No race conditions on queue storage
- [ ] All 8 tasks `completed`

---

### 2.4 Task Ordering Verification
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue tasks with identifiable names: Task-A, Task-B, Task-C, Task-D
2. Observe processing order
3. Move to background mid-processing
4. Return to foreground
5. Queue additional tasks: Task-E, Task-F

**Expected Results:**
- [ ] Tasks always process in queue order (FIFO): A → B → C → D → E → F
- [ ] Handoff does not reorder tasks
- [ ] Newly added tasks go to end of queue
- [ ] Completion order matches queue order
- [ ] Event log shows sequential processing

---

## 3. EDGE CASES

### 3.1 Submit and Forget (App Terminated While Offline)
**Preconditions:** App in foreground, Offline
**Steps:**
1. Queue 4 tasks
2. Force terminate the app
3. Wait some time
4. Go online (without opening app)
5. Observe notification
6. Eventually open app

**Expected Results:**
- [ ] Tasks persisted in SharedPreferences before termination
- [ ] Watchdog triggers when network becomes available
- [ ] Background service starts automatically
- [ ] Progress notification appears: "Syncing Tasks"
- [ ] Tasks process in background without app open
- [ ] Task ordering preserved (FIFO)
- [ ] Completion notification: "All 4 tasks completed successfully"
- [ ] When opening app, UI shows all 4 tasks `completed`

---

### 3.2 Submit and Forget (Tap Notification Mid-Processing)
**Preconditions:** App terminated, Tasks processing in background
**Steps:**
1. Queue 4 tasks while offline
2. Force terminate app
3. Go online (triggers background processing)
4. Tap the progress notification while processing
5. App opens

**Expected Results:**
- [ ] Background processor stops gracefully (current task completes first)
- [ ] Foreground processor takes over
- [ ] No duplicate processing
- [ ] Remaining tasks continue in foreground (FIFO order maintained)
- [ ] All 4 tasks eventually `completed`

---

### 3.3 Partial Task Completion (App Killed Mid-Task)
**Preconditions:** App processing tasks, Online
**Steps:**
1. Queue 4 tasks (with longer delays, e.g., 10+ seconds each)
2. Wait for task 2 to be `inProgress`
3. Force kill the app
4. Wait for recovery (watchdog/background service)

**Expected Results:**
- [ ] Task 1: `completed` (finished before kill)
- [ ] Task 2: Recovery depends on task type:
  - **API-only task (no file):** Reset to `pending`, retry from scratch (idempotent)
  - **Task with file upload:**
    - If file not yet uploaded: Reset to `pending`, retry entire flow
    - If file uploaded but API call incomplete: Mark as `failed` (avoid duplicate upload)
- [ ] Tasks 3-4: Remain `pending`, then processed normally in order
- [ ] Background service (flutter_background_service) OR WorkManager handles recovery
- [ ] No duplicate API calls for already-completed tasks
- [ ] Task ordering preserved for remaining tasks

**Recovery Priority:**
1. `flutter_background_service`: Primary - better for continuous processing, real-time notifications
2. `WorkManager`: Fallback - guarantees execution after app kill, handles network constraints

---

### 3.4 Rapid App Switching (Stress Test)
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks
2. Rapidly switch: foreground → background → foreground (5+ times)
3. Wait for completion

**Expected Results:**
- [ ] No race conditions
- [ ] No duplicate processing
- [ ] Queue state remains consistent
- [ ] Task ordering preserved (FIFO)
- [ ] All 4 tasks eventually `completed`
- [ ] No ANRs or crashes

---

### 3.5 Network Flapping (Intermittent Connectivity)
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks
2. Toggle network: online → offline → online → offline (multiple times)
3. Eventually stay online
4. Wait for completion

**Expected Results:**
- [ ] In-progress task may fail if disconnected mid-request
- [ ] Failed tasks should be retryable (if retry logic exists)
- [ ] No task corruption
- [ ] Task ordering preserved for pending tasks
- [ ] Queue eventually processes when stable connection achieved
- [ ] Tasks either `completed` or `failed` with clear error

---

### 3.6 Long Task Duration (System Pressure)
**Preconditions:** App in background, Online
**Steps:**
1. Queue 4 tasks with 30+ second delays each
2. Move to background
3. Use other apps heavily (memory pressure)
4. Return to app after some time

**Expected Results:**
- [ ] Background service survives memory pressure (Android foreground service)
- [ ] Tasks continue processing in order
- [ ] If service killed, watchdog recovers
- [ ] All 4 tasks eventually `completed`

---

### 3.7 Empty Queue Operations
**Preconditions:** App in foreground, Online, No pending tasks
**Steps:**
1. Trigger "start processing" with empty queue
2. Move to background with empty queue

**Expected Results:**
- [ ] No crashes or errors
- [ ] No unnecessary notifications
- [ ] Background service doesn't start if no work

---

### 3.8 Task with Large File Attachment
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue 4 tasks with large file attachments (e.g., 10MB+ each)
2. Move to background mid-upload
3. Return to foreground

**Expected Results:**
- [ ] Files uploaded successfully before task PUT request
- [ ] Large files don't block other tasks indefinitely
- [ ] Upload progress visible (if implemented)
- [ ] File handles released properly after each task
- [ ] Handoff doesn't corrupt in-progress uploads
- [ ] All 4 tasks `completed`

---

### 3.9 Mixed Task Types (With and Without Files)
**Preconditions:** App in foreground, Online
**Steps:**
1. Queue: Task-A (no file), Task-B (with file), Task-C (no file), Task-D (with file)
2. Process all tasks
3. Move to background mid-processing

**Expected Results:**
- [ ] Tasks process in queue order regardless of type
- [ ] File tasks: upload first, then API call
- [ ] Non-file tasks: API call only
- [ ] No reordering based on task complexity
- [ ] All 4 tasks `completed`

---

## 4. OS DIFFERENCES

### 4.1 Android-Specific

#### 4.1.1 Foreground Service Notification
**Expected Results:**
- [ ] Persistent notification while background service running
- [ ] Notification shows accurate progress (X/total tasks)
- [ ] Tapping notification opens app correctly (singleTask launch mode)
- [ ] Notification dismissed after all tasks complete

#### 4.1.2 Boot Completed Recovery
**Steps:**
1. Queue tasks
2. Force terminate app
3. Reboot device
4. Go online

**Expected Results:**
- [ ] WorkManager triggers after boot (`RECEIVE_BOOT_COMPLETED`)
- [ ] Background service starts
- [ ] Pending tasks resume processing in FIFO order
- [ ] Notifications appear as expected

#### 4.1.3 Doze Mode / App Standby
**Steps:**
1. Queue tasks
2. Leave device idle for extended period
3. Eventually check results

**Expected Results:**
- [ ] Foreground service exempt from Doze restrictions
- [ ] Tasks continue even in Doze mode
- [ ] WorkManager respects network constraints in Doze

#### 4.1.4 Battery Optimization
**Steps:**
1. Enable battery optimization for app
2. Queue tasks and background

**Expected Results:**
- [ ] Foreground service still runs (due to `FOREGROUND_SERVICE_DATA_SYNC`)
- [ ] User may be prompted to disable battery optimization (optional UX)

---

### 4.2 iOS-Specific

#### 4.2.1 Background Fetch (30-second limit)
**Steps:**
1. Queue tasks
2. Move to background
3. Monitor processing

**Expected Results:**
- [ ] Background processing limited to ~30 seconds per wake
- [ ] Tasks processed in batches across multiple wakes
- [ ] Progress persisted between wakes (SharedPreferences)
- [ ] Task ordering preserved across wakes (FIFO)
- [ ] Eventually all tasks complete (may take longer than Android)

#### 4.2.2 App Suspension
**Steps:**
1. Queue tasks
2. Move to background
3. System suspends app (memory pressure)

**Expected Results:**
- [ ] Queue state persisted before suspension
- [ ] When resumed, processing continues from where it left off
- [ ] Task ordering preserved
- [ ] No task corruption

#### 4.2.3 Notification Strategy
**Status:** 🔴 TO DO - Needs further research and decision

**Options to Evaluate:**
- [ ] Completion notifications only (simpler, more reliable)
- [ ] Best-effort progress via local notifications during background fetch
- [ ] Silent push recovery for server-triggered wake-ups

**Questions to Answer:**
- What's the best UX given iOS limitations?
- Is server-side infrastructure available for silent push?
- How to handle users who disable notifications?

#### 4.2.4 iOS Background Task Limitations Summary
| Feature | iOS Behavior | Android Comparison |
|---------|-------------|-------------------|
| Background execution time | ~30 seconds per wake | Unlimited (foreground service) |
| Persistent notification | Not supported | Supported |
| WorkManager equivalent | BGTaskScheduler (limited) | Full WorkManager support |
| Wake on network change | Requires silent push | WorkManager handles natively |
| Processing guarantee | Best-effort | Guaranteed (foreground service) |

---

## 5. FAILURE SCENARIOS

### 5.1 API Failure (Server Error)
**Steps:**
1. Queue tasks
2. Server returns 500 error

**Expected Results:**
- [ ] Task marked as `failed` with error message
- [ ] Other tasks continue processing (in FIFO order)
- [ ] Failed task visible in UI with error details
- [ ] Completion notification shows "X completed, Y failed"

### 5.2 Network Timeout
**Steps:**
1. Queue tasks
2. Network extremely slow (timeout occurs)

**Expected Results:**
- [ ] Task fails gracefully after timeout
- [ ] Error captured and stored with task
- [ ] Processing continues with next task

### 5.3 Invalid File Attachment
**Steps:**
1. Queue task with corrupted/inaccessible file
2. Process task

**Expected Results:**
- [ ] File upload fails gracefully
- [ ] Task marked as `failed` with clear error message
- [ ] Other tasks unaffected
- [ ] Processing continues with next task

### 5.4 Partial File Upload (Connection Lost Mid-Upload)
**Steps:**
1. Queue task with large file
2. Start processing
3. Kill network mid-upload

**Expected Results:**
- [ ] Upload fails gracefully (no partial files on server)
- [ ] Task marked as `failed` OR reset to `pending` for retry
- [ ] File not corrupted locally
- [ ] When network returns, task can be retried

---

## 6. TASK ORDERING RULES

### Summary of FIFO Guarantees:
| Scenario | FIFO Preserved? | Notes |
|----------|-----------------|-------|
| Normal processing | ✅ Yes | Sequential, one at a time |
| Foreground → Background handoff | ✅ Yes | Current task finishes, queue order maintained |
| Background → Foreground handoff | ✅ Yes | Background yields, foreground continues in order |
| App killed and recovered | ✅ Yes | In-progress task handled, others remain in order |
| New tasks added mid-processing | ✅ Yes | New tasks appended to end of queue |
| Offline → Online | ✅ Yes | Queue resumes from where it paused |
| Mixed task types (file/no-file) | ✅ Yes | No reordering based on task complexity |

### Edge Cases for Ordering:
- [ ] Verify completed tasks are never reprocessed
- [ ] Verify failed tasks don't block queue (processing continues)
- [ ] Verify multiple handoffs don't corrupt queue order

---

## Questions to Discuss

1. **Retry Logic:** Should failed tasks auto-retry? How many times? Exponential backoff?

2. **Offline Duration:** How long should tasks remain in queue? 24 hours? Forever?

3. **Notification Granularity:**
   - Show notification for each task completion?
   - Only show summary at the end?
   - Show percentage progress?

4. **Cancellation:** Can users cancel pending tasks? In-progress tasks?

5. **iOS Background Mode:**
   - Use BGTaskScheduler for more reliable background processing?
   - Silent push notifications for recovery?

6. **Error Visibility:** How should failed tasks be surfaced to users?

---

## Implementation Notes

### Key Files to Test:
- `lib/services/sync_coordinator.dart` - Lifecycle handling
- `lib/services/task_processor.dart` - Processing logic
- `lib/services/background_service.dart` - Background isolate
- `lib/services/watchdog_service.dart` - Recovery mechanism
- `lib/services/notification_manager.dart` - Notifications

### Testing Tools Needed:
- Network condition simulator (Android: Network Link Conditioner, iOS: Developer settings)
- Memory pressure simulation
- Background execution monitoring
- Battery usage profiling
