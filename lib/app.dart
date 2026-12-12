import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate;
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/database/database.dart';
import 'core/notifications/notification_router.dart';
import 'core/notifications/notification_service.dart';
import 'core/notifications/reminder_scheduler.dart';
import 'core/settings/app_settings.dart';
import 'core/telegram/telegram.dart';
import 'core/theme/app_theme.dart';
import 'di.dart';
import 'features/attendance/domain/repositories/attendance_repository.dart';
import 'features/attendance/presentation/bloc/attendance_cubit.dart';
import 'features/homework/domain/repositories/homework_repository.dart';
import 'features/homework/presentation/bloc/homework_cubit.dart';
import 'features/schedule/domain/repositories/schedule_repository.dart';
import 'features/schedule/presentation/bloc/schedule_cubit.dart';
import 'features/schedule/presentation/pages/home_page.dart';
import 'features/settings/domain/thanks_prompt.dart';
import 'features/settings/presentation/widgets/thanks_dialog.dart';
import 'features/substitutions/domain/repositories/substitutions_repository.dart';
import 'features/substitutions/presentation/bloc/substitutions_cubit.dart';
import 'features/verification/verification_page.dart';

class RaspisanieApp extends StatefulWidget {
  const RaspisanieApp({super.key});

  @override
  State<RaspisanieApp> createState() => _RaspisanieAppState();
}

