# 練習提醒通知 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 用本地通知做「每日提醒（預設關）＋找回提醒（預設開）」，首次練完後在首頁詢問是否開啟，設定頁可開關與改時間。

**Architecture:** 所有「何時發」的規則放在純 Dart 的 `ReminderPlanner`。`PracticeReminderController` 從 `AppServices` 讀取設定與全裝置的作答紀錄，算出排程後交給 `ReminderScheduler`。`ReminderScheduler` 是唯一碰 iOS 通知系統的薄層，每次都整批替換已排的通知。觸發重排的時機有四個：App 啟動、回到前景、存下一次作答、語言或設定改變。

**Tech Stack:** Flutter 3.47 / Dart 3.13、`flutter_local_notifications`（用 `flutter pub add` 取最新版）、`timezone`、sqflite（`app_preferences`）。

**Spec:** `docs/superpowers/specs/2026-12-03-practice-reminder-design.md`

## Global Constraints

- 每日提醒預設關、找回提醒預設開，提醒時間預設 19:30。
- 每日提醒最多排未來 7 天；今天已有任一學習者完成每日任務（`DailyMission.targetCount` = 5 題）就不發今天那則。
- 找回提醒排在「最後一天練習日 + 2、5、14 天」的提醒時間，之後不再發；同一天已有每日提醒就不排找回提醒。
- 一次最多 10 則通知（每日 7 則＋找回 3 則），遠低於 iOS 64 則的上限。
- 文案有 zh_TW／zh_CN／en／ja 四種語言；不點名、不用罪惡感字眼、不提購買。
- 不 mock 本機能跑的東西：資料庫用 `MathSpringDatabase.openInMemory()`。只有 `ReminderScheduler` 可以用 fake，因為 flutter test 無法呼叫 iOS 通知系統，fake 的測試檔要寫明理由。
- commit 訊息用繁體中文，不加 Co-Authored-By。

## Review Focus

1. **跨過午夜**：23:59 練習完，00:01 重排時，「今天」是新的一天，不能沿用昨天已完成任務的判斷。由 Task 1 測試 `today mission status is evaluated per calendar day` 涵蓋。
2. **現在已過今天的提醒時間**：例如 21:00 打開 App，今天 19:30 那則不能排（排在過去的時間會立刻跳出來或直接報錯）。由 Task 1 測試 `never schedules a time that has passed` 涵蓋。
3. **從沒練過的新使用者**：沒有找回提醒；每日提醒開著時仍然照排，不會當掉。由 Task 1 測試 `no activity yet gives no win-back reminders` 涵蓋。
4. **連續天數已經斷掉**：最後練習是 3 天前，`currentStreak` 仍是當時的數字，文案不能顯示「已經連續 4 天了」。由 Task 1 測試 `streak copy only while the streak is alive on that day` 涵蓋。
5. **權限被拒絕**：controller 照樣計算，但不得呼叫排程；設定頁顯示「已在系統設定關閉」。由 Task 3 測試 `denied permission schedules nothing` 與 Task 5 的 widget 測試涵蓋。

---

### Task 1: ReminderPlanner（純規則）

**Files:**
- Create: `lib/services/reminder_planner.dart`
- Test: `test/reminder_planner_test.dart`

**Interfaces:**
- Produces:
  ```dart
  class ReminderSettings {
    const ReminderSettings({this.winBackEnabled = true, this.dailyEnabled = false, this.hour = 19, this.minute = 30});
    final bool winBackEnabled; final bool dailyEnabled; final int hour; final int minute;
    ReminderSettings copyWith({bool? winBackEnabled, bool? dailyEnabled, int? hour, int? minute});
  }
  class ReminderActivity {
    const ReminderActivity({this.lastPracticeDay, this.todayMissionComplete = false, this.streakAtLastPracticeDay = 0});
    final DateTime? lastPracticeDay;      // 本地日期（年月日），null = 從沒練過
    final bool todayMissionComplete;      // 針對 plan() 的 now 那一天
    final int streakAtLastPracticeDay;    // LearningActivitySummary.currentStreak
  }
  enum ReminderKind { daily, winBack }
  class PlannedReminder {
    const PlannedReminder({required this.id, required this.at, required this.kind, required this.streak});
    final int id; final DateTime at; final ReminderKind kind;
    final int streak; // >0 時文案帶連續天數；0 = 通用文案
  }
  class ReminderPlanner { static List<PlannedReminder> plan({required DateTime now, required ReminderActivity activity, required ReminderSettings settings}); }
  ```
- id 規則：每日 `100 + 距今天數(0..6)`；找回 `200 + n`（n ∈ {2, 5, 14}）。

