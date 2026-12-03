import 'package:flutter_test/flutter_test.dart';
import 'package:mathspring/services/reminder_planner.dart';

void main() {
  final DateTime morning = DateTime(2026, 12, 3, 10);
  final DateTime dec3 = DateTime(2026, 12, 3);

  List<PlannedReminder> plan({
    DateTime? now,
    DateTime? lastPracticeDay,
    bool todayMissionComplete = false,
    int streak = 0,
    ReminderSettings settings = const ReminderSettings(),
  }) =>
      ReminderPlanner.plan(
        now: now ?? morning,
        activity: ReminderActivity(
          lastPracticeDay: lastPracticeDay,
          todayMissionComplete: todayMissionComplete,
          streakAtLastPracticeDay: streak,
        ),
        settings: settings,
      );

  const ReminderSettings dailyOn = ReminderSettings(dailyEnabled: true);

  test('defaults schedule only win-back at day 2, 5, 14 at 19:30', () {
    final List<PlannedReminder> result = plan(lastPracticeDay: dec3);
    expect(result.map((PlannedReminder r) => r.at), <DateTime>[
      DateTime(2026, 12, 5, 19, 30),
      DateTime(2026, 12, 8, 19, 30),
      DateTime(2026, 12, 17, 19, 30),
    ]);
    expect(result.map((PlannedReminder r) => r.kind),
        everyElement(ReminderKind.winBack));
    expect(result.map((PlannedReminder r) => r.id), <int>[202, 205, 214]);
  });

  test('daily reminders cover the next 7 days when enabled', () {
    final List<PlannedReminder> daily = plan(settings: dailyOn)
        .where((PlannedReminder r) => r.kind == ReminderKind.daily)
        .toList();
    expect(daily.map((PlannedReminder r) => r.at), <DateTime>[
      for (int d = 3; d <= 9; d++) DateTime(2026, 12, d, 19, 30),
    ]);
    expect(daily.map((PlannedReminder r) => r.id),
        <int>[100, 101, 102, 103, 104, 105, 106]);
  });

  test('completed mission skips today only', () {
    final List<PlannedReminder> daily =
        plan(settings: dailyOn, todayMissionComplete: true)
            .where((PlannedReminder r) => r.kind == ReminderKind.daily)
            .toList();
    expect(daily.length, 6);
    expect(daily.first.at, DateTime(2026, 12, 4, 19, 30));
  });

  test('win-back is dropped on days already covered by daily', () {
    final List<PlannedReminder> winBack =
        plan(settings: dailyOn, lastPracticeDay: dec3)
            .where((PlannedReminder r) => r.kind == ReminderKind.winBack)
            .toList();
    expect(winBack.map((PlannedReminder r) => r.id), <int>[214]);
  });

  test('never schedules a time that has passed', () {
    final List<PlannedReminder> evening =
        plan(now: DateTime(2026, 12, 3, 21), settings: dailyOn);
    expect(evening.first.at, DateTime(2026, 12, 4, 19, 30));
    expect(evening.length, 6);

    expect(plan(lastPracticeDay: DateTime(2026, 11, 1)), isEmpty);
  });

  test('today mission status is evaluated per calendar day', () {
    final List<PlannedReminder> result = plan(
      now: DateTime(2026, 12, 4, 0, 1),
      lastPracticeDay: dec3,
      settings: dailyOn,
    );
    expect(result.first.kind, ReminderKind.daily);
    expect(result.first.at, DateTime(2026, 12, 4, 19, 30));
  });

  test('no activity yet gives no win-back reminders', () {
    expect(plan(), isEmpty);
    expect(plan(settings: dailyOn).length, 7);
  });

  test('streak copy only while the streak is alive on that day', () {
    final List<PlannedReminder> alive =
        plan(settings: dailyOn, lastPracticeDay: dec3, streak: 4);
    final Map<DateTime, int> dailyStreaks = <DateTime, int>{
      for (final PlannedReminder r in alive)
        if (r.kind == ReminderKind.daily) r.at: r.streak,
    };
    expect(dailyStreaks[DateTime(2026, 12, 3, 19, 30)], 4);
    expect(dailyStreaks[DateTime(2026, 12, 4, 19, 30)], 4);
    expect(dailyStreaks[DateTime(2026, 12, 5, 19, 30)], 0);
    expect(
        alive
            .where((PlannedReminder r) => r.kind == ReminderKind.winBack)
            .map((PlannedReminder r) => r.streak),
        everyElement(0));

    final List<PlannedReminder> broken = plan(
        settings: dailyOn, lastPracticeDay: DateTime(2026, 11, 30), streak: 4);
    expect(broken.map((PlannedReminder r) => r.streak), everyElement(0));
  });

  test('custom time is used', () {
    final List<PlannedReminder> result = plan(
      lastPracticeDay: dec3,
      settings: const ReminderSettings(dailyEnabled: true, hour: 7, minute: 5),
      now: DateTime(2026, 12, 3, 6),
    );
    expect(result, isNotEmpty);
    for (final PlannedReminder r in result) {
      expect(r.at.hour, 7);
      expect(r.at.minute, 5);
    }
  });

  test('win-back stays off when disabled', () {
    expect(
      plan(
          lastPracticeDay: dec3,
          settings: const ReminderSettings(winBackEnabled: false)),
      isEmpty,
    );
  });

  test('a one-day streak is not mentioned', () {
    final List<PlannedReminder> result =
        plan(settings: dailyOn, lastPracticeDay: dec3, streak: 1);
    expect(result.map((PlannedReminder r) => r.streak), everyElement(0));
  });
}
