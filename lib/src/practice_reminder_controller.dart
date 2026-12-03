part of '../main.dart';

/// Keeps the scheduled practice reminders in step with what the learners did.
///
/// Rules live in [ReminderPlanner]; this class loads the inputs, turns plans
/// into localized notifications and swaps them in whenever something changes.
class PracticeReminderController {
  PracticeReminderController({
    required this.services,
    required this.scheduler,
    required Locale Function() locale,
    DateTime Function()? clock,
  })  : _locale = locale,
        _clock = clock ?? DateTime.now;

  final AppServices services;
  final ReminderScheduler scheduler;
  final Locale Function() _locale;
  final DateTime Function() _clock;

  /// Someone has practiced, and the "remind me?" card has not been answered.
  final ValueNotifier<bool> promptPending = ValueNotifier<bool>(false);
  final ValueNotifier<ReminderSettings> settings =
      ValueNotifier<ReminderSettings>(const ReminderSettings());

  /// A reminder is switched on but iOS notifications are off for the app.
  final ValueNotifier<bool> permissionDenied = ValueNotifier<bool>(false);

  bool _promptAnswered = false;
  bool _started = false;
  Future<void> _pending = Future<void>.value();

  Future<void> start() async {
    settings.value = await services.loadReminderSettings();
    _promptAnswered = await services.hasAnsweredReminderPrompt();
    if (!_promptAnswered) {
      final ReminderActivity activity =
          await services.getDeviceReminderActivity(now: _clock());
      promptPending.value = activity.lastPracticeDay != null;
    }
    if (!_started) {
      _started = true;
      services.answerSessionsSaved.addListener(_onPracticeSaved);
    }
    await refresh();
  }

  void _onPracticeSaved() {
    if (!_promptAnswered) {
      promptPending.value = true;
    }
    refresh();
  }

  /// Recomputes and replaces every scheduled reminder. Calls are serialized so
  /// an older computation never overwrites a newer one.
  ///
  /// A failure (platform error, database error) is reported and swallowed so
  /// the next refresh still runs; otherwise one error would stop reminders
  /// until the next cold start.
  Future<void> refresh() => _pending = _pending
          .then((_) => _refresh())
          .catchError((Object error, StackTrace stack) {
        debugPrint('Practice reminders: refresh failed: $error\n$stack');
      });

  Future<void> _refresh() async {
    final ReminderSettings current = settings.value;
    final bool anyOn = current.winBackEnabled || current.dailyEnabled;
    final bool granted = await scheduler.hasPermission();
    permissionDenied.value = _promptAnswered && anyOn && !granted;
    if (!granted) {
      return;
    }
    final DateTime now = _clock();
    final List<PlannedReminder> plans = ReminderPlanner.plan(
      now: now,
      activity: await services.getDeviceReminderActivity(now: now),
      settings: current,
    );
    final AppStrings strings = AppStrings(_locale());
    await scheduler.replaceAll(<ReminderNotification>[
      for (final PlannedReminder plan in plans)
        ReminderNotification(
          id: plan.id,
          at: plan.at,
          title: strings.reminderNotificationTitle,
          body: switch (plan.kind) {
            ReminderKind.daily => plan.streak > 0
                ? strings.reminderDailyStreakBody(plan.streak)
                : strings.reminderDailyBody,
            ReminderKind.winBack => strings.reminderWinBackBody(plan.id),
          },
        ),
    ]);
  }

  Future<void> answerPrompt({required bool accepted}) async {
    await _markAnswered();
    if (accepted) {
      final ReminderSettings current = settings.value;
      if (!current.winBackEnabled && !current.dailyEnabled) {
        // "Turn on" must turn something on, even if a switch was flipped off
        // in settings before the first practice.
        final ReminderSettings on = current.copyWith(winBackEnabled: true);
        await services.saveReminderSettings(on);
        settings.value = on;
      }
      await scheduler.requestPermission();
    } else {
      // Keep the settings switches truthful: declining means no reminders.
      final ReminderSettings off =
          settings.value.copyWith(winBackEnabled: false, dailyEnabled: false);
      await services.saveReminderSettings(off);
      settings.value = off;
    }
    await refresh();
  }

  Future<void> updateSettings(ReminderSettings next) async {
    final ReminderSettings previous = settings.value;
    await services.saveReminderSettings(next);
    settings.value = next;
    final bool turnedOn = (next.winBackEnabled && !previous.winBackEnabled) ||
        (next.dailyEnabled && !previous.dailyEnabled);
    if (turnedOn) {
      await _markAnswered();
      await scheduler.requestPermission();
    }
    await refresh();
  }

  Future<void> openSystemSettings() => scheduler.openSystemSettings();

  Future<void> _markAnswered() async {
    if (!_promptAnswered) {
      _promptAnswered = true;
      await services.markReminderPromptAnswered();
    }
    promptPending.value = false;
  }

  void dispose() {
    if (_started) {
      services.answerSessionsSaved.removeListener(_onPracticeSaved);
    }
    promptPending.dispose();
    settings.dispose();
    permissionDenied.dispose();
  }
}
