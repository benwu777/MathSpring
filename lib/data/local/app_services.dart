import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart' show ValueNotifier;

import 'package:mathspring/data/local/app_preferences_repository.dart';
import 'package:mathspring/data/local/favorite_question_repository.dart';
import 'package:mathspring/data/local/answer_session_repository.dart';
import 'package:mathspring/data/local/learner_profile_repository.dart';
import 'package:mathspring/data/local/mathspring_database.dart';
import 'package:mathspring/data/local/question_progress_repository.dart';
import 'package:mathspring/models/answer_session.dart';
import 'package:mathspring/models/avatar_configuration.dart';
import 'package:mathspring/models/favorite_question.dart';
import 'package:mathspring/models/in_progress_session.dart';
import 'package:mathspring/models/learner_profile.dart';
import 'package:mathspring/models/question_progress.dart';
import 'package:mathspring/models/session_answer_record.dart';
import 'package:mathspring/services/learning_activity_summary.dart';
import 'package:mathspring/services/daily_mission.dart';
import 'package:mathspring/services/free_solution_allowance.dart';
import 'package:mathspring/services/reminder_planner.dart';
import 'package:sqflite/sqflite.dart';

class AppServices {
  AppServices({
    this.database,
    this.learnerProfileRepository,
    this.questionProgressRepository,
    this.appPreferencesRepository,
    this.answerSessionRepository,
    this.favoriteQuestionRepository,
    this.onSaveQuestionProgress,
    this.onSaveAnswerSession,
    List<LearnerProfile>? learnerProfiles,
    List<QuestionProgress>? initialProgress,
    List<AnswerSession>? initialSessions,
    Map<String, List<SessionAnswerRecord>>? initialSessionRecords,
  })  : learnerProfiles = <LearnerProfile>[],
        _progressRecords =
            List<QuestionProgress>.from(initialProgress ?? const []),
        _answerSessions = List<AnswerSession>.from(initialSessions ?? const []),
        _sessionRecords = Map<String, List<SessionAnswerRecord>>.from(
          initialSessionRecords ?? const {},
        );

  final Database? database;
  final LearnerProfileRepository? learnerProfileRepository;
  final QuestionProgressRepository? questionProgressRepository;
  final AppPreferencesRepository? appPreferencesRepository;
  final AnswerSessionRepository? answerSessionRepository;
  final FavoriteQuestionRepository? favoriteQuestionRepository;
  final Future<void> Function(QuestionProgress progress)?
      onSaveQuestionProgress;
  final Future<void> Function(
    AnswerSession session,
    List<SessionAnswerRecord> records,
  )? onSaveAnswerSession;
  final List<LearnerProfile> learnerProfiles;
  final List<QuestionProgress> _progressRecords;
  final List<AnswerSession> _answerSessions;
  final Map<String, List<SessionAnswerRecord>> _sessionRecords;
  final List<FavoriteQuestion> _inMemoryFavorites = <FavoriteQuestion>[];
  final List<FavoriteQuestionCollection> _inMemoryFavoriteCollections =
      <FavoriteQuestionCollection>[];
  final Map<String, Set<String>> _inMemoryFavoriteCollectionMemberships =
      <String, Set<String>>{};
  String? currentLearnerId;
  String? _inMemoryFreeSolutions;

  static const String _freeSolutionsKey = 'free_solution_unlocks';

  factory AppServices.forTesting({
    required List<LearnerProfile> learnerProfiles,
    required String currentLearnerId,
    Future<void> Function(QuestionProgress progress)? onSaveQuestionProgress,
    Future<void> Function(
      AnswerSession session,
      List<SessionAnswerRecord> records,
    )? onSaveAnswerSession,
    List<QuestionProgress>? initialProgress,
    List<AnswerSession>? initialSessions,
    Map<String, List<SessionAnswerRecord>>? initialSessionRecords,
  }) {
    final AppServices services = AppServices(
      learnerProfiles: learnerProfiles,
      onSaveQuestionProgress: onSaveQuestionProgress,
      onSaveAnswerSession: onSaveAnswerSession,
      initialProgress: initialProgress,
      initialSessions: initialSessions,
      initialSessionRecords: initialSessionRecords,
    );
    services.learnerProfiles
      ..clear()
      ..addAll(learnerProfiles);
    services.currentLearnerId = currentLearnerId;
    return services;
  }

