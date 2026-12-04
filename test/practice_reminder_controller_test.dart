import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mathspring/data/local/answer_session_repository.dart';
import 'package:mathspring/data/local/app_preferences_repository.dart';
import 'package:mathspring/data/local/app_services.dart';
import 'package:mathspring/data/local/learner_profile_repository.dart';
import 'package:mathspring/data/local/mathspring_database.dart';
import 'package:mathspring/data/local/question_progress_repository.dart';
import 'package:mathspring/main.dart';
import 'package:mathspring/models/answer_session.dart';
import 'package:mathspring/models/session_answer_record.dart';
import 'package:mathspring/services/reminder_planner.dart';
import 'package:mathspring/services/reminder_scheduler.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/recording_reminder_scheduler.dart';

void main() {
  late Database database;
  late AppServices services;
  late RecordingReminderScheduler scheduler;
  DateTime now = DateTime(2026, 12, 3, 10);
  Locale locale = const Locale('zh', 'TW');

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    now = DateTime(2026, 12, 3, 10);
    locale = const Locale('zh', 'TW');
    database = await MathSpringDatabase.openInMemory();
    services = AppServices(
      database: database,
      learnerProfileRepository: LearnerProfileRepository(database),
      questionProgressRepository: QuestionProgressRepository(database),
      appPreferencesRepository: AppPreferencesRepository(database),
      answerSessionRepository: AnswerSessionRepository(database),
    );
    await services.seedDefaultDataIfNeeded();
    scheduler = RecordingReminderScheduler();
  });

  tearDown(() async => database.close());

  PracticeReminderController controller() => PracticeReminderController(
        services: services,
        scheduler: scheduler,
        locale: () => locale,
        clock: () => now,
      );

  Future<void> practice({int answers = 2}) async {
    final String id = 'session_${now.microsecondsSinceEpoch}';
    await services.saveAnswerSession(
      session: AnswerSession(
        id: id,
        learnerId: services.currentLearnerId!,
        mode: 'practice',
        topicCode: 'geometry',
        levelStage: 'grade1',
        challengeTier: 'foundation',
        startedAtIso: now.toUtc().toIso8601String(),
        endedAtIso: now.toUtc().toIso8601String(),
        elapsedSeconds: 60,
        totalQuestions: answers,
        correctCount: answers,
      ),
      records: <SessionAnswerRecord>[
        for (int i = 0; i < answers; i++)
          SessionAnswerRecord(
            sessionId: id,
            questionId: 'q$i',
            sequence: i + 1,
            submittedAnswer: 'A',
            isCorrect: true,
            answeredAtIso: now.toUtc().toIso8601String(),
          ),
      ],
    );
    // Let the controller's listener finish its async work.
    await pumpEventQueue();
  }

  test('first saved practice raises the prompt once', () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    expect(reminders.promptPending.value, isFalse);

    await practice();
    expect(reminders.promptPending.value, isTrue);

    await reminders.answerPrompt(accepted: false);
    expect(reminders.promptPending.value, isFalse);
    expect(scheduler.permissionRequests, 0);

    await practice();
    expect(reminders.promptPending.value, isFalse);

    final PracticeReminderController reopened = controller();
    await reopened.start();
    expect(reopened.promptPending.value, isFalse);
  });

  test('accepting the prompt requests permission and schedules', () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await practice();
    await reminders.answerPrompt(accepted: true);

    expect(scheduler.permissionRequests, 1);
    final List<ReminderNotification> batch = scheduler.lastBatch!;
    expect(batch.map((ReminderNotification n) => n.id), <int>[202, 205, 214]);
    expect(batch.first.at, DateTime(2026, 12, 5, 19, 30));
    expect(batch.first.body,
        AppStrings(const Locale('zh', 'TW')).reminderWinBackBody(202));
    expect(batch.first.title, 'MathSpring');
  });

  test('denied permission schedules nothing', () async {
    scheduler.grants = false;
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await practice();
    await reminders.answerPrompt(accepted: true);

    expect(scheduler.batches, isEmpty);
    expect(reminders.permissionDenied.value, isTrue);
  });

  test('declining the prompt turns win-back off so settings match reality',
      () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await practice();
    await reminders.answerPrompt(accepted: false);
    expect(reminders.settings.value.winBackEnabled, isFalse);
    expect(reminders.permissionDenied.value, isFalse);
  });

  test('saving practice reschedules', () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await practice();
    await reminders.answerPrompt(accepted: true);

    final int batchesBefore = scheduler.batches.length;
    now = DateTime(2026, 12, 6, 9);
    await practice();
    // The listener's refresh reads the database on a background isolate, so
    // pumpEventQueue alone is not enough under load; wait for the new batch.
    final Stopwatch watch = Stopwatch()..start();
    while (scheduler.batches.length == batchesBefore &&
        watch.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(scheduler.lastBatch!.first.at, DateTime(2026, 12, 8, 19, 30));
  });

  test('turning daily on requests permission and adds daily reminders',
      () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await reminders
        .updateSettings(reminders.settings.value.copyWith(dailyEnabled: true));

    expect(scheduler.permissionRequests, 1);
    expect(reminders.promptPending.value, isFalse);
    final List<ReminderNotification> batch = scheduler.lastBatch!;
    expect(batch.length, 7);
    expect(batch.first.at, DateTime(2026, 12, 3, 19, 30));
    expect(batch.first.body,
        AppStrings(const Locale('zh', 'TW')).reminderDailyBody);
    expect(await services.loadReminderSettings(),
        const ReminderSettings(dailyEnabled: true));
  });

  test('daily copy mentions a streak of two days or more', () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    now = DateTime(2026, 12, 2, 10);
    await practice();
    now = DateTime(2026, 12, 3, 10);
    await practice();
    await reminders
        .updateSettings(reminders.settings.value.copyWith(dailyEnabled: true));
    expect(scheduler.lastBatch!.first.body,
        AppStrings(const Locale('zh', 'TW')).reminderDailyStreakBody(2));
  });

  test('a one-day streak gets the plain daily copy', () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await practice();
    await reminders
        .updateSettings(reminders.settings.value.copyWith(dailyEnabled: true));
    expect(scheduler.lastBatch!.first.body,
        AppStrings(const Locale('zh', 'TW')).reminderDailyBody);
  });

  test('a scheduler error does not stop later refreshes', () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await practice();
    scheduler.failNextReplaceAll = 1;
    await reminders.answerPrompt(accepted: true);
    expect(scheduler.batches, isEmpty);

    await reminders.refresh();
    expect(scheduler.lastBatch!.map((ReminderNotification n) => n.id),
        <int>[202, 205, 214]);
  });

  test('accepting the prompt turns win-back back on if everything was off',
      () async {
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await reminders.updateSettings(
        reminders.settings.value.copyWith(winBackEnabled: false));
    await practice();
    expect(reminders.promptPending.value, isTrue);

    await reminders.answerPrompt(accepted: true);
    expect(reminders.settings.value.winBackEnabled, isTrue);
    expect(scheduler.lastBatch, hasLength(3));
  });

  test('notification text follows the app locale', () async {
    locale = const Locale('en');
    final PracticeReminderController reminders = controller();
    await reminders.start();
    await practice();
    await reminders.answerPrompt(accepted: true);
    expect(scheduler.lastBatch!.first.body,
        AppStrings(const Locale('en')).reminderWinBackBody(202));
  });

  test('reminder copy covers every supported locale', () {
    for (final Locale l in AppStrings.supportedLocales) {
      final AppStrings s = AppStrings(l);
      final List<String> texts = <String>[
        s.reminderNotificationTitle,
        s.reminderDailyBody,
        s.reminderDailyStreakBody(3),
        s.reminderWinBackBody(202),
        s.reminderWinBackBody(205),
      ];
      for (final String text in texts) {
        expect(text, isNotEmpty);
        expect(text, isNot(matches(RegExp(r'買|买|buy|購入|Buy'))));
      }
      expect(s.reminderDailyStreakBody(3), contains('3'));
      expect(s.reminderWinBackBody(202), isNot(s.reminderWinBackBody(205)));
    }
  });
}
