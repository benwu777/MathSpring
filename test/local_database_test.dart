import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mathspring/data/local/app_services.dart';
import 'package:mathspring/data/local/app_preferences_repository.dart';
import 'package:mathspring/data/local/answer_session_repository.dart';
import 'package:mathspring/data/local/favorite_question_repository.dart';
import 'package:mathspring/data/local/learner_profile_repository.dart';
import 'package:mathspring/data/local/mathspring_database.dart';
import 'package:mathspring/data/local/question_progress_repository.dart';
import 'package:mathspring/models/learner_profile.dart';
import 'package:mathspring/models/in_progress_session.dart';
import 'package:mathspring/models/answer_session.dart';
import 'package:mathspring/models/avatar_configuration.dart';
import 'package:mathspring/models/favorite_question.dart';
import 'package:mathspring/models/question_progress.dart';
import 'package:mathspring/models/session_answer_record.dart';
import 'package:mathspring/services/free_solution_allowance.dart';
import 'package:mathspring/services/reminder_planner.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database database;
  late LearnerProfileRepository learnerProfileRepository;
  late QuestionProgressRepository questionProgressRepository;
  late AppPreferencesRepository appPreferencesRepository;
  late AnswerSessionRepository answerSessionRepository;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    database = await MathSpringDatabase.openInMemory();
    learnerProfileRepository = LearnerProfileRepository(database);
    questionProgressRepository = QuestionProgressRepository(database);
    appPreferencesRepository = AppPreferencesRepository(database);
    answerSessionRepository = AnswerSessionRepository(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('creates the expected local tables', () async {
    final List<Map<String, Object?>> tables = await database.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    final Set<String> tableNames =
        tables.map((row) => row['name']! as String).toSet();

    expect(tableNames, contains('learner_profiles'));
    expect(tableNames, contains('answer_sessions'));
    expect(tableNames, contains('session_answer_records'));
    expect(tableNames, contains('question_progress'));
    expect(tableNames, contains('app_preferences'));
    expect(tableNames, contains('favorite_question_collections'));
    expect(tableNames, contains('favorite_questions'));
    expect(tableNames, contains('favorite_question_collection_memberships'));
    final List<Map<String, Object?>> profileColumns = await database.rawQuery(
      'PRAGMA table_info(learner_profiles)',
    );
    expect(
      profileColumns.map((Map<String, Object?> row) => row['name']),
      contains('avatar_hair_color_id'),
    );
  });

  test(
      'favorites use one all-favorites default and preserve questions when a custom collection is deleted',
      () async {
    final FavoriteQuestionRepository repository =
        FavoriteQuestionRepository(database);
    final List<FavoriteQuestionCollection> defaults =
        await repository.ensureDefaultCollections('learner_allen');
    final FavoriteQuestionCollection custom = await repository.createCollection(
      learnerId: 'learner_allen',
      name: '討論',
    );
    await repository.saveFavorite(const FavoriteQuestion(
      learnerId: 'learner_allen',
      questionId: 'geometry_grade4_foundation_001',
      note: '問老師為何這樣想',
      tags: <String>['討論'],
      createdAtIso: '2026-09-14T00:00:00Z',
      updatedAtIso: '2026-09-14T00:00:00Z',
    ));
    await repository.addToCollection(
      learnerId: 'learner_allen',
      questionId: 'geometry_grade4_foundation_001',
      collectionId: custom.id,
    );

    await repository.deleteCollection(custom);

    expect(defaults, hasLength(1));
    expect(
      await repository.fetchFavorite(
        learnerId: 'learner_allen',
        questionId: 'geometry_grade4_foundation_001',
      ),
      isNotNull,
    );
  });

  test('favorites can be listed and their note and tags updated', () async {
    final FavoriteQuestionRepository repository =
        FavoriteQuestionRepository(database);
    await repository.saveFavorite(const FavoriteQuestion(
      learnerId: 'learner_allen',
      questionId: 'number_grade3_foundation_001',
      note: '',
      tags: <String>[],
      createdAtIso: '2026-09-15T00:00:00Z',
      updatedAtIso: '2026-09-15T00:00:00Z',
    ));

    await repository.updateFavoriteDetails(
      learnerId: 'learner_allen',
      questionId: 'number_grade3_foundation_001',
      note: '和家人一起討論',
      tags: const <String>['數學', '討論'],
    );

    final List<FavoriteQuestion> favorites =
        await repository.fetchFavorites('learner_allen');
    expect(favorites, hasLength(1));
    expect(favorites.single.note, '和家人一起討論');
    expect(favorites.single.tags, <String>['數學', '討論']);
  });

  test('language chosen in the app survives reopening the services', () async {
    final AppServices first = AppServices(
      database: database,
      appPreferencesRepository: appPreferencesRepository,
    );
    expect(await first.loadLocalePreference(), isNull);

    await first.saveLocalePreference(const Locale('ja'));

    final AppServices reopened = AppServices(
      database: database,
      appPreferencesRepository: AppPreferencesRepository(database),
    );
    expect(await reopened.loadLocalePreference(), const Locale('ja'));

    await reopened.saveLocalePreference(const Locale('zh', 'CN'));
    expect(await first.loadLocalePreference(), const Locale('zh', 'CN'));
  });

  test('favorite collection assignments can be replaced together', () async {
    final AppServices services = AppServices(
      database: database,
      favoriteQuestionRepository: FavoriteQuestionRepository(database),
    );
    const String learnerId = 'learner_allen';
    const String questionId = 'number_grade3_foundation_001';
    await services.toggleFavoriteQuestion(
      learnerId: learnerId,
      questionId: questionId,
    );
    final FavoriteQuestionCollection discuss =
        (await services.createFavoriteCollection(
      learnerId: learnerId,
      name: '討論',
    ))!;
    final FavoriteQuestionCollection review =
        (await services.createFavoriteCollection(
      learnerId: learnerId,
      name: '複習',
    ))!;

    await services.setFavoriteQuestionCollections(
      learnerId: learnerId,
      questionId: questionId,
      collectionIds: <String>[discuss.id, review.id],
    );
    await services.setFavoriteQuestionCollections(
      learnerId: learnerId,
      questionId: questionId,
      collectionIds: <String>[review.id],
    );

    expect(
      await services.getFavoriteQuestionCollectionIds(
        learnerId: learnerId,
        questionId: questionId,
      ),
      <String>{review.id},
    );
  });

  test('upgrades a partially migrated version 4 profile database', () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'mathspring_partial_migration_',
    );
    final String path = p.join(directory.path, 'mathspring.db');

    try {
      final Database legacy = await openDatabase(
        path,
        version: 4,
        onCreate: (Database db, int version) async {
          await db.execute('''
            CREATE TABLE learner_profiles(
              id TEXT PRIMARY KEY,
              display_name TEXT NOT NULL,
              level_stage TEXT NOT NULL,
              min_level_stage TEXT NOT NULL,
              max_level_stage TEXT NOT NULL,
              challenge_tier TEXT NOT NULL,
              created_at TEXT NOT NULL,
              avatar_presentation TEXT,
              avatar_skin_id TEXT,
              avatar_face_id TEXT,
              avatar_hair_id TEXT,
              avatar_eyes_id TEXT,
              avatar_nose_id TEXT,
              avatar_mouth_id TEXT
            )
          ''');
        },
      );
      await legacy.close();

      final Database migrated = await MathSpringDatabase.openAtPath(path);
      final List<Map<String, Object?>> columns = await migrated.rawQuery(
        'PRAGMA table_info(learner_profiles)',
      );
      final List<Map<String, Object?>> version = await migrated.rawQuery(
        'PRAGMA user_version',
      );

      expect(
        columns.map((Map<String, Object?> row) => row['name']),
        containsAll(<String>[
          'avatar_presentation',
          'avatar_mouth_id',
          'avatar_eye_color_id',
          'avatar_accessory_id',
        ]),
      );
      expect(version.single['user_version'], MathSpringDatabase.schemaVersion);
      await migrated.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('upgrades a version 7 profile database and round-trips hair colour',
      () async {
    final Directory directory = await Directory.systemTemp.createTemp(
      'mathspring_hair_color_migration_',
    );
    final String path = p.join(directory.path, 'mathspring.db');

    try {
      final Database legacy = await openDatabase(
        path,
        version: 7,
        onCreate: (Database db, int version) async {
          await db.execute('''
            CREATE TABLE learner_profiles(
              id TEXT PRIMARY KEY,
              display_name TEXT NOT NULL,
              level_stage TEXT NOT NULL,
              min_level_stage TEXT NOT NULL,
              max_level_stage TEXT NOT NULL,
              challenge_tier TEXT NOT NULL,
              created_at TEXT NOT NULL,
              avatar_presentation TEXT,
              avatar_skin_id TEXT,
              avatar_face_id TEXT,
              avatar_hair_id TEXT,
              avatar_eyes_id TEXT,
              avatar_nose_id TEXT,
              avatar_mouth_id TEXT,
              avatar_eye_color_id TEXT,
              avatar_accessory_id TEXT
            )
          ''');
          // 真實的第 7 版資料庫也已經有收藏分類表，第 9 版的升級會用到它。
          await db.execute('''
            CREATE TABLE favorite_question_collections(
              id TEXT PRIMARY KEY, learner_id TEXT NOT NULL, name TEXT NOT NULL,
              sort_order INTEGER NOT NULL, is_default INTEGER NOT NULL,
              created_at TEXT NOT NULL)
          ''');
        },
      );
      await legacy.close();

      final Database migrated = await MathSpringDatabase.openAtPath(path);
      final List<Map<String, Object?>> columns = await migrated.rawQuery(
        'PRAGMA table_info(learner_profiles)',
      );
      expect(
        columns.map((Map<String, Object?> row) => row['name']),
        contains('avatar_hair_color_id'),
      );

      final LearnerProfileRepository repository =
          LearnerProfileRepository(migrated);
      const LearnerProfile profile = LearnerProfile(
        id: 'learner_hair_color_001',
        displayName: 'Mia',
        levelStage: 'grade4',
        challengeTier: 'foundation',
        createdAtIso: '2026-09-25T08:00:00Z',
        avatar: AvatarConfiguration(
          presentation: AvatarPresentation.girl,
          skinId: 'girl_skin_01',
          faceId: 'girl_face_01',
          hairId: 'girl_hair_01',
          hairColorId: 'girl_hair_color_03',
          eyesId: 'girl_eyes_01',
          noseId: 'girl_nose_01',
          mouthId: 'girl_mouth_01',
        ),
      );
      await repository.save(profile);
      expect(
        (await repository.fetchAll()).single.avatar.hairColorId,
        'girl_hair_color_03',
      );
      await migrated.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('stores and reads answer sessions with linked answer records', () async {
    const AnswerSession session = AnswerSession(
      id: 'session_quiz_001',
      learnerId: 'learner_allen',
      mode: 'quiz',
      topicCode: 'geometry',
      levelStage: 'grade4',
      challengeTier: 'foundation',
      startedAtIso: '2026-07-17T09:00:00Z',
      endedAtIso: '2026-07-17T09:03:00Z',
      elapsedSeconds: 180,
      totalQuestions: 2,
      correctCount: 1,
      timeLimitSeconds: 600,
      maxScore: 100,
      earnedScore: 60,
    );
    const List<SessionAnswerRecord> records = [
      SessionAnswerRecord(
        sessionId: 'session_quiz_001',
        questionId: 'q1',
        sequence: 1,
        submittedAnswer: 'B',
        isCorrect: true,
        answeredAtIso: '2026-07-17T09:01:00Z',
        maxScore: 60,
        earnedScore: 60,
      ),
      SessionAnswerRecord(
        sessionId: 'session_quiz_001',
        questionId: 'q2',
        sequence: 2,
        submittedAnswer: '',
        isCorrect: false,
        answeredAtIso: '2026-07-17T09:03:00Z',
        maxScore: 40,
        earnedScore: 0,
      ),
    ];

    await answerSessionRepository.saveSession(
      session: session,
      records: records,
    );

    final List<AnswerSession> sessions =
        await answerSessionRepository.fetchByLearnerId('learner_allen');
    final List<SessionAnswerRecord> loadedRecords =
        await answerSessionRepository.fetchAnswerRecords('session_quiz_001');

    expect(sessions, hasLength(1));
    expect(sessions.first.mode, 'quiz');
    expect(sessions.first.correctCount, 1);
    expect(sessions.first.timeLimitSeconds, 600);
    expect(sessions.first.maxScore, 100);
    expect(sessions.first.earnedScore, 60);
    expect(loadedRecords, hasLength(2));
    expect(loadedRecords.first.questionId, 'q1');
    expect(loadedRecords.last.isCorrect, isFalse);
    expect(loadedRecords.first.maxScore, 60);
    expect(loadedRecords.first.earnedScore, 60);
  });

  test('stores and reads learner profiles', () async {
    const LearnerProfile profile = LearnerProfile(
      id: 'learner_001',
      displayName: 'Allen',
      levelStage: 'grade4',
      challengeTier: 'advanced',
      createdAtIso: '2026-07-16T09:00:00Z',
    );

    await learnerProfileRepository.save(profile);
    final List<LearnerProfile> profiles =
        await learnerProfileRepository.fetchAll();

    expect(profiles, hasLength(1));
    expect(profiles.first.displayName, 'Allen');
    expect(profiles.first.levelStage, 'grade4');
  });

  test('stores and reads learner avatar selections', () async {
    const LearnerProfile profile = LearnerProfile(
      id: 'learner_avatar_001',
      displayName: 'Noah',
      levelStage: 'grade4',
      challengeTier: 'foundation',
      createdAtIso: '2026-09-02T08:00:00Z',
      avatar: AvatarConfiguration(
        presentation: AvatarPresentation.boy,
        skinId: 'boy_skin_01',
        faceId: 'boy_face_01',
        hairId: 'boy_hair_02',
        hairColorId: 'girl_hair_color_02',
        eyesId: 'boy_eyes_01',
        noseId: 'boy_nose_02',
        mouthId: 'boy_mouth_01',
      ),
    );

    await learnerProfileRepository.save(profile);
    final LearnerProfile loaded =
        (await learnerProfileRepository.fetchAll()).single;

    expect(loaded.avatar.presentation, AvatarPresentation.boy);
    expect(loaded.avatar.hairId, 'boy_hair_02');
    expect(loaded.avatar.noseId, 'boy_nose_02');
  });

  test('legacy learner profile maps receive a default avatar', () {
    final LearnerProfile profile = LearnerProfile.fromMap(
      const <String, Object?>{
        'id': 'legacy',
        'display_name': 'Legacy',
        'level_stage': 'grade2',
        'challenge_tier': 'foundation',
        'created_at': '2026-09-02T08:00:00Z',
      },
    );

    expect(profile.avatar.presentation, AvatarPresentation.girl);
    expect(profile.avatar.hairId, 'girl_hair_01');
  });

  test('deletes learner profiles by id', () async {
    const LearnerProfile allen = LearnerProfile(
      id: 'learner_001',
      displayName: 'Allen',
      levelStage: 'grade4',
      challengeTier: 'advanced',
      createdAtIso: '2026-07-16T09:00:00Z',
    );
    const LearnerProfile mia = LearnerProfile(
      id: 'learner_002',
      displayName: 'Mia',
      levelStage: 'grade2',
      challengeTier: 'foundation',
      createdAtIso: '2026-07-16T09:01:00Z',
    );

    await learnerProfileRepository.save(allen);
    await learnerProfileRepository.save(mia);
    await learnerProfileRepository.deleteById('learner_001');

    final List<LearnerProfile> profiles =
        await learnerProfileRepository.fetchAll();
    expect(profiles, hasLength(1));
    expect(profiles.first.id, 'learner_002');
  });

  test('upserts question progress by learner and question', () async {
    const QuestionProgress progress = QuestionProgress(
      learnerId: 'learner_001',
      questionId: 'geometry_grade4_foundation_001',
      status: 'correct',
      lastResult: 'multiple_choice:B',
      updatedAtIso: '2026-07-16T09:30:00Z',
    );

    await questionProgressRepository.upsert(progress);
    await questionProgressRepository.upsert(
      progress.copyWith(lastResult: 'multiple_choice:C'),
    );

    final QuestionProgress? loaded = await questionProgressRepository.fetchOne(
      learnerId: 'learner_001',
      questionId: 'geometry_grade4_foundation_001',
    );

    expect(loaded, isNotNull);
    expect(loaded!.status, 'correct');
    expect(loaded.lastResult, 'multiple_choice:C');
  });

  test('stores and reads app preferences', () async {
    await appPreferencesRepository.setValue(
        'current_learner_id', 'learner_001');
    final String? value =
        await appPreferencesRepository.getValue('current_learner_id');

    expect(value, 'learner_001');
  });

  test('an unfinished session is saved per learner and can be cleared',
      () async {
    // 2026-11-01 接續上次：app 被系統回收後，進入畫面要能接回做到一半的練習或測驗。
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
    );
    const InProgressSession quiz = InProgressSession(
      kind: InProgressSessionKind.quiz,
      packJson: <String, dynamic>{
        'path': 'assets/questions/mixed/grade4_foundation.mixed.v1.json',
        'topic': '綜合',
        'topicCode': 'mixed',
        'levelStage': 'grade4',
        'challengeTier': 'foundation',
        'questionCount': 10,
      },
      questionIds: <String>['q1', 'q2', 'q3'],
      currentIndex: 1,
      answers: <String, String>{'q1': 'B'},
      startedAtIso: '2026-11-01T08:00:00.000Z',
      examQuestionCount: 3,
      examTimeLimitSeconds: 600,
      remainingSeconds: 412,
    );

    await services.saveInProgressSession('learner_allen', quiz);

    final InProgressSession? loaded =
        await services.loadInProgressSession('learner_allen');
    expect(loaded, isNotNull);
    expect(loaded!.kind, InProgressSessionKind.quiz);
    expect(loaded.questionIds, <String>['q1', 'q2', 'q3']);
    expect(loaded.currentIndex, 1);
    expect(loaded.answers, <String, String>{'q1': 'B'});
    expect(loaded.remainingSeconds, 412);
    expect(loaded.packJson['topicCode'], 'mixed');
    expect(await services.loadInProgressSession('learner_mia'), isNull);

    await services.clearInProgressSession('learner_allen');
    expect(await services.loadInProgressSession('learner_allen'), isNull);
  });

  test('a fresh install gets exactly one default learner', () async {
    // 2026-11-01 不再預設建立 Allen、Mia 兩位示範學習者：免費版只能有 1 位，
    // 家長也不該看到別人家的名字。
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
    );

    await services.seedDefaultDataIfNeeded(defaultLearnerName: '小學生');

    final List<LearnerProfile> profiles =
        await learnerProfileRepository.fetchAll();
    expect(profiles, hasLength(1));
    expect(profiles.single.displayName, '小學生');
    expect(profiles.single.minLevelStage, 'grade1');
    expect(profiles.single.maxLevelStage, 'grade2');
    expect(services.currentLearnerId, profiles.single.id);
  });

  test('seeding leaves an existing device untouched', () async {
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
    );
    await learnerProfileRepository.save(const LearnerProfile(
      id: 'learner_allen',
      displayName: 'Allen',
      levelStage: 'grade4',
      minLevelStage: 'grade3',
      maxLevelStage: 'grade4',
      challengeTier: 'foundation',
      createdAtIso: '2026-07-16T00:00:00Z',
    ));
    await appPreferencesRepository.setValue(
        'current_learner_id', 'learner_allen');

    await services.seedDefaultDataIfNeeded(defaultLearnerName: '小學生');

    final List<LearnerProfile> profiles =
        await learnerProfileRepository.fetchAll();
    expect(
        profiles.map((LearnerProfile p) => p.displayName), <String>['Allen']);
    expect(services.currentLearnerId, 'learner_allen');
  });

  test('deleting the current learner switches to another learner', () async {
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
    );

    for (final LearnerProfile profile in const <LearnerProfile>[
      LearnerProfile(
        id: 'learner_allen',
        displayName: 'Allen',
        levelStage: 'grade4',
        minLevelStage: 'grade3',
        maxLevelStage: 'grade4',
        challengeTier: 'foundation',
        createdAtIso: '2026-07-16T00:00:00Z',
      ),
      LearnerProfile(
        id: 'learner_mia',
        displayName: 'Mia',
        levelStage: 'grade2',
        minLevelStage: 'grade1',
        maxLevelStage: 'grade2',
        challengeTier: 'foundation',
        createdAtIso: '2026-07-16T00:01:00Z',
      ),
    ]) {
      await learnerProfileRepository.save(profile);
    }
    await services.seedDefaultDataIfNeeded();
    await services.setCurrentLearner('learner_allen');
    expect(services.currentLearnerId, 'learner_allen');

    await services.deleteLearner('learner_allen');

    expect(services.currentLearnerId, 'learner_mia');
    final List<LearnerProfile> profiles =
        await learnerProfileRepository.fetchAll();
    expect(profiles.map((profile) => profile.id), ['learner_mia']);
    expect(
      await appPreferencesRepository.getValue('current_learner_id'),
      'learner_mia',
    );
  });

  test('calculates learner progress summary from saved answers', () async {
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
    );

    await questionProgressRepository.upsert(
      const QuestionProgress(
        learnerId: 'learner_allen',
        questionId: 'q1',
        status: 'correct',
        lastResult: 'multiple_choice:A',
        updatedAtIso: '2026-07-16T09:00:00Z',
      ),
    );
    await questionProgressRepository.upsert(
      const QuestionProgress(
        learnerId: 'learner_allen',
        questionId: 'q2',
        status: 'incorrect',
        lastResult: 'multiple_choice:B',
        updatedAtIso: '2026-07-16T09:05:00Z',
      ),
    );
    await questionProgressRepository.upsert(
      const QuestionProgress(
        learnerId: 'learner_mia',
        questionId: 'q3',
        status: 'correct',
        lastResult: 'multiple_choice:C',
        updatedAtIso: '2026-07-16T09:10:00Z',
      ),
    );

    final LearnerProgressSummary summary =
        await services.getLearnerProgressSummary('learner_allen');

    expect(summary.solvedCount, 2);
    expect(summary.correctCount, 1);
    expect(summary.accuracyRate, 0.5);
  });

  test('reads only the current learner question IDs for launch selection',
      () async {
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
    );
    await questionProgressRepository.upsert(
      const QuestionProgress(
        learnerId: 'learner_allen',
        questionId: 'answered_1',
        status: 'correct',
        lastResult: 'integer_input:1',
        updatedAtIso: '2026-09-06T09:00:00Z',
      ),
    );
    await questionProgressRepository.upsert(
      const QuestionProgress(
        learnerId: 'learner_mia',
        questionId: 'other_learner',
        status: 'correct',
        lastResult: 'integer_input:1',
        updatedAtIso: '2026-09-06T09:01:00Z',
      ),
    );

    expect(
      await services.getLearnerAnsweredQuestionIds('learner_allen'),
      <String>{'answered_1'},
    );
  });

  test('app services persists practice session summaries', () async {
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
      answerSessionRepository: answerSessionRepository,
    );

    await services.saveAnswerSession(
      session: const AnswerSession(
        id: 'session_practice_001',
        learnerId: 'learner_allen',
        mode: 'practice',
        topicCode: 'geometry',
        levelStage: 'grade4',
        challengeTier: 'foundation',
        startedAtIso: '2026-07-17T10:00:00Z',
        endedAtIso: '2026-07-17T10:02:30Z',
        elapsedSeconds: 150,
        totalQuestions: 2,
        correctCount: 1,
      ),
      records: const [
        SessionAnswerRecord(
          sessionId: 'session_practice_001',
          questionId: 'q1',
          sequence: 1,
          submittedAnswer: 'A',
          isCorrect: false,
          answeredAtIso: '2026-07-17T10:01:00Z',
        ),
        SessionAnswerRecord(
          sessionId: 'session_practice_001',
          questionId: 'q2',
          sequence: 2,
          submittedAnswer: '45',
          isCorrect: true,
          answeredAtIso: '2026-07-17T10:02:00Z',
        ),
      ],
    );

    final List<AnswerSession> sessions =
        await answerSessionRepository.fetchByLearnerId('learner_allen');
    expect(sessions, hasLength(1));
    expect(sessions.first.mode, 'practice');
    expect(sessions.first.totalQuestions, 2);
  });

  test(
      'app services reads learner answer session history in latest-first order',
      () async {
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
      answerSessionRepository: answerSessionRepository,
    );

    await answerSessionRepository.saveSession(
      session: const AnswerSession(
        id: 'session_old',
        learnerId: 'learner_allen',
        mode: 'practice',
        topicCode: 'arithmetic',
        levelStage: 'grade3',
        challengeTier: 'foundation',
        startedAtIso: '2026-07-17T08:00:00Z',
        endedAtIso: '2026-07-17T08:02:00Z',
        elapsedSeconds: 120,
        totalQuestions: 2,
        correctCount: 1,
      ),
      records: const [],
    );
    await answerSessionRepository.saveSession(
      session: const AnswerSession(
        id: 'session_new',
        learnerId: 'learner_allen',
        mode: 'quiz',
        topicCode: 'geometry',
        levelStage: 'grade4',
        challengeTier: 'foundation',
        startedAtIso: '2026-07-17T09:00:00Z',
        endedAtIso: '2026-07-17T09:05:00Z',
        elapsedSeconds: 300,
        totalQuestions: 10,
        correctCount: 8,
      ),
      records: const [],
    );

    final List<AnswerSession> sessions =
        await services.getLearnerAnswerSessions('learner_allen');

    expect(sessions, hasLength(2));
    expect(sessions.first.id, 'session_new');
    expect(sessions.last.id, 'session_old');
  });

  test('app services derives learner activity from persisted answer records',
      () async {
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: learnerProfileRepository,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
      answerSessionRepository: answerSessionRepository,
    );
    const AnswerSession session = AnswerSession(
      id: 'session_activity',
      learnerId: 'learner_allen',
      mode: 'practice',
      topicCode: 'geometry',
      levelStage: 'grade4',
      challengeTier: 'foundation',
      startedAtIso: '2026-08-20T09:00:00Z',
      endedAtIso: '2026-08-20T09:02:00Z',
      elapsedSeconds: 120,
      totalQuestions: 2,
      correctCount: 1,
    );

    await services.saveAnswerSession(
      session: session,
      records: const [
        SessionAnswerRecord(
          sessionId: 'session_activity',
          questionId: 'q1',
          sequence: 1,
          submittedAnswer: 'A',
          isCorrect: false,
          answeredAtIso: '2026-08-20T09:01:00Z',
        ),
        SessionAnswerRecord(
          sessionId: 'session_activity',
          questionId: 'q2',
          sequence: 2,
          submittedAnswer: 'B',
          isCorrect: true,
          answeredAtIso: '2026-08-20T09:02:00Z',
        ),
      ],
    );

    final dynamic summary =
        await services.getLearnerLearningActivitySummary('learner_allen');

    expect(summary.dayFor(DateTime(2026, 8, 20)).questionCount, 2);
    expect(summary.topicQuestionCounts, {'geometry': 2});
  });

  test('learner creation respects the supplied full unlock profile limit',
      () async {
    final AppServices services = AppServices.forTesting(
      learnerProfiles: const <LearnerProfile>[
        LearnerProfile(
          id: 'learner_one',
          displayName: 'One',
          levelStage: 'grade1',
          challengeTier: 'foundation',
          createdAtIso: '2026-09-13T00:00:00Z',
        ),
      ],
      currentLearnerId: 'learner_one',
    );

    await expectLater(
      services.createLearner(
        displayName: 'Two',
        minLevelStage: 'grade1',
        maxLevelStage: 'grade1',
        challengeTier: 'foundation',
        maxLearnerProfiles: 1,
      ),
      throwsA(isA<LearnerProfileLimitReached>()),
    );

    for (int index = 2; index <= 5; index++) {
      await services.createLearner(
        displayName: 'Learner $index',
        minLevelStage: 'grade1',
        maxLevelStage: 'grade1',
        challengeTier: 'foundation',
        maxLearnerProfiles: 5,
      );
    }

    expect(services.learnerProfiles, hasLength(5));
  });

  test('free solution unlocks persist across app restarts on the same day',
      () async {
    final DateTime morning = DateTime(2026, 10, 17, 8);
    final AppServices first = AppServices(
      database: database,
      appPreferencesRepository: appPreferencesRepository,
    );

    expect(await first.unlockFreeSolution('q1', now: morning), isTrue);
    expect(await first.unlockFreeSolution('q2', now: morning), isTrue);

    final AppServices restarted = AppServices(
      database: database,
      appPreferencesRepository: AppPreferencesRepository(database),
    );
    final FreeSolutionAllowance allowance = await restarted
        .getFreeSolutionAllowance(now: morning.add(const Duration(hours: 3)));

    expect(allowance.remaining, 1);
    expect(allowance.isUnlocked('q1'), isTrue);
    expect(allowance.isUnlocked('q2'), isTrue);
  });

  test('a fourth free solution is refused and not persisted', () async {
    final DateTime now = DateTime(2026, 10, 17, 8);
    final AppServices services = AppServices(
      database: database,
      appPreferencesRepository: appPreferencesRepository,
    );
    for (final String id in <String>['q1', 'q2', 'q3']) {
      expect(await services.unlockFreeSolution(id, now: now), isTrue);
    }

    expect(await services.unlockFreeSolution('q4', now: now), isFalse);
    final FreeSolutionAllowance allowance =
        await services.getFreeSolutionAllowance(now: now);
    expect(allowance.isUnlocked('q4'), isFalse);
    expect(allowance.remaining, 0);
  });

  test(
      'mistake list keeps questions whose latest answer is wrong, newest first',
      () async {
    final AppServices services = AppServices(
      database: database,
      questionProgressRepository: questionProgressRepository,
      appPreferencesRepository: appPreferencesRepository,
    );
    Future<void> answer(String questionId, bool correct, String at) =>
        services.saveQuestionProgress(QuestionProgress(
          learnerId: 'learner_allen',
          questionId: questionId,
          status: correct ? 'correct' : 'incorrect',
          lastResult: 'integer:1',
          updatedAtIso: at,
        ));

    await answer('q_old_wrong', false, '2026-10-15T08:00:00Z');
    await answer('q_fixed', false, '2026-10-15T09:00:00Z');
    await answer('q_new_wrong', false, '2026-10-16T08:00:00Z');
    await answer('q_right', true, '2026-10-16T09:00:00Z');
    await answer('q_fixed', true, '2026-10-17T08:00:00Z');

    expect(await services.getLearnerMistakeQuestionIds('learner_allen'),
        <String>['q_new_wrong', 'q_old_wrong']);
    expect(await services.getLearnerMistakeQuestionIds('learner_mia'), isEmpty);
  });

  group('practice reminder data', () {
    AppServices openServices() => AppServices(
          database: database,
          learnerProfileRepository: learnerProfileRepository,
          questionProgressRepository: questionProgressRepository,
          appPreferencesRepository: appPreferencesRepository,
          answerSessionRepository: answerSessionRepository,
        );

    Future<void> practice(
      AppServices services, {
      required String learnerId,
      required DateTime day,
      required int answers,
    }) async {
      final String sessionId = 'reminder_${learnerId}_${day.toIso8601String()}';
      final DateTime at = DateTime(day.year, day.month, day.day, 10);
      await services.saveAnswerSession(
        session: AnswerSession(
          id: sessionId,
          learnerId: learnerId,
          mode: 'practice',
          topicCode: 'geometry',
          levelStage: 'grade4',
          challengeTier: 'foundation',
          startedAtIso: at.toUtc().toIso8601String(),
          endedAtIso: at.toUtc().toIso8601String(),
          elapsedSeconds: 60,
          totalQuestions: answers,
          correctCount: answers,
        ),
        records: <SessionAnswerRecord>[
          for (int i = 0; i < answers; i++)
            SessionAnswerRecord(
              sessionId: sessionId,
              questionId: 'q$i',
              sequence: i + 1,
              submittedAnswer: 'A',
              isCorrect: true,
              answeredAtIso:
                  at.add(Duration(minutes: i)).toUtc().toIso8601String(),
            ),
        ],
      );
    }

    test('reminder settings default to win-back on, daily off, 19:30',
        () async {
      expect(await openServices().loadReminderSettings(),
          const ReminderSettings());
    });

    test('reminder settings survive reopening the services', () async {
      await openServices().saveReminderSettings(const ReminderSettings(
          winBackEnabled: false, dailyEnabled: true, hour: 7, minute: 5));
      expect(
        await openServices().loadReminderSettings(),
        const ReminderSettings(
            winBackEnabled: false, dailyEnabled: true, hour: 7, minute: 5),
      );
    });

    test('prompt answered flag persists', () async {
      expect(await openServices().hasAnsweredReminderPrompt(), isFalse);
      await openServices().markReminderPromptAnswered();
      expect(await openServices().hasAnsweredReminderPrompt(), isTrue);
    });

    test('device activity merges all learners', () async {
      final AppServices services = openServices();
      await services.seedDefaultDataIfNeeded();
      final String first = services.learnerProfiles.single.id;
      final LearnerProfile second = await services.createLearner(
        displayName: 'B',
        minLevelStage: 'grade1',
        maxLevelStage: 'grade2',
        challengeTier: 'foundation',
        maxLearnerProfiles: 2,
      );
      await practice(services,
          learnerId: first, day: DateTime(2026, 12, 1), answers: 2);
      await practice(services,
          learnerId: second.id, day: DateTime(2026, 12, 1), answers: 1);
      await practice(services,
          learnerId: second.id, day: DateTime(2026, 12, 2), answers: 5);

      final ReminderActivity sameDay = await services.getDeviceReminderActivity(
          now: DateTime(2026, 12, 2, 20));
      expect(sameDay.lastPracticeDay, DateTime(2026, 12, 2));
      expect(sameDay.streakAtLastPracticeDay, 2);
      expect(sameDay.todayMissionComplete, isTrue);

      final ReminderActivity nextDay = await services.getDeviceReminderActivity(
          now: DateTime(2026, 12, 3, 8));
      expect(nextDay.todayMissionComplete, isFalse);
      expect(nextDay.lastPracticeDay, DateTime(2026, 12, 2));
    });

    test('device activity is empty before anyone practices', () async {
      final AppServices services = openServices();
      await services.seedDefaultDataIfNeeded();
      final ReminderActivity activity = await services
          .getDeviceReminderActivity(now: DateTime(2026, 12, 2, 20));
      expect(activity.lastPracticeDay, isNull);
      expect(activity.todayMissionComplete, isFalse);
    });

    test('saving an answer session bumps answerSessionsSaved', () async {
      final AppServices services = openServices();
      await services.seedDefaultDataIfNeeded();
      final int before = services.answerSessionsSaved.value;
      await practice(services,
          learnerId: services.learnerProfiles.single.id,
          day: DateTime(2026, 12, 1),
          answers: 1);
      expect(services.answerSessionsSaved.value, before + 1);
    });
  });
}