  static Future<AppServices> openDefault({
    String defaultLearnerName = 'Student',
  }) async {
    final Database database = await MathSpringDatabase.openDefault();
    final AppServices services = AppServices(
      database: database,
      learnerProfileRepository: LearnerProfileRepository(database),
      questionProgressRepository: QuestionProgressRepository(database),
      appPreferencesRepository: AppPreferencesRepository(database),
      answerSessionRepository: AnswerSessionRepository(database),
      favoriteQuestionRepository: FavoriteQuestionRepository(database),
    );
    await services.seedDefaultDataIfNeeded(
        defaultLearnerName: defaultLearnerName);
    return services;
  }

  /// 新安裝只建立一位預設學習者（名字依裝置語言，由呼叫端傳入），年級 1～2。
  ///
  /// 2026-11-01 前會建立 Allen、Mia 兩位示範學習者：和免費版「1 位學習者」的
  /// 限制不一致，家長也會看到別人家的名字。已有學習者的裝置完全不動。
  Future<void> seedDefaultDataIfNeeded({
    String defaultLearnerName = 'Student',
  }) async {
    final LearnerProfileRepository learnerRepository =
        learnerProfileRepository!;
    final AppPreferencesRepository preferencesRepository =
        appPreferencesRepository!;
    final List<LearnerProfile> existingProfiles =
        await learnerRepository.fetchAll();
    if (existingProfiles.isEmpty) {
      final LearnerProfile learner = LearnerProfile(
        id: 'learner_default',
        displayName: defaultLearnerName,
        levelStage: 'grade1',
        minLevelStage: 'grade1',
        maxLevelStage: 'grade2',
        challengeTier: 'foundation',
        createdAtIso: DateTime.now().toUtc().toIso8601String(),
      );
      await learnerRepository.save(learner);
      await preferencesRepository.setValue('current_learner_id', learner.id);
    }

    final String? currentLearnerId =
        await preferencesRepository.getValue('current_learner_id');
    final List<LearnerProfile> profiles = await learnerRepository.fetchAll();
    if (currentLearnerId == null ||
        !profiles.any((LearnerProfile p) => p.id == currentLearnerId)) {
      await preferencesRepository.setValue(
          'current_learner_id', profiles.first.id);
    }

    learnerProfiles
      ..clear()
      ..addAll(await learnerRepository.fetchAll());
    this.currentLearnerId =
        await preferencesRepository.getValue('current_learner_id');
  }

  Future<void> saveQuestionProgress(QuestionProgress progress) async {
    _upsertProgressRecord(progress);

    if (onSaveQuestionProgress != null) {
      await onSaveQuestionProgress!(progress);
      return;
    }

    if (questionProgressRepository == null) {
      return;
    }
    await questionProgressRepository!.upsert(progress);
  }