class _RaspisanieAppState extends State<RaspisanieApp>
    with WidgetsBindingObserver {
  ScheduleCubit? _scheduleCubit;
  AttendanceCubit? _attendanceCubit;
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _telegramNavigator = _TelegramNavigator();
  StreamSubscription<String>? _tapSubscription;
  StreamSubscription<ForegroundNotification>? _foregroundSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final notifications = getIt<NotificationService>();
    _tapSubscription = notifications.onNotificationTap.listen(_handlePayload);
    if (kIsWeb) {
      if (verificationEnabled) unawaited(countOpening());
      _foregroundSubscription =
          notifications.onForegroundNotification.listen(_showReminder);
    }

    // Приложение могло быть полностью убито и запущено именно тапом по
    // уведомлению — такой payload стрим тапов не увидит, у него отдельный
    // путь. Проверяем один раз, как только появится Navigator.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      telegramReady(() => _navigatorKey.currentState?.maybePop());
      final settings = getIt<AppSettings>();
      await settings.recordLaunch();

      final payload = await notifications.consumeLaunchPayload();
      if (payload != null) {
        // Открыли тапом по уведомлению — человек пришёл за конкретным
        // делом, благодарность подождёт до обычного запуска.
        _handlePayload(payload);
        return;
      }
      await _maybeThank(settings);
    });
  }

  /// Изредка показывает окно «спасибо, что пользуетесь».
  Future<void> _maybeThank(AppSettings settings) async {
    final due = shouldShowThanks(
      launchCount: settings.launchCount,
      lastShown: settings.thanksShownAt,
      now: DateTime.now(),
    );
    if (!due) return;

    // Пока расписание не импортировано, благодарить не за что — человек
    // ещё на экране первой настройки.
    if (!await getIt<ScheduleRepository>().hasSchedule) return;

    // Даём главному экрану открыться, чтобы окно не выскочило поверх
    // заставки загрузки.
    await Future<void>.delayed(const Duration(seconds: 2));
    final context = _navigatorKey.currentContext;
    if (!mounted || context == null || !context.mounted) return;

    // Отмечаем до показа: если приложение закроют с открытым окном,
    // на следующем запуске оно не выскочит снова.
    await settings.setThanksShownAt(DateTime.now());
    if (!context.mounted) return;
    await showThanksDialog(context);
  }

  void _handlePayload(String payload) {
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    NotificationRouter.handle(context, payload);
  }

  void _showReminder(ForegroundNotification reminder) {
    final payload = reminder.payload;
    _messengerKey.currentState?.showSnackBar(SnackBar(
      content: Text(
        '${reminder.title}\n${reminder.body}',
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
      ),
      action: payload == null
          ? null
          : SnackBarAction(
              label: 'Открыть',
              onPressed: () => _handlePayload(payload),
            ),
    ));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tapSubscription?.cancel();
    _foregroundSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Фоновая задача пишет в базу из другого изолята, и потоки drift
    // в UI-изоляте об этом не узнают. Поэтому перечитываем при возврате.
    if (!kIsWeb && state == AppLifecycleState.resumed) {
      final database = getIt<AppDatabase>();
      database.notifyUpdates({
        TableUpdate.onTable(database.substitutions),
        TableUpdate.onTable(database.appMeta),
      });
      _scheduleCubit?.reload();
      // Кнопка «Был на всех» в шторке пишет отметки из другого изолята.
      _attendanceCubit?.reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = getIt<AppSettings>();

    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) {
            final cubit = ScheduleCubit(
              repository: getIt<ScheduleRepository>(),
              settings: settings,
              reminders: getIt<ReminderScheduler>(),
            )..init();
            _scheduleCubit = cubit;
            return cubit;
          },
        ),
        BlocProvider(
          create: (_) => HomeworkCubit(
            repository: getIt<HomeworkRepository>(),
            settings: settings,
            reminders: getIt<ReminderScheduler>(),
          )..load(),
        ),
        BlocProvider(
          create: (_) {
            final cubit = SubstitutionsCubit(
              getIt<SubstitutionsRepository>(),
              getIt<ReminderScheduler>(),
            );
            if (settings.autoRefreshOnLaunch &&
                settings.hasSubstitutionSource) {
              cubit.refresh();
            }
            return cubit;
          },
        ),
        BlocProvider(
          create: (_) {
            final cubit = AttendanceCubit(
              repository: getIt<AttendanceRepository>(),
              settings: settings,
            );
            _attendanceCubit = cubit;
            return cubit;
          },
        ),
      ],
      // Настройки — ChangeNotifier, поэтому смена темы перестраивает
      // MaterialApp без перезапуска приложения.
      child: AnimatedBuilder(
        animation: settings,
        builder: (context, _) => DynamicColorBuilder(
          builder: (lightDynamic, darkDynamic) {
            final accent = AppAccents.byId(settings.accentId);
            final useDynamic = settings.useDynamicColor;

            return MaterialApp(
              navigatorKey: _navigatorKey,
              scaffoldMessengerKey: _messengerKey,
              navigatorObservers: [if (kIsWeb) _telegramNavigator],
              title: 'Расписание',
              debugShowCheckedModeBanner: false,
              themeMode: settings.themeMode,
              theme: AppTheme.build(
                brightness: Brightness.light,
                seed: accent.seed,
                dynamicScheme: useDynamic ? lightDynamic?.harmonized() : null,
              ),
              darkTheme: AppTheme.build(
                brightness: Brightness.dark,
                seed: accent.seed,
                dynamicScheme: useDynamic ? darkDynamic?.harmonized() : null,
                amoled: settings.amoledDark,
              ),
              builder: (context, child) {
                final media = MediaQuery.of(context);
                // Системный масштаб умножаем на пользовательский, чтобы не
                // ломать доступность тем, кто уже увеличил шрифт в ОС.
                final systemScale = media.textScaler.scale(100) / 100;
                final combined =
                    (systemScale * settings.textScale).clamp(0.8, 1.8);

                return MediaQuery(
                  data: media.copyWith(
                    textScaler: TextScaler.linear(combined),
                  ),
                  child: child ?? const SizedBox.shrink(),
                );
              },
              home: const HomePage(),
            );
          },
        ),
      ),
    );
  }
}

class _TelegramNavigator extends NavigatorObserver {
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    setTelegramBackVisible(!topRoute.isFirst);
  }
}