- [ ] **Step 1: 寫失敗測試**。now 固定為 `DateTime(2026, 12, 3, 10)`，以下每個測試名就是規則：
  - `defaults schedule only win-back at day 2, 5, 14 at 19:30`：lastPracticeDay = 12/3 → `at` 分別為 12/5、12/8、12/17 的 19:30，種類都是 winBack，id 為 202、205、214。
  - `daily reminders cover the next 7 days when enabled`：dailyEnabled、任務未完成 → 12/3 到 12/9 共 7 則 19:30 的 daily。
  - `completed mission skips today only`：todayMissionComplete = true → daily 從 12/4 開始，共 6 則。
  - `win-back is dropped on days already covered by daily`：dailyEnabled 且 lastPracticeDay = 12/3 → winBack 只剩 214。
  - `never schedules a time that has passed`：now = 12/3 21:00、dailyEnabled → 沒有 12/3 那則；lastPracticeDay = 11/1 → 三則找回提醒都已過，全部不排。
  - `today mission status is evaluated per calendar day`：now = 12/4 00:01、todayMissionComplete = false、lastPracticeDay = 12/3 → 12/4 19:30 那則 daily 有排。
  - `no activity yet gives no win-back reminders`：lastPracticeDay = null、預設設定 → 空清單；開 daily → 7 則。
  - `streak copy only while the streak is alive on that day`：lastPracticeDay = 12/3、streak = 4、dailyEnabled、今天未完成 → 12/3 那則 streak = 4、12/4 那則 streak = 4（昨天有練）、12/5 起 streak = 0；lastPracticeDay = 11/30 → 全部 streak = 0。winBack 一律 streak = 0。
  - `custom time is used`：hour = 7、minute = 5 → 每則的時間都是 07:05。
- [ ] **Step 2: 執行** `flutter test test/reminder_planner_test.dart`。預期：編譯失敗（找不到 `reminder_planner.dart`）。
- [ ] **Step 3: 實作** `ReminderPlanner.plan`。時間用 `DateTime(y, m, d, hour, minute)`（本地時間，日光節約由 OS 處理），只保留 `isAfter(now)` 的結果；回傳依 `at` 排序。
- [ ] **Step 4: 執行同一指令**。預期：全部 PASS。
- [ ] **Step 5: Commit** `feat: 練習提醒的發送規則`

### Task 2: AppServices 的提醒設定與全裝置活動

**Files:**
- Modify: `lib/data/local/app_services.dart`（加在 `saveLocalePreference` 之後）
- Test: `test/local_database_test.dart`（新 group `practice reminder data`）

**Interfaces:**
- Consumes：Task 1 的 `ReminderSettings`、`ReminderActivity`。
- Produces：
  ```dart
  Future<ReminderSettings> loadReminderSettings();
  Future<void> saveReminderSettings(ReminderSettings settings);
  Future<bool> hasAnsweredReminderPrompt();
  Future<void> markReminderPromptAnswered();
  Future<ReminderActivity> getDeviceReminderActivity({DateTime? now});
  final ValueNotifier<int> answerSessionsSaved; // 每次 saveAnswerSession 完成後 +1
  ```
- 偏好 key：`reminder_win_back`（'1'/'0'）、`reminder_daily`、`reminder_time`（'HH:mm'）、`reminder_prompt_answered`（'1'）。沒有 repository 時沿用既有的 in-memory 欄位寫法（同 `_localeTag`）。
- `getDeviceReminderActivity`：對 `learnerProfiles` 每位學習者取 `getLearnerLearningActivitySummary` 與 `getLearnerDailyMissionProgress(date: now)`。`lastPracticeDay` 取所有學習者 `days` 鍵的最大值；`streakAtLastPracticeDay` 取最後練習日等於該最大值的學習者中最大的 `currentStreak`；`todayMissionComplete` 只要任一學習者 `isComplete` 即為 true。

- [ ] **Step 1: 寫失敗測試**，全部用真實的 in-memory DB，並透過 `createLearner`、`saveAnswerSession` 建資料：
  - `reminder settings default to win-back on, daily off, 19:30`
  - `reminder settings survive reopening the services`：存 daily = true、07:05，用新的 `AppServices` 實例接同一個 DB，讀回來相同。
  - `prompt answered flag persists`
  - `device activity merges all learners`：兩位學習者，A 在 12/1 練 2 題，B 在 12/2 練 5 題（12/1 也有練）→ lastPracticeDay = 12/2、streak = 2；now = 12/2 時 todayMissionComplete = true，now = 12/3 時為 false。
  - `saving an answer session bumps answerSessionsSaved`
- [ ] **Step 2: 執行** `flutter test test/local_database_test.dart`。預期：編譯失敗（方法不存在）。
- [ ] **Step 3: 依上面的 Interfaces 實作。**
- [ ] **Step 4: 執行同一指令**。預期：PASS。
- [ ] **Step 5: Commit** `feat: 儲存練習提醒設定並彙整全裝置的練習紀錄`

