import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:mathspring/services/reminder_scheduler.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

/// Local notifications on iOS through flutter_local_notifications.
///
/// Times are converted to a UTC instant before scheduling: a local
/// `DateTime(y, m, d, 19, 30)` already carries the right daylight-saving
/// offset for that date, so no time-zone database or device zone name is
/// needed.
class LocalNotificationsReminderScheduler implements ReminderScheduler {
  LocalNotificationsReminderScheduler({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _ready;

  Future<void> _ensureInitialized() => _ready ??= _plugin
      .initialize(
        settings: const InitializationSettings(
          iOS: DarwinInitializationSettings(
            // Ask only when the user agrees in the app, not at launch.
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
      )
      .then((_) {});

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> requestPermission() async {
    await _ensureInitialized();
    return await _ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  @override
  Future<bool> hasPermission() async {
    await _ensureInitialized();
    return (await _ios?.checkPermissions())?.isEnabled ?? false;
  }

  @override
  Future<void> replaceAll(List<ReminderNotification> notifications) async {
    await _ensureInitialized();
    await _plugin.cancelAll();
    for (final ReminderNotification notification in notifications) {
      // The plan was computed a moment ago; a time that has slipped into the
      // past would make zonedSchedule throw and drop the rest of the batch.
      if (!notification.at.isAfter(DateTime.now())) {
        continue;
      }
      await _plugin.zonedSchedule(
        id: notification.id,
        title: notification.title,
        body: notification.body,
        scheduledDate: tz.TZDateTime.from(notification.at.toUtc(), tz.UTC),
        notificationDetails: const NotificationDetails(
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  @override
  Future<void> openSystemSettings() async {
    await launchUrl(Uri.parse('app-settings:'));
  }
}
