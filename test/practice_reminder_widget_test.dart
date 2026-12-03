import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mathspring/data/local/app_services.dart';
import 'package:mathspring/main.dart';
import 'package:mathspring/models/answer_session.dart';
import 'package:mathspring/models/learner_profile.dart';
import 'package:mathspring/models/session_answer_record.dart';
import 'package:mathspring/services/monetization_service.dart';

import 'support/recording_reminder_scheduler.dart';

void main() {
  // Widget tests use the in-memory AppServices: sqflite's real I/O does not
  // run inside the widget tester's fake async zone. Persistence of reminder
  // settings is covered against a real database in local_database_test.dart.
  AppServices services() => AppServices.forTesting(
        learnerProfiles: const <LearnerProfile>[
          LearnerProfile(
            id: 'learner_a',
            displayName: 'A',
            levelStage: 'grade1',
            minLevelStage: 'grade1',
            maxLevelStage: 'grade2',
            challengeTier: 'foundation',
            createdAtIso: '2026-12-01T00:00:00Z',
          ),
        ],
        currentLearnerId: 'learner_a',
      );

  Future<void> launch(
    WidgetTester tester, {
    required AppServices services,
    required RecordingReminderScheduler scheduler,
  }) async {
    final TestWidgetsFlutterBinding binding =
        TestWidgetsFlutterBinding.ensureInitialized();
    binding.platformDispatcher.localeTestValue = const Locale('en');
    addTearDown(binding.platformDispatcher.clearLocaleTestValue);
    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MathSpringApp(
      showWelcome: false,
      services: services,
      monetizationService: NoopMonetizationService(),
      reminderScheduler: scheduler,
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('app reschedules reminders when it returns to the foreground',
      (WidgetTester tester) async {
    final RecordingReminderScheduler scheduler = RecordingReminderScheduler();
    await scheduler.requestPermission();
    await launch(tester, services: services(), scheduler: scheduler);
    final int before = scheduler.batches.length;
    expect(before, greaterThan(0));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(scheduler.batches.length, before + 1);
  });

  Future<void> practiceOnce(WidgetTester tester, AppServices services) async {
    final DateTime now = DateTime.now();
    await services.saveAnswerSession(
      session: AnswerSession(
        id: 'session_${now.microsecondsSinceEpoch}',
        learnerId: 'learner_a',
        mode: 'practice',
        topicCode: 'geometry',
        levelStage: 'grade1',
        challengeTier: 'foundation',
        startedAtIso: now.toUtc().toIso8601String(),
        endedAtIso: now.toUtc().toIso8601String(),
        elapsedSeconds: 30,
        totalQuestions: 1,
        correctCount: 1,
      ),
      records: <SessionAnswerRecord>[
        SessionAnswerRecord(
          sessionId: 'session_${now.microsecondsSinceEpoch}',
          questionId: 'q1',
          sequence: 1,
          submittedAnswer: 'A',
          isCorrect: true,
          answeredAtIso: now.toUtc().toIso8601String(),
        ),
      ],
    );
    await tester.pumpAndSettle();
  }

  Future<void> openSettingsSection(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
        find.byKey(const ValueKey<String>('reminder_daily_switch')));
    await tester.pumpAndSettle();
  }

  bool switchValue(WidgetTester tester, String key) => tester
      .widget<Switch>(find.descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.byType(Switch),
      ))
      .value;

  testWidgets(
      'reminder prompt appears after the first practice and goes away when answered',
      (WidgetTester tester) async {
    final AppServices shared = services();
    final RecordingReminderScheduler scheduler = RecordingReminderScheduler();
    await launch(tester, services: shared, scheduler: scheduler);
    expect(find.text('Practice reminders'), findsNothing);

    await practiceOnce(tester, shared);
    expect(find.text('Practice reminders'), findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text('Practice reminders'), findsNothing);
    expect(scheduler.permissionRequests, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    await launch(tester, services: shared, scheduler: scheduler);
    expect(find.text('Practice reminders'), findsNothing);
  });

  testWidgets('accepting the reminder prompt schedules win-back reminders',
      (WidgetTester tester) async {
    final AppServices shared = services();
    final RecordingReminderScheduler scheduler = RecordingReminderScheduler();
    await launch(tester, services: shared, scheduler: scheduler);
    await practiceOnce(tester, shared);

    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();

    expect(scheduler.permissionRequests, 1);
    expect(scheduler.lastBatch, hasLength(3));
    expect(find.text('Practice reminders'), findsNothing);
  });

  testWidgets('settings shows reminder switches with defaults',
      (WidgetTester tester) async {
    await launch(tester,
        services: services(), scheduler: RecordingReminderScheduler());
    await openSettingsSection(tester);

    expect(switchValue(tester, 'reminder_win_back_switch'), isTrue);
    expect(switchValue(tester, 'reminder_daily_switch'), isFalse);
    expect(find.text('7:30 PM'), findsNothing);

    await tester
        .tap(find.byKey(const ValueKey<String>('reminder_daily_switch')));
    await tester.pumpAndSettle();
    expect(switchValue(tester, 'reminder_daily_switch'), isTrue);
    expect(find.text('7:30 PM'), findsOneWidget);
  });

  testWidgets('settings explains when notifications are off in system settings',
      (WidgetTester tester) async {
    final RecordingReminderScheduler scheduler =
        RecordingReminderScheduler(grants: false);
    await launch(tester, services: services(), scheduler: scheduler);
    await openSettingsSection(tester);

    await tester
        .tap(find.byKey(const ValueKey<String>('reminder_daily_switch')));
    await tester.pumpAndSettle();

    expect(find.text('Notifications are off in Settings'), findsOneWidget);
    await tester.tap(find.text('Open Settings'));
    await tester.pumpAndSettle();
    expect(scheduler.settingsOpened, 1);
  });

  testWidgets('notifications use the language chosen in the app from launch',
      (WidgetTester tester) async {
    final AppServices shared = services();
    await shared.saveLocalePreference(const Locale('ja'));
    await shared.markReminderPromptAnswered();
    await practiceOnce(tester, shared);
    final RecordingReminderScheduler scheduler = RecordingReminderScheduler();
    await scheduler.requestPermission();

    await launch(tester, services: shared, scheduler: scheduler);

    expect(scheduler.lastBatch!.first.body,
        AppStrings(const Locale('ja')).reminderWinBackBody(202));
  });
}
