import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mathspring/competition_profiles.dart';
import 'package:mathspring/data/bundled/bundled_question_bank_repository.dart'
    as bundled;
import 'package:mathspring/data/local/app_services.dart';
import 'package:mathspring/ui/favorite_collection_palette.dart';
import 'package:mathspring/ui/figure_label_layout.dart';
import 'package:mathspring/ui/topic_palette.dart';
import 'package:mathspring/data/local/favorite_question_repository.dart';
import 'package:mathspring/models/answer_session.dart';
import 'package:mathspring/models/avatar_configuration.dart';
import 'package:mathspring/models/favorite_question.dart';
import 'package:mathspring/models/geometry_scene.dart';
import 'package:mathspring/models/question.dart';
import 'package:mathspring/models/question_bank.dart';
import 'package:mathspring/models/question_progress.dart';
import 'package:mathspring/models/in_progress_session.dart';
import 'package:mathspring/models/learner_profile.dart';
import 'package:mathspring/models/session_answer_record.dart';
import 'package:mathspring/services/learner_overview.dart';
import 'package:mathspring/services/learning_activity_summary.dart';
import 'package:mathspring/services/concept_labels.dart';
import 'package:mathspring/services/concept_mastery.dart';
import 'package:mathspring/services/daily_mission.dart';
import 'package:mathspring/services/formal_exam_preset.dart';
import 'package:mathspring/services/formal_exam_scoring.dart';
import 'package:mathspring/services/free_solution_allowance.dart';
import 'package:mathspring/services/math_text_formatter.dart';
import 'package:mathspring/services/monetization_service.dart';
import 'package:mathspring/services/reminder_planner.dart';
import 'package:mathspring/services/local_notifications_reminder_scheduler.dart';
import 'package:mathspring/services/reminder_scheduler.dart';
import 'package:mathspring/services/session_launch_plan_builder.dart';
import 'package:mathspring/services/storekit_monetization_service.dart';
import 'package:mathspring/ui/content_scroll_view.dart';
import 'package:mathspring/ui/layout_spec.dart';
import 'package:mathspring/widgets/avatar_editor.dart';
import 'package:mathspring/widgets/avatar_preview.dart';

part 'src/home_tabs.dart';
part 'src/review_tab.dart';
part 'src/settings_tab.dart';
part 'src/home_widgets.dart';
part 'src/learner_profiles.dart';
part 'src/library_pages.dart';
part 'src/practice_session.dart';
part 'src/quiz_session.dart';
part 'src/question_text.dart';
part 'src/app_strings.dart';
part 'src/question_figures.dart';
part 'src/session_helpers.dart';
part 'src/diagram_painters.dart';
part 'src/welcome_page.dart';
part 'src/practice_reminder_controller.dart';
part 'src/reminder_widgets.dart';

const String appSupportUrl = 'https://benwu777.github.io/MathSpring/support/';
const String appPrivacyPolicyUrl =
    'https://benwu777.github.io/MathSpring/privacy/';

/// 全站共用的視覺 token。頁面不應自行發明相近但不同的藍、灰或陰影。
abstract final class AppVisualTokens {
  static const Color canvas = Color(0xFFF8F8F5);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFF1F3F1);
  static const Color ink = Color(0xFF17201D);
  static const Color inkMuted = Color(0xFF5E6E69);
  static const Color outline = Color(0xFFD9DEE8);
  static const Color brand = Color(0xFF273B78);
  static const Color brandSoft = Color(0xFFE7EBF8);
  static const Color progress = Color(0xFF168A82);
  static const Color progressSoft = Color(0xFFDDF3F0);
  static const Color primary = brand;
  static const Color primarySoft = brandSoft;
  static const Color danger = Color(0xFFB54747);
}

/// 系統字級放大的上限。iOS 最大輔助字級約 3.1 倍會把首頁標題拆成好幾行、
/// 把按鈕擠出畫面；1.3 倍仍明顯放大，版面也撐得住。
abstract final class AppTextScale {
  static const double max = 1.3;
}

void main() {
  runApp(MathSpringApp(
    reminderScheduler: LocalNotificationsReminderScheduler(),
  ));
}

