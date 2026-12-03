part of '../main.dart';

class _SettingsTab extends StatelessWidget {
  const _SettingsTab({
    super.key,
    required this.services,
    required this.onChanged,
    required this.currentLocale,
    required this.onLocaleChanged,
    required this.monetization,
    this.reminders,
  });

  final PracticeReminderController? reminders;
  final AppServices services;
  final VoidCallback onChanged;
  final Locale currentLocale;
  final ValueChanged<Locale> onLocaleChanged;
  final MonetizationService monetization;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CompactHeroBanner(
          title: strings.settingsTitle,
          info: strings.settingsInfo,
          icon: Icons.tune_rounded,
        ),
        const SizedBox(height: 18),
        _LearnerProfilesSection(
          title: strings.profilesTitle,
          info: strings.learnerProfilesInfo,
          services: services,
          onChanged: onChanged,
          maxLearnerProfiles: monetization.value.maxLearnerProfiles,
          hasFullUnlock: monetization.value.hasFullUnlock,
          onProfileLimitReached: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (_) => _FullUnlockSheet(monetization: monetization),
          ),
        ),
        if (services.learnerProfiles.length >= 2) ...[
          const SizedBox(height: 16),
          _LearnersOverviewSection(
            // 新增或刪除學習者時重新統計
            key: ValueKey<String>(services.learnerProfiles
                .map((LearnerProfile learner) => learner.id)
                .join(',')),
            services: services,
          ),
        ],
        const SizedBox(height: 16),
        _FullUnlockSection(monetization: monetization),
        const SizedBox(height: 16),
        _LocaleSettingsSection(
          currentLocale: currentLocale,
          onLocaleChanged: onLocaleChanged,
        ),
        if (reminders != null) ...[
          const SizedBox(height: 16),
          _ReminderSettingsSection(reminders: reminders!),
        ],
        const SizedBox(height: 16),
        _ProgressSection(
          title: strings.progressTitle,
          info: strings.progressInfo,
          services: services,
        ),
        const SizedBox(height: 16),
        const _SupportAndPrivacySection(),
      ],
    );
  }
}

class _FullUnlockSection extends StatelessWidget {
  const _FullUnlockSection({required this.monetization});

  final MonetizationService monetization;

  Future<void> _showPaywall(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _FullUnlockSheet(monetization: monetization),
      );

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    return ValueListenableBuilder<MonetizationState>(
      valueListenable: monetization,
      builder: (BuildContext context, MonetizationState state, _) =>
          _SectionCard(
        title: state.hasFullUnlock
            ? strings.fullUnlockUnlockedTitle
            : strings.fullUnlockTitle,
        subtitle: state.hasFullUnlock
            ? strings.fullUnlockUnlockedSubtitle
            : strings.fullUnlockSubtitle,
        trailing: state.hasFullUnlock
            ? const Icon(Icons.verified_rounded, color: AppVisualTokens.brand)
            : TextButton(
                key: const ValueKey<String>('open_full_unlock'),
                // Stays tappable without a product so the sheet's restore
                // action is always reachable.
                onPressed: () => _showPaywall(context),
                child:
                    Text(state.product?.price ?? strings.purchaseUnavailable),
              ),
        child: const SizedBox.shrink(),
      ),
    );
  }
}

class _LockedSolutionSteps extends StatelessWidget {
  const _LockedSolutionSteps();

  @override
  Widget build(BuildContext context) {
    final MonetizationService monetization = MonetizationScope.of(context);
    final AppStrings strings = AppStrings.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        key: const ValueKey<String>('unlock_solution_steps'),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => _FullUnlockSheet(monetization: monetization),
        ),
        icon: const Icon(Icons.lock_outline),
        label: Text(strings.unlockSolutionSteps),
      ),
    );
  }
}

/// 免費版：每天可自選 [FreeSolutionAllowance.dailyLimit] 題看完整詳解；
/// 完整版直接顯示。
class _SolutionStepsGate extends StatefulWidget {
  const _SolutionStepsGate({
    required this.services,
    required this.questionId,
    required this.steps,
  });

  final AppServices services;
  final String questionId;
  final Widget steps;

  @override
  State<_SolutionStepsGate> createState() => _SolutionStepsGateState();
}