### Task 3: ReminderScheduler 與 PracticeReminderController

**Files:**
- Create: `lib/services/reminder_scheduler.dart`（抽象介面＋`NoopReminderScheduler`，比照 `NoopMonetizationService`）
- Create: `lib/services/local_notifications_reminder_scheduler.dart`（真實實作）
- Create: `lib/services/practice_reminder_controller.dart`
- Modify: `lib/src/app_strings.dart`（通知文案）
- Create: `test/support/recording_reminder_scheduler.dart`（fake，檔頭註明：flutter test 無法呼叫 iOS UNUserNotificationCenter）
- Test: `test/practice_reminder_controller_test.dart`

**Interfaces:**
- Consumes：Task 1 的 `ReminderPlanner`，Task 2 的 `AppServices` 方法。
- Produces：
  ```dart
  class ReminderNotification { const ReminderNotification({required this.id, required this.at, required this.title, required this.body}); final int id; final DateTime at; final String title; final String body; }
  abstract class ReminderScheduler {
    Future<bool> requestPermission();           // iOS 只在第一次跳系統視窗；之後回傳目前狀態
    Future<bool> hasPermission();
    Future<void> replaceAll(List<ReminderNotification> notifications); // 先 cancelAll 再排
    Future<void> openSystemSettings();
  }
  class PracticeReminderController {
    PracticeReminderController({required AppServices services, required ReminderScheduler scheduler, required Locale Function() locale, DateTime Function()? clock});
    final ValueNotifier<bool> promptPending;      // 練過至少一次、尚未回答詢問卡片
    final ValueNotifier<ReminderSettings> settings;
    final ValueNotifier<bool> permissionDenied;   // 有開開關但系統權限為 false
    Future<void> start();                         // 載入設定、監聽 answerSessionsSaved、refresh
    Future<void> refresh();                       // 計算並 replaceAll；無權限時不呼叫 replaceAll
    Future<void> answerPrompt({required bool accepted});
    Future<void> updateSettings(ReminderSettings next); // 存檔；任一開關從關變開時 requestPermission；然後 refresh
    void dispose();
  }
  ```
- AppStrings 新增：`reminderNotificationTitle`（'MathSpring'），以及：
  - `reminderDailyStreakBody(int n)`：「已經連續 $n 天了，今天的 5 題還在等你。」
  - `reminderDailyBody`：「今天來做 5 題吧！」
  - `reminderWinBackBodies`：兩句，「好幾天沒見了，來挑戰一題吧！」「新的一題在等你。」，依 id 輪替。

  四種語言都要有，zh_CN 由 zh_TW 轉成簡體字寫法。
- 真實實作：`flutter_local_notifications` 的 `zonedSchedule`，時間用 `tz.TZDateTime.from(at.toUtc(), tz.UTC)`（本地時間轉 UTC 已含日光節約，所以不需要時區資料庫與裝置時區名稱）。初始化 iOS 時三個 request*Permission 都設 false，改由 `requestPermission()` 主動要求。`openSystemSettings` 用既有的 `url_launcher` 開 `app-settings:`。

- [ ] **Step 1: 寫失敗測試**，用真實 in-memory DB 的 `AppServices` 加上 fake scheduler，clock 固定：
  - `first saved practice raises the prompt once`：存一次作答後，`promptPending` 為 true；`answerPrompt(accepted: false)` 之後為 false，再存一次作答仍為 false。
  - `accepting the prompt requests permission and schedules`：fake 授權為 true → `replaceAll` 收到 3 則找回提醒，內文是 zh_TW 文案。
  - `denied permission schedules nothing`：fake 拒絕 → `replaceAll` 沒被呼叫，`permissionDenied` 為 true。
  - `saving practice reschedules`：存作答後，fake 收到新的一批通知，時間以新的最後練習日計算。
  - `turning daily on requests permission and adds daily reminders`
  - `notification text follows the app locale`：locale 回傳 `Locale('en')` → 內文是英文。
  - `reminder copy covers every supported locale`：四種語言的三組字串都不為空，而且都不含「買」「buy」「購入」。
- [ ] **Step 2: 執行** `flutter test test/practice_reminder_controller_test.dart`。預期：編譯失敗。
- [ ] **Step 3: 執行 `flutter pub add flutter_local_notifications timezone`，再依 Interfaces 實作。**
- [ ] **Step 4: 執行同一指令**。預期：PASS。
- [ ] **Step 5: Commit** `feat: 練習提醒排程控制與四語文案`

### Task 4: 接進 App 生命週期與 iOS