class MathSpringApp extends StatefulWidget {
  const MathSpringApp({
    super.key,
    this.services,
    this.monetizationService,
    this.reminderScheduler,
    this.showWelcome = true,
  });

  final AppServices? services;
  final MonetizationService? monetizationService;

  /// Where practice reminders are scheduled; null turns reminders off.
  final ReminderScheduler? reminderScheduler;

  /// 冷啟動時先顯示進入畫面（[WelcomePage]）。
  final bool showWelcome;

  @override
  State<MathSpringApp> createState() => _MathSpringAppState();
}

class _MathSpringAppState extends State<MathSpringApp>
    with WidgetsBindingObserver {
  Locale? _localeOverride;
  late final Future<AppServices> _servicesFuture;
  bool _entered = false;
  InProgressSession? _pendingResume;
  late final MonetizationService _monetization;
  PracticeReminderController? _reminders;

  Locale get _resolvedLocale =>
      _localeOverride ??
      AppStrings.resolveLocale(
        WidgetsBinding.instance.platformDispatcher.locale,
        AppStrings.supportedLocales,
      );

  @override
  void initState() {
    super.initState();
    final Future<AppServices> opened = widget.services == null
        ? AppServices.openDefault(
            defaultLearnerName: AppStrings(AppStrings.resolveLocale(
              WidgetsBinding.instance.platformDispatcher.locale,
              AppStrings.supportedLocales,
            )).defaultLearnerName,
          )
        : Future<AppServices>.value(widget.services!);
    // Injected services build the home right away, so attach reminders now;
    // opened ones attach before the FutureBuilder sees the services.
    if (widget.services != null) {
      _attachReminders(widget.services!);
    }
    // Apply the language chosen in the app before the first screen shows.
    _servicesFuture = opened.then((AppServices services) async {
      _attachReminders(services);
      final Locale? saved = await services.loadLocalePreference();
      if (saved != null && mounted) {
        setState(() => _localeOverride ??= saved);
        // Reminders may have been scheduled in the device language already.
        unawaited(_reminders?.refresh());
      }
      return services;
    });
    _monetization = widget.monetizationService ??
        StoreKitMonetizationService(
          gateway: InAppPurchaseStorefrontGateway(),
        );
    unawaited(_monetization.initialize());
    WidgetsBinding.instance.addObserver(this);
  }

  void _attachReminders(AppServices services) {
    if (_reminders != null) {
      return;
    }
    final PracticeReminderController reminders = PracticeReminderController(
      services: services,
      scheduler: widget.reminderScheduler ?? const NoopReminderScheduler(),
      locale: () => _resolvedLocale,
    );
    _reminders = reminders;
    unawaited(reminders.start());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_reminders?.refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reminders?.dispose();
    _monetization.dispose();
    super.dispose();
  }

  Widget _homeOrWelcome(AppServices services) {
    if (widget.showWelcome && !_entered) {
      return WelcomePage(
        services: services,
        onEnter: (InProgressSession? resume) => setState(() {
          _entered = true;
          _pendingResume = resume;
        }),
      );
    }
    return MathSpringHomePage(
      onLocaleChanged: _updateLocale,
      services: services,
      monetization: _monetization,
      reminders: _reminders,
      pendingResume: _pendingResume,
    );
  }

  void _updateLocale(Locale locale) {
    setState(() {
      _localeOverride = locale;
    });
    // Scheduled notification text follows the app language.
    unawaited(_reminders?.refresh());
    unawaited(_servicesFuture
        .then((AppServices services) => services.saveLocalePreference(locale)));
  }

  @override
  Widget build(BuildContext context) {
    const Color seedColor = AppVisualTokens.primary;
    final Locale resolvedLocale = _resolvedLocale;

    return MaterialApp(
      title: 'MathSpring',
      debugShowCheckedModeBanner: false,
      locale: resolvedLocale,
      supportedLocales: AppStrings.supportedLocales,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      // 字級依畫面寬度分級，iPad 不是放大的 iPhone。
      // 放在 builder 而不是 theme，是因為這裡才拿得到帶 MediaQuery 的 context；
      // 已經在用 Theme.of(context).textTheme 的畫面因此自動跟著縮放。
      builder: (BuildContext context, Widget? child) {
        final ThemeData base = Theme.of(context);
        return MediaQuery.withClampedTextScaling(
          maxScaleFactor: AppTextScale.max,
          child: MonetizationScope(
            service: _monetization,
            child: Theme(
              data: base.copyWith(
                textTheme: LayoutSpec.of(context).textThemeFrom(base.textTheme),
              ),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        );
      },
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.light,
          surface: AppVisualTokens.surface,
        ).copyWith(
          primary: AppVisualTokens.primary,
          onPrimary: Colors.white,
          primaryContainer: AppVisualTokens.primarySoft,
          onPrimaryContainer: const Color(0xFF273B78),
          surface: AppVisualTokens.surface,
          surfaceContainerHighest: AppVisualTokens.surfaceMuted,
          onSurface: AppVisualTokens.ink,
          onSurfaceVariant: AppVisualTokens.inkMuted,
          outline: AppVisualTokens.outline,
          error: AppVisualTokens.danger,
        ),
        scaffoldBackgroundColor: AppVisualTokens.canvas,
        dividerColor: AppVisualTokens.outline,
        textTheme: const TextTheme(
          displaySmall: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.0,
            color: AppVisualTokens.ink,
          ),
          headlineSmall: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: AppVisualTokens.ink,
          ),
          titleLarge: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: AppVisualTokens.ink,
          ),
          titleMedium: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppVisualTokens.ink,
          ),
          bodyLarge: TextStyle(
            fontSize: 15,
            height: 1.5,
            color: Color(0xFF34423E),
          ),
          bodyMedium: TextStyle(
            fontSize: 13,
            height: 1.4,
            color: AppVisualTokens.inkMuted,
          ),
          bodySmall: TextStyle(
            fontSize: 11,
            height: 1.35,
            color: Color(0xFF73817C),
          ),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppVisualTokens.canvas,
          foregroundColor: AppVisualTokens.ink,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          titleTextStyle: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppVisualTokens.ink,
            letterSpacing: -0.3,
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: AppVisualTokens.surface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 18,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppVisualTokens.outline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppVisualTokens.outline),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide:
                const BorderSide(color: AppVisualTokens.primary, width: 1.2),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 44),
            foregroundColor: AppVisualTokens.primary,
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          // 只留圖示（2026-11-01 使用者回饋 60 仍太佔空間）；分頁名稱改由
          // NavigationDestination 的 tooltip 與語意標籤提供。
          height: 48,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
          backgroundColor: AppVisualTokens.surface,
          indicatorColor: AppVisualTokens.brandSoft,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          labelTextStyle: WidgetStatePropertyAll<TextStyle>(
            TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppVisualTokens.inkMuted,
            ),
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 1,
          color: AppVisualTokens.surface,
          shadowColor: const Color(0x1217201D),
          surfaceTintColor: Colors.transparent,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppVisualTokens.outline),
          ),
        ),
        iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: AppVisualTokens.inkMuted,
            minimumSize: const Size.square(48),
          ),
        ),
        chipTheme: ChipThemeData(
          backgroundColor: AppVisualTokens.surfaceMuted,
          selectedColor: AppVisualTokens.progressSoft,
          side: const BorderSide(color: AppVisualTokens.outline),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          labelStyle: const TextStyle(
            color: AppVisualTokens.inkMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      home: ValueListenableBuilder<MonetizationState>(
        valueListenable: _monetization,
        builder: (BuildContext context, MonetizationState monetization, _) =>
            widget.services != null
                ? _homeOrWelcome(widget.services!)
                : FutureBuilder<AppServices>(
                    future: _servicesFuture,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Scaffold(
                          body: Center(child: CircularProgressIndicator()),
                        );
                      }
                      return _homeOrWelcome(snapshot.data!);
                    },
                  ),
      ),
    );
  }
}

class MonetizationScope extends InheritedNotifier<MonetizationService> {
  static final MonetizationService _fallback = NoopMonetizationService();

  const MonetizationScope({
    super.key,
    required MonetizationService service,
    required super.child,
  }) : super(notifier: service);

  static MonetizationService of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MonetizationScope>()
          ?.notifier ??
      _fallback;
}