class _SolutionStepsGateState extends State<_SolutionStepsGate> {
  FreeSolutionAllowance? _allowance;
  final GlobalKey _stepsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _loadAllowance();
  }

  @override
  void didUpdateWidget(covariant _SolutionStepsGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.questionId != widget.questionId) {
      _allowance = null;
      _loadAllowance();
    }
  }

  Future<void> _loadAllowance() async {
    final FreeSolutionAllowance allowance =
        await widget.services.getFreeSolutionAllowance();
    if (!mounted) return;
    setState(() => _allowance = allowance);
  }

  Future<void> _useFreeSolution() async {
    final bool unlocked =
        await widget.services.unlockFreeSolution(widget.questionId);
    if (!mounted) return;
    if (!unlocked) {
      await _loadAllowance();
      return;
    }
    final FreeSolutionAllowance allowance =
        await widget.services.getFreeSolutionAllowance();
    if (!mounted) return;
    setState(() => _allowance = allowance);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final BuildContext? stepsContext = _stepsKey.currentContext;
      if (stepsContext == null) return;
      Scrollable.ensureVisible(
        stepsContext,
        alignment: 0.1,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Widget _visibleSteps() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(key: _stepsKey),
          widget.steps,
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (MonetizationScope.of(context).value.canViewSolutionSteps) {
      return widget.steps;
    }
    final AppStrings strings = AppStrings.of(context);
    final FreeSolutionAllowance? allowance = _allowance;
    if (allowance == null) {
      return const SizedBox.shrink();
    }
    if (allowance.isUnlocked(widget.questionId)) {
      return _visibleSteps();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (allowance.remaining > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: const ValueKey<String>('use_free_solution'),
              onPressed: _useFreeSolution,
              icon: const Icon(Icons.lightbulb_outline),
              label: Text(strings.useFreeSolution(allowance.remaining)),
            ),
          )
        else
          Text(
            strings.freeSolutionsUsedUp(FreeSolutionAllowance.dailyLimit),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppVisualTokens.inkMuted,
                ),
          ),
        const SizedBox(height: 8),
        const _LockedSolutionSteps(),
      ],
    );
  }
}

class _FullUnlockSheet extends StatefulWidget {
  const _FullUnlockSheet({required this.monetization});

  final MonetizationService monetization;

  @override
  State<_FullUnlockSheet> createState() => _FullUnlockSheetState();
}

class _FullUnlockSheetState extends State<_FullUnlockSheet> {
  MonetizationService get monetization => widget.monetization;

