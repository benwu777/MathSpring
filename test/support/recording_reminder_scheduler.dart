import 'package:mathspring/services/reminder_scheduler.dart';

/// Stands in for the iOS notification center.
///
/// Why a fake: `flutter test` runs on the host VM, where
/// UNUserNotificationCenter (reached through flutter_local_notifications'
/// platform channel) does not exist. Only this outermost boundary is faked;
/// the planner, AppServices and the database stay real.
class RecordingReminderScheduler implements ReminderScheduler {
  RecordingReminderScheduler({this.grants = true});

  /// What the system answers when asked for permission.
  bool grants;
  bool _granted = false;
  int permissionRequests = 0;
  int settingsOpened = 0;

  /// How many upcoming replaceAll calls should fail, like a platform error.
  int failNextReplaceAll = 0;
  final List<List<ReminderNotification>> batches =
      <List<ReminderNotification>>[];

  List<ReminderNotification>? get lastBatch =>
      batches.isEmpty ? null : batches.last;

  @override
  Future<bool> requestPermission() async {
    permissionRequests += 1;
    _granted = grants;
    return _granted;
  }

  @override
  Future<bool> hasPermission() async => _granted;

  @override
  Future<void> replaceAll(List<ReminderNotification> notifications) async {
    if (failNextReplaceAll > 0) {
      failNextReplaceAll -= 1;
      throw StateError('platform refused the schedule');
    }
    batches.add(List<ReminderNotification>.of(notifications));
  }

  @override
  Future<void> openSystemSettings() async {
    settingsOpened += 1;
  }
}