**Files:**
- Modify: `lib/main.dart`
  - `MathSpringApp` 加參數 `ReminderScheduler? reminderScheduler`，`null` 時用 `NoopReminderScheduler`。
  - `main()` 傳入 `LocalNotificationsReminderScheduler()`。
  - `_MathSpringAppState` 加上 `WidgetsBindingObserver`：
    - services 準備好後建立 controller 並 `start()`
    - `AppLifecycleState.resumed` 時 `refresh()`
    - `_updateLocale` 之後 `refresh()`（文案語言）
    - dispose 時一併處理
  - 把 controller 傳給 `MathSpringHomePage`。
- Modify: `ios/Runner/AppDelegate.swift`：在 `didFinishLaunchingWithOptions` 設定 `UNUserNotificationCenter.current().delegate = self`（加 `import UserNotifications`）。
- Test: `test/widget_test.dart`

**Interfaces:**
- Consumes：Task 3 的 `PracticeReminderController`、`ReminderScheduler`。
- Produces：`MathSpringHomePage` 新增必填參數 `PracticeReminderController? reminders`（可為 null，代表 services 還沒準備好時不顯示卡片）。

- [ ] **Step 1: 寫失敗測試** `app reschedules reminders when it returns to the foreground`：用 fake scheduler（已授權）＋真實 in-memory DB 的 services 啟動 App，先記下 `replaceAll` 的呼叫次數，再 `tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed)`，呼叫次數要 +1。
- [ ] **Step 2: 執行** `flutter test test/widget_test.dart --plain-name "returns to the foreground"`。預期：FAIL（建構子沒有這個參數）。
- [ ] **Step 3: 實作上述接線。**
- [ ] **Step 4: 執行** `flutter test`（全部）。預期：全部 PASS，既有測試不受影響（預設是 Noop）。
- [ ] **Step 5: Commit** `feat: App 回到前景與作答後自動重排練習提醒`

### Task 5: 首頁詢問卡片與設定頁區塊

**Files:**
- Create: `lib/src/reminder_widgets.dart`（`part of '../main.dart'`；`_ReminderPromptCard`、`_ReminderSettingsSection`），並在 `main.dart` 加上 `part`。
- Modify: `lib/src/home_tabs.dart`：`_PracticeTab` 最上方，用 `ValueListenableBuilder(promptPending)` 顯示卡片。
- Modify: `lib/src/settings_tab.dart`：在語言設定區塊附近加 `_ReminderSettingsSection`。
- Modify: `lib/src/app_strings.dart`：新增以下字串（四種語言）：
  - 卡片標題「練習提醒」、內文「久沒練習時，晚上提醒一下？」、按鈕「好」／「不用了」
  - 設定「久沒練習時提醒」「每日提醒」「提醒時間」「通知已在系統設定關閉」「打開設定」
- Test: `test/widget_test.dart`

- [ ] **Step 1: 寫失敗測試**（en 語系、fake scheduler、真實 in-memory DB）：
  - `reminder prompt appears after the first practice and goes away when answered`：練習分頁一開始沒有卡片；存一次作答後 pump，出現 'Practice reminders'；點 'Not now' 後卡片消失，重新啟動 App 也不再出現。
  - `accepting the reminder prompt schedules win-back reminders`：點 'OK' → fake 收到 3 則通知。
  - `settings shows reminder switches with defaults`：找回提醒開、每日提醒關、時間列隱藏；打開每日提醒後出現 '7:30 PM'。
  - `settings explains when notifications are off in system settings`：fake 拒絕、開啟每日提醒 → 顯示 'Notifications are turned off in Settings' 與 'Open Settings'。
- [ ] **Step 2: 執行** `flutter test test/widget_test.dart --plain-name "reminder"`。預期：FAIL。
- [ ] **Step 3: 實作。** 卡片沿用 `_SectionCard` 樣式；時間用 `showTimePicker`。
- [ ] **Step 4: 執行** `flutter analyze && flutter test`。預期：沒有 issue，全部 PASS。
- [ ] **Step 5: Commit** `feat: 首頁詢問與設定頁的練習提醒開關`

### Task 6: 模擬器實測與文件

**Files:**
- Modify: `docs/daily-reminder-handoff.md`：狀態改為「已實作」，刪掉過時的「廣告收入」段落。
- Modify: `docs/app-store-release-checklist.md`：加一條「送審前在實機確認提醒會跳出」。

- [ ] **Step 1:** 在 iPhone 模擬器上建置執行（`flutter run`），手動走一次：練完一輪 → 首頁出現卡片 → 按「好」→ 系統權限視窗 → 允許。
- [ ] **Step 2:** 暫時把設定時間改成「現在 + 2 分鐘」並打開每日提醒，回到桌面等通知跳出，然後截圖存在 scratchpad。測完改回 19:30，不 commit 測試用的改動。
- [ ] **Step 3:** 執行 `flutter analyze && flutter test`，寫測試報告到 `~/.claude/test-reports/MathSpring_<datetime>_<NN>.md`。
- [ ] **Step 4: Commit** `docs: 練習提醒已實作，更新交接與送審清單`