  @override
  void initState() {
    super.initState();
    // The launch query may have failed (offline, or before the store was
    // ready); ask again now that someone actually wants to buy.
    // After the first frame: reloading changes the store state, which must
    // not happen while the sheet itself is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          monetization.value.product == null &&
          !monetization.value.hasFullUnlock) {
        unawaited(monetization.reloadProducts());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
        child: ValueListenableBuilder<MonetizationState>(
          valueListenable: monetization,
          builder: (BuildContext context, MonetizationState state, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.fullUnlockTitle,
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              Text(strings.fullUnlockDescription),
              const SizedBox(height: 20),
              if (state.errorMessage != null) ...[
                Text(strings.purchaseFailed,
                    style: const TextStyle(color: Colors.red)),
                const SizedBox(height: 12),
              ],
              if (state.restoreFoundNothing) ...[
                Text(strings.nothingToRestore),
                const SizedBox(height: 12),
              ],
              if (state.hasFullUnlock)
                Text(strings.fullUnlockAlreadyPurchased)
              else ...[
                if (state.product == null &&
                    state.status == MonetizationStatus.loading)
                  const Center(child: CircularProgressIndicator())
                else if (state.product == null) ...[
                  Text(strings.fullUnlockProductUnavailable),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: const ValueKey<String>('retry_load_product'),
                    onPressed: state.status == MonetizationStatus.restoring
                        ? null
                        : monetization.reloadProducts,
                    child: Text(strings.retryLoadProduct),
                  ),
                ] else
                  FilledButton(
                    key: const ValueKey<String>('purchase_full_unlock'),
                    onPressed: state.status == MonetizationStatus.purchasing ||
                            state.status == MonetizationStatus.restoring
                        ? null
                        : monetization.purchaseFullUnlock,
                    child:
                        Text(strings.purchaseFullUnlock(state.product!.price)),
                  ),
                const SizedBox(height: 8),
                TextButton(
                  key: const ValueKey<String>('restore_purchases'),
                  onPressed: state.status == MonetizationStatus.purchasing ||
                          state.status == MonetizationStatus.restoring
                      ? null
                      : monetization.restorePurchases,
                  child: Text(strings.restorePurchases),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SupportAndPrivacySection extends StatelessWidget {
  const _SupportAndPrivacySection();

  static final Uri _supportUrl = Uri.parse(appSupportUrl);
  static final Uri _privacyUrl = Uri.parse(appPrivacyPolicyUrl);

  Future<void> _open(BuildContext context, Uri url) async {
    if (await launchUrl(url, mode: LaunchMode.externalApplication)) {
      return;
    }
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).linkOpenFailed)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    return _SectionCard(
      title: strings.helpAndPrivacyTitle,
      info: strings.helpAndPrivacyInfo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            key: const ValueKey<String>('open_support_link'),
            onPressed: () => _open(context, _supportUrl),
            icon: const Icon(Icons.support_agent_outlined),
            label: Text(strings.supportLinkLabel),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const ValueKey<String>('open_privacy_link'),
            onPressed: () => _open(context, _privacyUrl),
            icon: const Icon(Icons.privacy_tip_outlined),
            label: Text(strings.privacyLinkLabel),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.learner,
  });

  final String title;
  final LearnerProfile? learner;

  @override
  Widget build(BuildContext context) {
    final LayoutSpec layoutSpec = LayoutSpec.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 品牌 chip 必須可壓縮：英文的 appSubtitle 比中文長很多，
        // 在 390pt 寬的 iPhone 上會把整條 Row 撐爆 29px。
        Flexible(
          child: Container(
            key: const ValueKey<String>('top_bar_brand_chip'),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFDFEFF),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: const Color(0xFFE6EBF2)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0A0F172A),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Text(
              AppStrings.of(context).appSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: layoutSpec.microText,
                color: const Color(0xFF64748B),
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // App 名稱一定一行：字級放大時整個縮小，不要拆成「MathSprin / g」。
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  key: const ValueKey<String>('top_bar_title'),
                  maxLines: 1,
                  softWrap: false,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: layoutSpec.scaleText(20),
                        letterSpacing: -0.6,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                AppStrings.of(context).heroSubtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: layoutSpec.microText,
                  color: const Color(0xFF94A3B8),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        if (learner != null) ...[
          const SizedBox(width: 12),
          SizedBox(
            width: 124,
            child: _CurrentLearnerIdentity(learner: learner!),
          ),
        ],
      ],
    );
  }
}

class _CurrentLearnerIdentity extends StatelessWidget {
  const _CurrentLearnerIdentity({required this.learner});

  final LearnerProfile learner;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    final LayoutSpec layoutSpec = LayoutSpec.of(context);
    return Semantics(
      label:
          '${learner.displayName}, ${_learnerGradeRangeLabel(learner, strings)}',
      child: Row(
        key: const ValueKey<String>('current_learner_identity'),
        mainAxisSize: MainAxisSize.min,
        children: [
          AvatarPreview(configuration: learner.avatar, size: 36),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  learner.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontSize: layoutSpec.scaleText(13),
                        fontWeight: FontWeight.w700,
                      ),
                ),
                Text(
                  _learnerGradeRangeLabel(learner, strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: layoutSpec.microText,
                        color: const Color(0xFF64748B),
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 給家長看的總覽：每位學習者近 7 天的練習量、答對率與最弱的概念。
class _LearnersOverviewSection extends StatefulWidget {
  const _LearnersOverviewSection({super.key, required this.services});

  final AppServices services;

  @override
  State<_LearnersOverviewSection> createState() =>
      _LearnersOverviewSectionState();
}

class _LearnersOverviewSectionState extends State<_LearnersOverviewSection> {
  late final Future<Map<String, LearnerOverview>> _overviews = _load();

  Future<Map<String, LearnerOverview>> _load() async {
    final List<LearnerProfile> learners =
        List<LearnerProfile>.from(widget.services.learnerProfiles);
    final Map<String, List<SessionAnswerRecord>> recordsByLearner =
        <String, List<SessionAnswerRecord>>{
      for (final LearnerProfile learner in learners)
        learner.id: await widget.services.getLearnerAnswerRecords(learner.id),
    };
    final List<Question> questions =
        await bundled.BundledQuestionBankRepository()
            .loadQuestionsByIds(<String>{
      for (final List<SessionAnswerRecord> records in recordsByLearner.values)
        for (final SessionAnswerRecord record in records) record.questionId,
    }.toList());
    final Map<String, List<String>> tags = <String, List<String>>{
      for (final Question question in questions)
        question.id: question.conceptTags,
    };
    final DateTime now = DateTime.now();
    return <String, LearnerOverview>{
      for (final MapEntry<String, List<SessionAnswerRecord>> entry
          in recordsByLearner.entries)
        entry.key: LearnerOverview.fromRecords(
          entry.value,
          now: now,
          conceptTagsByQuestionId: tags,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    final Locale locale = Localizations.localeOf(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    return _SectionCard(
      cardKey: const ValueKey<String>('learners_overview'),
      title: strings.learnersOverviewTitle,
      info: strings.learnersOverviewInfo,
      child: FutureBuilder<Map<String, LearnerOverview>>(
        future: _overviews,
        builder: (BuildContext context,
            AsyncSnapshot<Map<String, LearnerOverview>> snapshot) {
          final Map<String, LearnerOverview>? overviews = snapshot.data;
          if (overviews == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return Column(
            children: [
              for (final LearnerProfile learner
                  in widget.services.learnerProfiles)
                if (overviews[learner.id] case final LearnerOverview overview)
                  Padding(
                    key: ValueKey<String>('learner_overview_${learner.id}'),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AvatarPreview(configuration: learner.avatar, size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${learner.displayName} · '
                                '${_learnerGradeRangeLabel(learner, strings)}',
                                style: textTheme.titleMedium,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                overview.answeredCount == 0
                                    ? strings.overviewNoRecentPractice
                                    : strings.overviewRecentPractice(
                                        overview.practiceDays,
                                        overview.answeredCount,
                                        (overview.correctCount *
                                                100 /
                                                overview.answeredCount)
                                            .round(),
                                      ),
                              ),
                              Text(
                                overview.weakestConcept == null
                                    ? strings.overviewNoWeakConcept
                                    : strings.overviewWeakestConcept(
                                        conceptLabel(
                                            overview.weakestConcept!, locale),
                                      ),
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppVisualTokens.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _LocaleSettingsSection extends StatelessWidget {
  const _LocaleSettingsSection({
    required this.currentLocale,
    required this.onLocaleChanged,
  });

  final Locale currentLocale;
  final ValueChanged<Locale> onLocaleChanged;

  @override
  Widget build(BuildContext context) {
    final AppStrings strings = AppStrings.of(context);
    return _SectionCard(
      title: strings.languageSettingsTitle,
      info: strings.languageSettingsInfo,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _LanguageButton(
            buttonKey: const ValueKey<String>('locale_option_zh'),
            label: strings.languageTraditionalChinese,
            selected: currentLocale.languageCode == 'zh' &&
                currentLocale.countryCode != 'CN',
            onPressed: () => onLocaleChanged(const Locale('zh', 'TW')),
          ),
          _LanguageButton(
            buttonKey: const ValueKey<String>('locale_option_zh_hans'),
            label: strings.languageSimplifiedChinese,
            selected: currentLocale.languageCode == 'zh' &&
                currentLocale.countryCode == 'CN',
            onPressed: () => onLocaleChanged(const Locale('zh', 'CN')),
          ),
          _LanguageButton(
            buttonKey: const ValueKey<String>('locale_option_en'),
            label: strings.languageEnglish,
            selected: currentLocale.languageCode == 'en',
            onPressed: () => onLocaleChanged(const Locale('en')),
          ),
          _LanguageButton(
            buttonKey: const ValueKey<String>('locale_option_ja'),
            label: strings.languageJapanese,
            selected: currentLocale.languageCode == 'ja',
            onPressed: () => onLocaleChanged(const Locale('ja')),
          ),
        ],
      ),
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({
    this.buttonKey,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final Key? buttonKey;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      key: buttonKey,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor:
            selected ? const Color(0xFF111827) : Colors.transparent,
        foregroundColor: selected ? Colors.white : const Color(0xFF4B5563),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      child: Text(label),
    );
  }
}
