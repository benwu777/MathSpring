/// A notification ready to hand to the system.
class ReminderNotification {
  const ReminderNotification({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;
}

/// The only place reminders touch the platform notification system.
abstract class ReminderScheduler {
  /// iOS shows the system dialog only the first time; later calls return the
  /// current answer without asking again.
  Future<bool> requestPermission();

  Future<bool> hasPermission();

  /// Cancels everything already scheduled, then schedules [notifications].
  Future<void> replaceAll(List<ReminderNotification> notifications);

  Future<void> openSystemSettings();
}

/// Used when no platform scheduler is wired in (widget tests, previews).
class NoopReminderScheduler implements ReminderScheduler {
  const NoopReminderScheduler();

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<bool> hasPermission() async => false;

  @override
  Future<void> replaceAll(List<ReminderNotification> notifications) async {}

  @override
  Future<void> openSystemSettings() async {}
}