  Future<bool> toggleFavoriteQuestion({
    required String learnerId,
    required String questionId,
  }) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository == null) {
      final int existingIndex = _inMemoryFavorites.indexWhere(
          (FavoriteQuestion item) =>
              item.learnerId == learnerId && item.questionId == questionId);
      if (existingIndex >= 0) {
        _inMemoryFavorites.removeAt(existingIndex);
        for (final Set<String> questionIds
            in _inMemoryFavoriteCollectionMemberships.values) {
          questionIds.remove(questionId);
        }
        return false;
      }
      final String now = DateTime.now().toUtc().toIso8601String();
      _inMemoryFavorites.add(FavoriteQuestion(
        learnerId: learnerId,
        questionId: questionId,
        note: '',
        tags: const <String>[],
        createdAtIso: now,
        updatedAtIso: now,
      ));
      return true;
    }
    final FavoriteQuestion? existing = await repository.fetchFavorite(
      learnerId: learnerId,
      questionId: questionId,
    );
    if (existing != null) {
      await repository.deleteFavorite(
        learnerId: learnerId,
        questionId: questionId,
      );
      return false;
    }
    final String now = DateTime.now().toUtc().toIso8601String();
    await repository.saveFavorite(FavoriteQuestion(
      learnerId: learnerId,
      questionId: questionId,
      note: '',
      tags: const <String>[],
      createdAtIso: now,
      updatedAtIso: now,
    ));
    return true;
  }

  Future<bool> isFavoriteQuestion({
    required String learnerId,
    required String questionId,
  }) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository == null) {
      return _inMemoryFavorites.any((FavoriteQuestion item) =>
          item.learnerId == learnerId && item.questionId == questionId);
    }
    return (await repository.fetchFavorite(
          learnerId: learnerId,
          questionId: questionId,
        )) !=
        null;
  }

  Future<List<FavoriteQuestionCollection>> getFavoriteCollections(
      String learnerId) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository == null) {
      if (_inMemoryFavoriteCollections
          .where(
              (FavoriteQuestionCollection item) => item.learnerId == learnerId)
          .isEmpty) {
        _inMemoryFavoriteCollections.add(FavoriteQuestionCollection(
          id: 'favorites_all_$learnerId',
          learnerId: learnerId,
          name: 'All favorites',
          sortOrder: 0,
          isDefault: true,
          createdAtIso: DateTime.now().toUtc().toIso8601String(),
        ));
      }
      return _inMemoryFavoriteCollections
          .where(
              (FavoriteQuestionCollection item) => item.learnerId == learnerId)
          .toList();
    }
    return repository.ensureDefaultCollections(learnerId);
  }

  Future<List<FavoriteQuestion>> getFavoriteQuestions(String learnerId) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository == null) {
      return _inMemoryFavorites
          .where((FavoriteQuestion item) => item.learnerId == learnerId)
          .toList();
    }
    return repository.fetchFavorites(learnerId);
  }

  Future<List<FavoriteQuestion>> getFavoriteQuestionsInCollection({
    required String learnerId,
    required String collectionId,
  }) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (collectionId == 'favorites_all_$learnerId') {
      return getFavoriteQuestions(learnerId);
    }
    if (repository == null) {
      final Set<String> questionIds =
          _inMemoryFavoriteCollectionMemberships[collectionId] ??
              const <String>{};
      return (await getFavoriteQuestions(learnerId))
          .where((FavoriteQuestion favorite) =>
              questionIds.contains(favorite.questionId))
          .toList();
    }
    return repository.fetchFavoritesInCollection(
      learnerId: learnerId,
      collectionId: collectionId,
    );
  }

  Future<Set<String>> getFavoriteQuestionCollectionIds({
    required String learnerId,
    required String questionId,
  }) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository != null) {
      return repository.fetchCollectionIdsForFavorite(
        learnerId: learnerId,
        questionId: questionId,
      );
    }
    return Set<String>.from(
      _inMemoryFavoriteCollectionMemberships.entries
          .where((MapEntry<String, Set<String>> entry) =>
              entry.value.contains(questionId))
          .map((MapEntry<String, Set<String>> entry) => entry.key),
    );
  }

  Future<void> setFavoriteQuestionCollections({
    required String learnerId,
    required String questionId,
    required Iterable<String> collectionIds,
  }) async {
    final String allFavoritesId = 'favorites_all_$learnerId';
    final Set<String> selectedIds =
        collectionIds.where((String id) => id != allFavoritesId).toSet();
    final Set<String> existingIds = await getFavoriteQuestionCollectionIds(
      learnerId: learnerId,
      questionId: questionId,
    );
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    for (final String collectionId in existingIds.difference(selectedIds)) {
      if (repository != null) {
        await repository.removeFromCollection(
          learnerId: learnerId,
          questionId: questionId,
          collectionId: collectionId,
        );
      } else {
        _inMemoryFavoriteCollectionMemberships[collectionId]
            ?.remove(questionId);
      }
    }
    for (final String collectionId in selectedIds.difference(existingIds)) {
      if (repository != null) {
        await repository.addToCollection(
          learnerId: learnerId,
          questionId: questionId,
          collectionId: collectionId,
        );
      } else {
        _inMemoryFavoriteCollectionMemberships
            .putIfAbsent(collectionId, () => <String>{})
            .add(questionId);
      }
    }
  }

  Future<void> updateFavoriteCollection({
    required FavoriteQuestionCollection collection,
    required String name,
    required String colorKey,
  }) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository != null) {
      return repository.updateCollection(
          collection: collection, name: name, colorKey: colorKey);
    }
    if (collection.isDefault) return;
    final int index = _inMemoryFavoriteCollections
        .indexWhere((FavoriteQuestionCollection c) => c.id == collection.id);
    if (index < 0) return;
    final String validName = validateFavoriteCollectionName(name,
        existingNames: (await getFavoriteCollections(collection.learnerId))
            .where((FavoriteQuestionCollection c) => c.id != collection.id)
            .map((FavoriteQuestionCollection c) => c.name));
    final FavoriteQuestionCollection current =
        _inMemoryFavoriteCollections[index];
    _inMemoryFavoriteCollections[index] = FavoriteQuestionCollection(
      id: current.id,
      learnerId: current.learnerId,
      name: validName,
      sortOrder: current.sortOrder,
      isDefault: false,
      createdAtIso: current.createdAtIso,
      colorKey: colorKey,
    );
  }

  Future<void> deleteFavoriteCollection(
      FavoriteQuestionCollection collection) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository != null) return repository.deleteCollection(collection);
    if (collection.isDefault) return;
    _inMemoryFavoriteCollections
        .removeWhere((FavoriteQuestionCollection c) => c.id == collection.id);
    _inMemoryFavoriteCollectionMemberships.remove(collection.id);
  }

  /// Question counts keyed by collection id, including all favorites.
  Future<Map<String, int>> getFavoriteCollectionCounts(String learnerId) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository != null) return repository.fetchCollectionCounts(learnerId);
    final Set<String> questionIds = (await getFavoriteQuestions(learnerId))
        .map((FavoriteQuestion favorite) => favorite.questionId)
        .toSet();
    return <String, int>{
      'favorites_all_$learnerId': questionIds.length,
      for (final FavoriteQuestionCollection collection
          in await getFavoriteCollections(learnerId))
        if (!collection.isDefault)
          collection.id:
              (_inMemoryFavoriteCollectionMemberships[collection.id] ??
                      <String>{})
                  .intersection(questionIds)
                  .length,
    };
  }

  Future<void> updateFavoriteDetails({
    required String learnerId,
    required String questionId,
    required String note,
    required List<String> tags,
  }) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository != null) {
      return repository.updateFavoriteDetails(
          learnerId: learnerId, questionId: questionId, note: note, tags: tags);
    }
    final int index = _inMemoryFavorites.indexWhere((FavoriteQuestion item) =>
        item.learnerId == learnerId && item.questionId == questionId);
    if (index < 0) return;
    _inMemoryFavorites[index] = FavoriteQuestion(
      learnerId: learnerId,
      questionId: questionId,
      note: normalizeFavoriteNote(note),
      tags: normalizeFavoriteTags(tags),
      createdAtIso: _inMemoryFavorites[index].createdAtIso,
      updatedAtIso: DateTime.now().toUtc().toIso8601String(),
    );
  }

  /// Tags across the learner's favorites, most used first.
  Future<List<String>> getUsedFavoriteTags(String learnerId) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository != null) return repository.fetchUsedTags(learnerId);
    return rankFavoriteTags(await getFavoriteQuestions(learnerId));
  }

  Future<FavoriteQuestionCollection?> createFavoriteCollection({
    required String learnerId,
    required String name,
    String? colorKey,
  }) async {
    final FavoriteQuestionRepository? repository = favoriteQuestionRepository;
    if (repository != null) {
      return repository.createCollection(
          learnerId: learnerId, name: name, colorKey: colorKey);
    }
    final List<FavoriteQuestionCollection> collections =
        await getFavoriteCollections(learnerId);
    final String validName = validateFavoriteCollectionName(name,
        existingNames:
            collections.map((FavoriteQuestionCollection c) => c.name));
    if (collections.length >= FavoriteQuestionRepository.maxCollections) {
      throw const FavoriteCollectionLimitReached(
          FavoriteQuestionRepository.maxCollections);
    }
    final FavoriteQuestionCollection collection = FavoriteQuestionCollection(
      id: 'favorite_collection_${DateTime.now().toUtc().microsecondsSinceEpoch}',
      learnerId: learnerId,
      name: validName,
      sortOrder: collections.length,
      isDefault: false,
      createdAtIso: DateTime.now().toUtc().toIso8601String(),
      colorKey: colorKey ?? nextFavoriteCollectionColor(collections),
    );
    _inMemoryFavoriteCollections.add(collection);
    return collection;
  }

  Future<FreeSolutionAllowance> getFreeSolutionAllowance(
      {DateTime? now}) async {
    final String? raw = appPreferencesRepository == null
        ? _inMemoryFreeSolutions
        : await appPreferencesRepository!.getValue(_freeSolutionsKey);
    return FreeSolutionAllowance.decode(raw, now: now ?? DateTime.now());
  }

  /// 用掉一次今天的免費詳解；額度用完時回傳 false，不寫入。
  Future<bool> unlockFreeSolution(String questionId, {DateTime? now}) async {
    final FreeSolutionAllowance? next =
        (await getFreeSolutionAllowance(now: now)).unlock(questionId);
    if (next == null) {
      return false;
    }
    if (appPreferencesRepository == null) {
      _inMemoryFreeSolutions = next.encode();
    } else {
      await appPreferencesRepository!
          .setValue(_freeSolutionsKey, next.encode());
    }
    return true;
  }

  /// Bumped after every saved answer session, so reminders can reschedule.
  final ValueNotifier<int> answerSessionsSaved = ValueNotifier<int>(0);

  static const String _reminderWinBackKey = 'reminder_win_back';
  static const String _reminderDailyKey = 'reminder_daily';
  static const String _reminderTimeKey = 'reminder_time';
  static const String _reminderPromptKey = 'reminder_prompt_answered';
  final Map<String, String> _inMemoryReminderPrefs = <String, String>{};

  Future<String?> _reminderPref(String key) async =>
      appPreferencesRepository == null
          ? _inMemoryReminderPrefs[key]
          : await appPreferencesRepository!.getValue(key);

  Future<void> _setReminderPref(String key, String value) async {
    if (appPreferencesRepository == null) {
      _inMemoryReminderPrefs[key] = value;
    } else {
      await appPreferencesRepository!.setValue(key, value);
    }
  }

  Future<ReminderSettings> loadReminderSettings() async {
    const ReminderSettings defaults = ReminderSettings();
    final String? winBack = await _reminderPref(_reminderWinBackKey);
    final String? daily = await _reminderPref(_reminderDailyKey);
    final List<String>? time =
        (await _reminderPref(_reminderTimeKey))?.split(':');
    final int? hour = time?.length == 2 ? int.tryParse(time![0]) : null;
    final int? minute = time?.length == 2 ? int.tryParse(time![1]) : null;
    return ReminderSettings(
      winBackEnabled:
          winBack == null ? defaults.winBackEnabled : winBack == '1',
      dailyEnabled: daily == null ? defaults.dailyEnabled : daily == '1',
      hour: hour ?? defaults.hour,
      minute: minute ?? defaults.minute,
    );
  }

  Future<void> saveReminderSettings(ReminderSettings settings) async {
    await _setReminderPref(
        _reminderWinBackKey, settings.winBackEnabled ? '1' : '0');
    await _setReminderPref(
        _reminderDailyKey, settings.dailyEnabled ? '1' : '0');
    await _setReminderPref(_reminderTimeKey,
        '${settings.hour.toString().padLeft(2, '0')}:${settings.minute.toString().padLeft(2, '0')}');
  }

  Future<bool> hasAnsweredReminderPrompt() async =>
      await _reminderPref(_reminderPromptKey) == '1';

  Future<void> markReminderPromptAnswered() =>
      _setReminderPref(_reminderPromptKey, '1');

  /// Reminders belong to the device, not a learner: merge every learner.
  Future<ReminderActivity> getDeviceReminderActivity({DateTime? now}) async {
    final DateTime today = now ?? DateTime.now();
    DateTime? lastDay;
    int streak = 0;
    bool missionComplete = false;
    for (final LearnerProfile learner
        in List<LearnerProfile>.of(learnerProfiles)) {
      final LearningActivitySummary summary =
          await getLearnerLearningActivitySummary(learner.id);
      if (summary.days.isNotEmpty) {
        final DateTime learnerLast = summary.days.keys
            .reduce((DateTime a, DateTime b) => a.isAfter(b) ? a : b);
        if (lastDay == null || learnerLast.isAfter(lastDay)) {
          lastDay = learnerLast;
          streak = summary.currentStreak;
        } else if (learnerLast == lastDay && summary.currentStreak > streak) {
          streak = summary.currentStreak;
        }
      }
      if (!missionComplete) {
        missionComplete =
            (await getLearnerDailyMissionProgress(learner.id, date: today))
                .isComplete;
      }
    }
    return ReminderActivity(
      lastPracticeDay: lastDay,
      todayMissionComplete: missionComplete,
      streakAtLastPracticeDay: streak,
    );
  }

  static const String _localeKey = 'app_locale';
  String? _localeTag;

  /// 使用者在 App 內選的介面語言；沒選過時回傳 null，代表跟著手機語言。
  Future<Locale?> loadLocalePreference() async {
    final String? tag = appPreferencesRepository == null
        ? _localeTag
        : await appPreferencesRepository!.getValue(_localeKey);
    if (tag == null || tag.isEmpty) {
      return null;
    }
    final List<String> parts = tag.split('_');
    return Locale(parts.first, parts.length > 1 ? parts[1] : null);
  }

  Future<void> saveLocalePreference(Locale locale) async {
    final String tag = locale.countryCode == null
        ? locale.languageCode
        : '${locale.languageCode}_${locale.countryCode}';
    _localeTag = tag;
    if (appPreferencesRepository != null) {
      await appPreferencesRepository!.setValue(_localeKey, tag);
    }
  }

  bool _enteredBefore = false;

  /// 是否曾經從進入畫面進過 app：決定問候語是「歡迎來到」還是「歡迎回來」。
  Future<bool> hasEnteredBefore() async {
    if (appPreferencesRepository != null) {
      return await appPreferencesRepository!.getValue('has_entered_before') ==
          'true';
    }
    return _enteredBefore;
  }

  Future<void> markEntered() async {
    _enteredBefore = true;
    if (appPreferencesRepository != null) {
      await appPreferencesRepository!.setValue('has_entered_before', 'true');
    }
  }

  /// 測試或沒有資料庫時的暫存，結構與資料庫中的字串相同。
  final Map<String, String> _inProgressSessions = <String, String>{};

  static String _inProgressKey(String learnerId) =>
      'in_progress_session:$learnerId';

  Future<void> saveInProgressSession(
      String learnerId, InProgressSession session) async {
    final String encoded = session.encode();
    _inProgressSessions[learnerId] = encoded;
    if (appPreferencesRepository != null) {
      await appPreferencesRepository!
          .setValue(_inProgressKey(learnerId), encoded);
    }
  }

  Future<InProgressSession?> loadInProgressSession(String learnerId) async {
    if (appPreferencesRepository != null) {
      return InProgressSession.decode(
          await appPreferencesRepository!.getValue(_inProgressKey(learnerId)));
    }
    return InProgressSession.decode(_inProgressSessions[learnerId]);
  }

  Future<void> clearInProgressSession(String learnerId) async {
    _inProgressSessions.remove(learnerId);
    if (appPreferencesRepository != null) {
      await appPreferencesRepository!.deleteValue(_inProgressKey(learnerId));
    }
  }

  Future<void> setCurrentLearner(String learnerId) async {
    currentLearnerId = learnerId;
    if (appPreferencesRepository != null) {
      await appPreferencesRepository!.setValue('current_learner_id', learnerId);
    }
  }

  Future<void> saveAnswerSession({
    required AnswerSession session,
    required List<SessionAnswerRecord> records,
  }) async {
    _upsertAnswerSession(session, records);

    if (onSaveAnswerSession != null) {
      await onSaveAnswerSession!(session, records);
    } else if (answerSessionRepository != null) {
      await answerSessionRepository!.saveSession(
        session: session,
        records: records,
      );
    }
    answerSessionsSaved.value += 1;
  }

  Future<LearnerProfile> createLearner({
    required String displayName,
    required String minLevelStage,
    required String maxLevelStage,
    required String challengeTier,
    AvatarConfiguration? avatar,
    int maxLearnerProfiles = 1,
  }) async {
    if (learnerProfiles.length >= maxLearnerProfiles) {
      throw LearnerProfileLimitReached(maxLearnerProfiles);
    }
    final LearnerProfile profile = LearnerProfile(
      id: 'learner_${DateTime.now().toUtc().microsecondsSinceEpoch}',
      displayName: displayName,
      levelStage: maxLevelStage,
      minLevelStage: minLevelStage,
      maxLevelStage: maxLevelStage,
      challengeTier: challengeTier,
      createdAtIso: DateTime.now().toUtc().toIso8601String(),
      avatar: avatar,
    );

    learnerProfiles.add(profile);
    if (learnerProfileRepository != null) {
      await learnerProfileRepository!.save(profile);
    }
    if (currentLearnerId == null) {
      await setCurrentLearner(profile.id);
    }
    return profile;
  }

  Future<void> updateLearner(LearnerProfile profile) async {
    final int index =
        learnerProfiles.indexWhere((item) => item.id == profile.id);
    if (index == -1) {
      return;
    }

    learnerProfiles[index] = profile;
    if (learnerProfileRepository != null) {
      await learnerProfileRepository!.save(profile);
    }
  }

  Future<void> deleteLearner(String learnerId) async {
    if (learnerProfiles.length <= 1) {
      return;
    }

    final int index = learnerProfiles.indexWhere(
      (profile) => profile.id == learnerId,
    );
    if (index == -1) {
      return;
    }

    learnerProfiles.removeAt(index);
    if (learnerProfileRepository != null) {
      await learnerProfileRepository!.deleteById(learnerId);
    }
    if (questionProgressRepository != null) {
      await questionProgressRepository!.deleteByLearnerId(learnerId);
    }
    if (answerSessionRepository != null) {
      await answerSessionRepository!.deleteAnswerRecordsByLearnerId(learnerId);
      await answerSessionRepository!.deleteSessionsByLearnerId(learnerId);
    }
    _progressRecords.removeWhere((progress) => progress.learnerId == learnerId);
    final List<String> sessionIds = _answerSessions
        .where((session) => session.learnerId == learnerId)
        .map((session) => session.id)
        .toList();
    _answerSessions.removeWhere((session) => session.learnerId == learnerId);
    for (final String sessionId in sessionIds) {
      _sessionRecords.remove(sessionId);
    }

    if (currentLearnerId == learnerId) {
      final int nextIndex = index == 0 ? 0 : index - 1;
      await setCurrentLearner(learnerProfiles[nextIndex].id);
    }
  }

  Future<LearnerProgressSummary> getLearnerProgressSummary(
    String learnerId,
  ) async {
    final List<QuestionProgress> progressRecords =
        await _getLearnerQuestionProgress(learnerId);
    final int solvedCount = progressRecords.length;
    final int correctCount = progressRecords
        .where((progress) => progress.status == 'correct')
        .length;
    return LearnerProgressSummary(
      solvedCount: solvedCount,
      correctCount: correctCount,
    );
  }

  Future<Set<String>> getLearnerAnsweredQuestionIds(String learnerId) async =>
      (await _getLearnerQuestionProgress(learnerId))
          .map((QuestionProgress progress) => progress.questionId)
          .toSet();

  /// 最近一次作答是答錯的題目（還沒訂正），最近答錯的排前面。
  Future<List<String>> getLearnerMistakeQuestionIds(String learnerId) async {
    final List<QuestionProgress> mistakes = (await _getLearnerQuestionProgress(
            learnerId))
        .where((QuestionProgress progress) => progress.status == 'incorrect')
        .toList()
      ..sort((QuestionProgress left, QuestionProgress right) =>
          right.updatedAtIso.compareTo(left.updatedAtIso));
    return mistakes
        .map((QuestionProgress progress) => progress.questionId)
        .toList(growable: false);
  }

  Future<List<AnswerSession>> getLearnerAnswerSessions(String learnerId) async {
    if (answerSessionRepository != null) {
      return answerSessionRepository!.fetchByLearnerId(learnerId);
    }

    final List<AnswerSession> sessions = _answerSessions
        .where((session) => session.learnerId == learnerId)
        .toList()
      ..sort((left, right) => right.endedAtIso.compareTo(left.endedAtIso));
    return sessions;
  }

  Future<List<SessionAnswerRecord>> getSessionAnswerRecords(
      String sessionId) async {
    if (answerSessionRepository != null) {
      return answerSessionRepository!.fetchAnswerRecords(sessionId);
    }
    return List<SessionAnswerRecord>.from(
        _sessionRecords[sessionId] ?? const []);
  }

  /// 學習者所有練習與測驗的逐題作答紀錄。
  Future<List<SessionAnswerRecord>> getLearnerAnswerRecords(
    String learnerId,
  ) async {
    final List<AnswerSession> sessions =
        await getLearnerAnswerSessions(learnerId);
    final List<List<SessionAnswerRecord>> records = await Future.wait(
      sessions.map(
        (AnswerSession session) => getSessionAnswerRecords(session.id),
      ),
    );
    return <SessionAnswerRecord>[
      for (final List<SessionAnswerRecord> sessionRecords in records)
        ...sessionRecords,
    ];
  }

  Future<LearningActivitySummary> getLearnerLearningActivitySummary(
    String learnerId,
  ) async {
    final List<AnswerSession> sessions =
        await getLearnerAnswerSessions(learnerId);
    final List<List<SessionAnswerRecord>> records = await Future.wait(
      sessions.map(
        (AnswerSession session) => getSessionAnswerRecords(session.id),
      ),
    );
    final Map<String, List<SessionAnswerRecord>> recordsBySessionId =
        <String, List<SessionAnswerRecord>>{};
    for (int index = 0; index < sessions.length; index += 1) {
      recordsBySessionId[sessions[index].id] = records[index];
    }
    return LearningActivitySummary.fromSessions(
      sessions: sessions,
      recordsBySessionId: recordsBySessionId,
    );
  }

  Future<DailyMissionProgress> getLearnerDailyMissionProgress(
    String learnerId, {
    DateTime? date,
  }) async {
    final List<AnswerSession> sessions =
        await getLearnerAnswerSessions(learnerId);
    final List<List<SessionAnswerRecord>> records = await Future.wait(
      sessions
          .map((AnswerSession session) => getSessionAnswerRecords(session.id)),
    );
    return DailyMission.calculate(
      learnerId: learnerId,
      date: date ?? DateTime.now(),
      sessions: sessions,
      recordsBySessionId: <String, List<SessionAnswerRecord>>{
        for (int index = 0; index < sessions.length; index += 1)
          sessions[index].id: records[index],
      },
    );
  }

  void _upsertProgressRecord(QuestionProgress progress) {
    final int existingIndex = _progressRecords.indexWhere(
      (item) =>
          item.learnerId == progress.learnerId &&
          item.questionId == progress.questionId,
    );
    if (existingIndex == -1) {
      _progressRecords.add(progress);
      return;
    }
    _progressRecords[existingIndex] = progress;
  }

  Future<List<QuestionProgress>> _getLearnerQuestionProgress(
    String learnerId,
  ) async =>
      questionProgressRepository != null
          ? questionProgressRepository!.fetchByLearnerId(learnerId)
          : _progressRecords
              .where((QuestionProgress progress) =>
                  progress.learnerId == learnerId)
              .toList();

  void _upsertAnswerSession(
    AnswerSession session,
    List<SessionAnswerRecord> records,
  ) {
    final int existingIndex = _answerSessions.indexWhere(
      (item) => item.id == session.id,
    );
    if (existingIndex == -1) {
      _answerSessions.add(session);
    } else {
      _answerSessions[existingIndex] = session;
    }
    _sessionRecords[session.id] = List<SessionAnswerRecord>.from(records);
  }
}

class LearnerProfileLimitReached implements Exception {
  const LearnerProfileLimitReached(this.maxLearnerProfiles);

  final int maxLearnerProfiles;

  @override
  String toString() =>
      'LearnerProfileLimitReached(maxLearnerProfiles: $maxLearnerProfiles)';
}

class LearnerProgressSummary {
  const LearnerProgressSummary({
    required this.solvedCount,
    required this.correctCount,
  });

  final int solvedCount;
  final int correctCount;

  double get accuracyRate {
    if (solvedCount == 0) {
      return 0;
    }
    return correctCount / solvedCount;
  }
}
