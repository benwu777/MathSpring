/// Decides when practice reminders fire. Pure rules, no platform calls.
///
/// Two kinds (see docs/superpowers/specs/2026-12-03-practice-reminder-design.md):
/// - daily: off by default; the next 7 evenings, skipping today once today's
///   mission is done. Stops by itself if the app is not opened for a week.
/// - win-back: on by default; 2, 5 and 14 days after the last practice day,
///   then silence. Skipped on days a daily reminder already covers.
class ReminderSettings {
  const ReminderSettings({
    this.winBackEnabled = true,
    this.dailyEnabled = false,
    this.hour = 19,
    this.minute = 30,
  });

  final bool winBackEnabled;
  final bool dailyEnabled;
  final int hour;
  final int minute;

  ReminderSettings copyWith({
    bool? winBackEnabled,
    bool? dailyEnabled,
    int? hour,
    int? minute,
  }) =>
      ReminderSettings(
        winBackEnabled: winBackEnabled ?? this.winBackEnabled,
        dailyEnabled: dailyEnabled ?? this.dailyEnabled,
        hour: hour ?? this.hour,
        minute: minute ?? this.minute,
      );

  @override
  bool operator ==(Object other) =>
      other is ReminderSettings &&
      other.winBackEnabled == winBackEnabled &&
      other.dailyEnabled == dailyEnabled &&
      other.hour == hour &&
      other.minute == minute;

  @override
  int get hashCode => Object.hash(winBackEnabled, dailyEnabled, hour, minute);
}

class ReminderActivity {
  const ReminderActivity({
    this.lastPracticeDay,
    this.todayMissionComplete = false,
    this.streakAtLastPracticeDay = 0,
  });

  /// Local calendar day of the most recent answer on this device; null when
  /// nobody has practiced yet.
  final DateTime? lastPracticeDay;

  /// Whether any learner finished the daily mission on the planning day.
  final bool todayMissionComplete;

  /// Streak length ending on [lastPracticeDay].
  final int streakAtLastPracticeDay;
}

enum ReminderKind { daily, winBack }

class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.at,
    required this.kind,
    required this.streak,
  });

  final int id;
  final DateTime at;
  final ReminderKind kind;

  /// Above zero when the copy should mention the running streak.
  final int streak;
}

class ReminderPlanner {
  const ReminderPlanner._();

  static const int dailyDays = 7;
  static const List<int> winBackAfterDays = <int>[2, 5, 14];

  static List<PlannedReminder> plan({
    required DateTime now,
    required ReminderActivity activity,
    required ReminderSettings settings,
  }) {
    final DateTime today = _day(now);
    final DateTime? lastDay = activity.lastPracticeDay == null
        ? null
        : _day(activity.lastPracticeDay!);
    final List<PlannedReminder> result = <PlannedReminder>[];
    final Set<DateTime> dailyDates = <DateTime>{};

    if (settings.dailyEnabled) {
      for (int offset = 0; offset < dailyDays; offset++) {
        if (offset == 0 && activity.todayMissionComplete) {
          continue;
        }
        final DateTime day = _addDays(today, offset);
        final DateTime at = _at(day, settings);
        if (!at.isAfter(now)) {
          continue;
        }
        dailyDates.add(day);
        result.add(PlannedReminder(
          id: 100 + offset,
          at: at,
          kind: ReminderKind.daily,
          streak: _liveStreak(day, lastDay, activity.streakAtLastPracticeDay),
        ));
      }
    }

    if (settings.winBackEnabled && lastDay != null) {
      for (final int after in winBackAfterDays) {
        final DateTime day = _addDays(lastDay, after);
        final DateTime at = _at(day, settings);
        if (dailyDates.contains(day) || !at.isAfter(now)) {
          continue;
        }
        result.add(PlannedReminder(
          id: 200 + after,
          at: at,
          kind: ReminderKind.winBack,
          streak: 0,
        ));
      }
    }

    result.sort((PlannedReminder a, PlannedReminder b) => a.at.compareTo(b.at));
    return result;
  }

  /// "1 day in a row" says nothing, so only streaks of this length or more
  /// are mentioned in the copy.
  static const int minStreakToMention = 2;

  /// The streak is still alive on [day] if the last practice was that day or
  /// the day before.
  static int _liveStreak(DateTime day, DateTime? lastDay, int streak) {
    if (lastDay == null || streak < minStreakToMention) {
      return 0;
    }
    final bool alive = lastDay == day || _addDays(lastDay, 1) == day;
    return alive ? streak : 0;
  }

  static DateTime _day(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  // Calendar arithmetic (not Duration) so DST days stay on the same wall time.
  static DateTime _addDays(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);

  static DateTime _at(DateTime day, ReminderSettings settings) =>
      DateTime(day.year, day.month, day.day, settings.hour, settings.minute);
}
