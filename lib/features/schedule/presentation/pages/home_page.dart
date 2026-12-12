import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/settings/app_settings.dart';
import '../../../../core/utils/week_utils.dart';
import '../../../attendance/presentation/bloc/attendance_cubit.dart';
import '../../../attendance/presentation/pages/attendance_page.dart';
import '../../../attendance/presentation/widgets/skip_advice_chip.dart';
import '../../../../di.dart';
import '../../../homework/presentation/bloc/homework_cubit.dart';
import '../../../seasons/domain/season.dart';
import '../../../seasons/presentation/festive_garland.dart';
import '../../../seasons/presentation/seasonal_backdrop.dart';
import '../../../homework/presentation/pages/homework_page.dart';
import '../../../settings/presentation/backup_page.dart';
import '../../../settings/presentation/settings_page.dart';
import '../../../substitutions/presentation/bloc/substitutions_cubit.dart';
import '../../../substitutions/presentation/pages/substitutions_page.dart';
import '../../../substitutions/presentation/widgets/last_updated_line.dart';
import '../../domain/entities/bell_schedule.dart';
import '../../domain/entities/schedule_slot.dart';
import '../bloc/schedule_cubit.dart';
import '../widgets/day_switcher.dart';
import '../widgets/lesson_card.dart';
import '../widgets/week_overview.dart';
import '../share_day.dart';
import 'import_schedule_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = getIt<AppSettings>();

    return BlocListener<SubstitutionsCubit, SubstitutionsState>(
      listenWhen: (previous, current) => previous.status != current.status,
      listener: _onRefreshStatusChanged,
      child: BlocBuilder<ScheduleCubit, ScheduleState>(
        builder: (context, state) {
          if (state.error != null) {
            return _StartupErrorView(message: state.error!);
          }
          if (state.isLoading && state.day == null && !state.needsImport) {
            return const _StartupLoadingView();
          }
          if (state.needsImport) return const _NoScheduleView();

          final schedule = context.read<ScheduleCubit>();
          final today = WeekUtils.dayKey(DateTime.now());
          final offset =
              DateTime.utc(state.date.year, state.date.month, state.date.day)
                  .difference(DateTime.utc(today.year, today.month, today.day))
                  .inDays;
          final title = state.showWeek
              ? 'Неделя'
              : switch (offset) {
                  0 => 'Сегодня',
                  1 => 'Завтра',
                  -1 => 'Вчера',
                  _ => 'День',
                };
          return _ScheduleShell(
            state: state,
            schedule: Scaffold(
              appBar: AppBar(
                titleSpacing: 16,
                title: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(title,
                      style:
                          Theme.of(context).textTheme.headlineLarge?.copyWith(
                                fontWeight: FontWeight.w900,
                                letterSpacing: -1.2,
                              )),
                ),
                actions: [
                  _GroupPicker(state: state),
                  IconButton(
                    tooltip: state.showWeek ? 'День' : 'Неделя',
                    icon: Icon(state.showWeek
                        ? Icons.view_day_outlined
                        : Icons.calendar_month_outlined),
                    onPressed: () => schedule.setShowWeek(!state.showWeek),
                  ),
                  PopupMenuButton<void>(
                    tooltip: 'Ещё',
                    itemBuilder: (_) => [
                      PopupMenuItem<void>(
                        onTap: () => context
                            .read<SubstitutionsCubit>()
                            .refresh(targetDate: state.date),
                        child: const ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.cloud_download_outlined),
                          title: Text('Обновить замены'),
                        ),
                      ),
                      if (!state.showWeek)
                        PopupMenuItem<void>(
                          onTap: () => _shareDay(context, state),
                          child: const ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.image_outlined),
                            title: Text('Поделиться днём'),
                          ),
                        ),
                      PopupMenuItem<void>(
                        onTap: () => _openSettings(context),
                        child: const ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.settings_outlined),
                          title: Text('Настройки'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              // Сезонное оформление слушает настройки само: смена сезона или
              // выключателя движения видна сразу, без перезагрузки экрана.
              body: ListenableBuilder(
                listenable: settings,
                builder: (context, _) {
                  final now = DateTime.now();
                  final look = resolveSeasonLook(now, settings.seasonMode);
                  final dark = Theme.of(context).brightness == Brightness.dark;
                  final group = state.group;

                  return RepaintBoundary(
                    key: dayBoundaryKey,
                    child: SeasonalBackdrop(
                      look: look,
                      motion: settings.seasonalMotion,
                      plainBackground: dark && settings.amoledDark,
                      initialCount: settings.seasonalParticleCount,
                      onCountLearned: settings.setSeasonalParticleCount,
                      child: Column(
                        children: [
                          if (look?.festive ?? false)
                            FestiveGarland(
                              greeting: festiveGreeting(now),
                              motion: settings.seasonalMotion,
                            ),
                          const _RefreshBanner(),
                          if (state.showWeek) ...[
                            DaySwitcher(
                              date: state.date,
                              onSelect: (date) =>
                                  schedule.selectDate(date, keepWeekView: true),
                              showWeekends: settings.showWeekends,
                              weekOverview: true,
                            ),
                            const _RefreshRow(),
                          ],
                          Expanded(
                            child: state.showWeek && group != null
                                ? WeekOverview(
                                    repository: schedule.repository,
                                    weekStart:
                                        WeekUtils.startOfWeek(state.date),
                                    group: group,
                                    showWeekends: settings.showWeekends,
                                    subgroup: settings.subgroup,
                                    invertWeekParity: settings.invertWeekParity,
                                    bellSchedules: state.bellSchedules,
                                    onSelect: schedule.selectDate,
                                    onRefresh: () => context
                                        .read<SubstitutionsCubit>()
                                        .refresh(targetDate: state.date),
                                  )
                                : _DayBody(state: state, settings: settings),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }

  static void _onRefreshStatusChanged(
    BuildContext context,
    SubstitutionsState state,
  ) {
    final messenger = ScaffoldMessenger.of(context);
    if (state.status == RefreshStatus.success && state.report != null) {
      final report = state.report!;
      messenger.showSnackBar(SnackBar(
        content: Text(
          'Замены на ${WeekUtils.formatFullDate(report.date)}: '
          '${report.importedCount} шт.',
        ),
        // Снэкбар с кнопкой Flutter по умолчанию не закрывает сам
        // (persist = action != null) — сообщение висело до ручного свайпа.
        persist: false,
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Открыть',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SubstitutionsPage(date: report.date),
            ),
          ),
        ),
      ));
    } else if (state.status == RefreshStatus.failure && state.error != null) {
      messenger.showSnackBar(SnackBar(
        content: Text(state.error!),
        duration: const Duration(seconds: 6),
      ));
    }
  }

  static Future<void> _openSettings(BuildContext context) =>
      openSettings(context);

  /// Отправляет экран дня картинкой. Снимок берётся с того, что видно:
  /// если пар много и список прокручен, в картинку попадёт видимая часть.
  static Future<void> _shareDay(
    BuildContext context,
    ScheduleState state,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final caption = [
      if (state.group != null) state.group,
      WeekUtils.formatFullDate(state.date),
    ].join(' · ');

    try {
      await shareDayAsImage(boundaryKey: dayBoundaryKey, caption: caption);
    } on ShareDayException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Не удалось поделиться днём')),
      );
    }
  }
}

/// Область, которая уходит в картинку при «Поделиться днём».
///
/// Один ключ на всё приложение: экран дня в нём ровно один.
final dayBoundaryKey = GlobalKey();

/// Открывает настройки и перечитывает расписание после возврата.
///
/// Общая точка входа: до импорта расписания настройки доступны только
/// отсюда — без этого добраться до резервной копии для восстановления
/// было бы нечем, кроме как сначала вслепую импортировать файл.
Future<void> openSettings(BuildContext context) async {
  final scheduleCubit = context.read<ScheduleCubit>();
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => const SettingsPage()),
  );
  await scheduleCubit.reload();
}

/// Список пар на день. Держит таймер, чтобы отметка «сейчас» не устаревала.
class _DayBody extends StatefulWidget {
  const _DayBody({required this.state, required this.settings});

  final ScheduleState state;
  final AppSettings settings;

  @override
  State<_DayBody> createState() => _DayBodyState();
}

class _DayBodyState extends State<_DayBody> with WidgetsBindingObserver {
  Timer? _ticker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleTick();
  }

  void _scheduleTick() {
    _ticker?.cancel();
    final nextMinute =
        DateTime(_now.year, _now.month, _now.day, _now.hour, _now.minute + 1);
    _ticker = Timer(nextMinute.difference(_now), _tick);
  }

  void _tick() {
    setState(() => _now = DateTime.now());
    _scheduleTick();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _tick();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final settings = widget.settings;
    final day = state.day;

    if (day == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final calendar = DaySwitcher(
      date: state.date,
      onSelect: context.read<ScheduleCubit>().selectDate,
      showWeekends: settings.showWeekends,
      substitutionDays: state.substitutionWeekdays,
    );
    final content = day.isEmpty
        ? ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              calendar,
              _EmptyDayView(date: day.date),
              const _RefreshRow()
            ],
          )
        : _buildList(day, settings, calendar);

    // Горизонтальный свайп листает дни — вертикальная прокрутка не мешает.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity.abs() < 200) return;
        context.read<ScheduleCubit>().shiftDay(velocity < 0 ? 1 : -1);
      },
      child: RefreshIndicator(
        onRefresh: () =>
            context.read<SubstitutionsCubit>().refresh(targetDate: state.date),
        child: content,
      ),
    );
  }

  Widget _buildList(DaySchedule day, AppSettings settings, Widget calendar) {
    final isToday = WeekUtils.dayKey(_now) == day.date;
    final compact = settings.compactCards;

    // Отметки, профили предметов и «что взять» — из учёта посещений.
    final attendance = context.watch<AttendanceCubit>().state;

    // Незакрытые задания по предметам — значок на карточке пары.
    final homework = context.watch<HomeworkCubit>().state;
    final counts = <String, int>{};
    for (final task in homework.items) {
      if (task.isDone) continue;
      final key = task.subject.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
    }

    final highlight = settings.highlightCurrentLesson && isToday;
    final bells = widget.state.activeBells;
    final slots = day.slots;
    // Поднимаем текущую пару и оставшуюся часть дня. Без времени звонков
    // порядок из расписания важнее предположений о начале занятий.
    final focus = !highlight || compact
        ? -1
        : slots.indexWhere((slot) =>
            !slot.isCancelled &&
            bells?.timeFor(slot.pairNumber)?.countdown(_now, day.date) != null);
    final first = focus < 0
        ? 0
        : slots
            .take(focus)
            .takeWhile((slot) =>
                bells?.timeFor(slot.pairNumber)?.isPast(_now, day.date) ??
                false)
            .length;
    final ordered = [...slots.skip(first), ...slots.take(first)];
    final focusedPair = focus < 0 ? null : slots[focus].pairNumber;
    final earlier = slots.length - first;
    return ListView.builder(
      key: ValueKey((day.date, day.groupName)),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: slots.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) return calendar;
        if (index == slots.length + 1) {
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: _DaySummary(
                  day: day, bells: bells, showAdvice: settings.showSkipAdvice),
            ),
            const _RefreshRow(),
          ]);
        }
        final i = index - 1;
        final slot = ordered[i];
        final bell = bells?.timeFor(slot.pairNumber);
        final active = highlight && !slot.isCancelled;
        final countdown = active && slot.pairNumber == focusedPair
            ? bell?.countdown(_now, day.date)
            : null;
        final nextSection = focusedPair != null &&
            i > 0 &&
            ordered[i - 1].pairNumber == focusedPair &&
            slot.pairNumber > focusedPair;
        return Padding(
          padding:
              EdgeInsets.fromLTRB(14, i == 0 ? 0 : (compact ? 6 : 9), 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (i == earlier || nextSection)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 5, 0, 10),
                  child: Text(i == earlier ? 'Ранее' : 'Дальше',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                ),
              LessonCard(
                key: ValueKey((day.date, slot.pairNumber, slot.subgroup)),
                slot: slot,
                bell: bell,
                compact: compact,
                countdown: countdown,
                isNow: active && (bell?.isNow(_now, day.date) ?? false),
                isPast: highlight && (bell?.isPast(_now, day.date) ?? false),
                homeworkCount: counts[slot.subject.toLowerCase()] ?? 0,
                entranceIndex: i,
                attendance: attendance.markFor(slot)?.status,
                onAttendanceTap: () =>
                    context.read<AttendanceCubit>().cycle(slot),
                requiredItems: attendance.itemsFor(slot.subject),
                isMajorSubject: attendance.isMajor(slot.subject),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Строка-сводка под списком: сколько пар, во сколько начало и конец,
/// а справа — вердикт, во что обойдётся пропуск этого дня.
class _DaySummary extends StatelessWidget {
  const _DaySummary({
    required this.day,
    required this.bells,
    this.showAdvice = true,
  });

  final DaySchedule day;
  final BellSchedule? bells;
  final bool showAdvice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final numbers = {
      for (final slot in day.slots)
        if (!slot.isCancelled) slot.pairNumber,
    }.toList()
      ..sort();
    final first = numbers.isEmpty ? null : bells?.timeFor(numbers.first);
    final last = numbers.isEmpty ? null : bells?.timeFor(numbers.last);

    final parts = <String>[
      numbers.isEmpty
          ? 'Нет занятий'
          : WeekUtils.formatPairCount(numbers.length),
      if (first != null && last != null) '${first.start} – ${last.end}',
      if (day.substitutionCount > 0) 'замен: ${day.substitutionCount}',
    ];

    // Вердикт считается по парам с уже наложенными заменами: снятая пара
    // в него не идёт, а заменённая идёт со своим новым предметом.
    final attendance = context.watch<AttendanceCubit>();
    final advice = showAdvice ? attendance.adviceFor(day.slots) : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 2),
      child: Row(
        children: [
          Icon(Icons.schedule_outlined,
              size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              parts.join('  ·  '),
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          if (day.substitutionCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(Icons.swap_horiz, size: 15, color: scheme.tertiary),
            ),
          if (advice != null && !advice.isEmpty) SkipAdviceChip(advice: advice),
        ],
      ),
    );
  }
}

class _GroupPicker extends StatelessWidget {
  const _GroupPicker({required this.state});

  final ScheduleState state;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final group = state.group ?? '—';

    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: state.availableGroups.length < 2
            ? null
            : () => _showGroupSheet(context),
        child: Container(
          constraints:
              BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .34),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(group,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(fontWeight: FontWeight.w700)),
              Text(
                  WeekUtils.weekTypeLabel(
                      state.day?.weekType ?? WeekUtils.weekTypeFor(state.date)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall),
            ])),
            if (state.availableGroups.length > 1)
              const Icon(Icons.expand_more, size: 18),
          ]),
        ),
      ),
    );
  }

  void _showGroupSheet(BuildContext context) {
    final cubit = context.read<ScheduleCubit>();
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Row(
                children: [
                  const Icon(Icons.groups_outlined, size: 20),
                  const SizedBox(width: 10),
                  Text(
                    'Группа',
                    style: Theme.of(sheetContext).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            Flexible(
              child: RadioGroup<String>(
                groupValue: state.group,
                onChanged: (value) {
                  if (value != null) cubit.selectGroup(value);
                  Navigator.of(sheetContext).pop();
                },
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final group in state.availableGroups)
                      RadioListTile<String>(value: group, title: Text(group)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _RefreshBanner extends StatelessWidget {
  const _RefreshBanner();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SubstitutionsCubit, SubstitutionsState>(
      builder: (context, state) {
        if (state.status != RefreshStatus.loading) {
          return const SizedBox.shrink();
        }
        return const LinearProgressIndicator(minHeight: 2);
      },
    );
  }
}

class _RefreshRow extends StatelessWidget {
  const _RefreshRow();

  @override
  Widget build(BuildContext context) {
    final busy = context.select(
        (SubstitutionsCubit c) => c.state.status == RefreshStatus.loading);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: [
        const Expanded(child: LastUpdatedLine(padding: EdgeInsets.zero)),
        IconButton.filledTonal(
          tooltip: 'Обновить замены',
          onPressed: busy
              ? null
              : () => context.read<SubstitutionsCubit>().refresh(
                  targetDate: context.read<ScheduleCubit>().state.date),
          icon: const Icon(Icons.cloud_download_outlined),
        ),
      ]),
    );
  }
}

class _EmptyDayView extends StatelessWidget {
  const _EmptyDayView({required this.date});

  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWeekend = date.weekday >= 6;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: Column(children: [
        Icon(
          key: ValueKey('empty-icon-$date'),
          isWeekend ? Icons.weekend_outlined : Icons.event_available_outlined,
          size: 56,
          color: theme.colorScheme.outline,
        ).animate().fadeIn(duration: 260.ms).scale(
              begin: const Offset(0.85, 0.85),
              end: const Offset(1, 1),
              duration: 260.ms,
              curve: Curves.easeOut,
            ),
        const SizedBox(height: 16),
        Text(
          isWeekend ? 'Выходной' : 'В этот день пар нет',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          WeekUtils.formatFullDate(date),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ]),
    );
  }
}

class _NoScheduleView extends StatelessWidget {
  const _NoScheduleView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Расписание'),
        actions: [
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => openSettings(context),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(36),
                    bottomRight: Radius.circular(36),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                  ),
                ),
                padding: const EdgeInsets.all(22),
                child: Icon(Icons.calendar_month_rounded,
                    size: 58, color: theme.colorScheme.onPrimaryContainer),
              ),
              const SizedBox(height: 20),
              Text('Ваше расписание',
                  style: theme.textTheme.headlineMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(
                'Загрузите файл Markdown или вставьте текст расписания. '
                'Замены появятся прямо в списке пар.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => _openImport(context),
                icon: const Icon(Icons.add),
                label: const Text('Импортировать расписание'),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => _openBackup(context),
                icon: const Icon(Icons.restore_outlined, size: 18),
                label: const Text('Восстановить из резервной копии'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openImport(BuildContext context) async {
    final cubit = context.read<ScheduleCubit>();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ImportSchedulePage()),
    );
    await cubit.reload();
  }

  Future<void> _openBackup(BuildContext context) async {
    final cubit = context.read<ScheduleCubit>();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BackupPage()),
    );
    await cubit.reload();
  }
}

/// Загрузка при старте. Если она затянулась, показываем подсказку —
/// молчаливая крутилка навсегда была бы худшим из вариантов.
class _StartupLoadingView extends StatefulWidget {
  const _StartupLoadingView();

  @override
  State<_StartupLoadingView> createState() => _StartupLoadingViewState();
}

class _StartupLoadingViewState extends State<_StartupLoadingView> {
  Timer? _watchdog;
  bool _slow = false;

  @override
  void initState() {
    super.initState();
    _watchdog = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _slow = true);
    });
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              if (_slow) ...[
                const SizedBox(height: 24),
                Text(
                  'Что-то долго',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'База данных не отвечает. Попробуйте перезапустить '
                  'приложение. Если не поможет — переустановите его: '
                  'загруженное расписание придётся импортировать заново.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 20),
                FilledButton.tonal(
                  onPressed: () => context.read<ScheduleCubit>().retry(),
                  child: const Text('Попробовать снова'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Показывает текст сбоя вместо бесконечной загрузки.
class _StartupErrorView extends StatelessWidget {
  const _StartupErrorView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Не удалось запуститься')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Icon(Icons.error_outline, size: 56, color: theme.colorScheme.error),
          const SizedBox(height: 16),
          Text(
            'Ошибка при чтении данных',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              message,
              style:
                  theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => context.read<ScheduleCubit>().retry(),
            child: const Text('Попробовать снова'),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: message));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Текст ошибки скопирован')),
                );
              }
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Скопировать ошибку'),
          ),
        ],
      ),
    );
  }
}

class _ScheduleShell extends StatefulWidget {
  const _ScheduleShell({required this.state, required this.schedule});

  final ScheduleState state;
  final Widget schedule;

  @override
  State<_ScheduleShell> createState() => _ScheduleShellState();
}

class _ScheduleShellState extends State<_ScheduleShell> {
  int _tab = 0;
  List<String> _subjects = const [];

  @override
  void initState() {
    super.initState();
    _syncAttendance();
  }

  @override
  void didUpdateWidget(covariant _ScheduleShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.date == widget.state.date &&
        oldWidget.state.group == widget.state.group) {
      return;
    }
    _syncAttendance();
  }

  /// Учёт посещений живёт своим кубитом, но смотрит на ту же группу и день,
  /// что и расписание. Синхронизируем здесь, а не в ScheduleCubit, чтобы
  /// расписание ничего не знало про отметки.
  ///
  /// Всегда после кадра: и initState, и didUpdateWidget выполняются внутри
  /// сборки, а setContext синхронно эмитит новое состояние — подписчики
  /// начали бы перестраиваться посреди уже идущей сборки.
  void _syncAttendance() {
    final state = widget.state;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context
          .read<AttendanceCubit>()
          .setContext(group: state.group, date: state.date);
    });
  }

  Future<void> _select(int tab) async {
    final schedule = context.read<ScheduleCubit>();
    if (tab == 0 && _tab == 0) {
      schedule.goToToday();
      final scroll = PrimaryScrollController.maybeOf(context);
      if (scroll != null && scroll.hasClients) {
        await scroll.animateTo(0,
            duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      }
      return;
    }
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _subjects = const [];
    });
    final group = widget.state.group;
    if (tab != 2 || group == null) return;
    List<String> subjects;
    try {
      subjects = await schedule.repository.subjects(group);
    } catch (_) {
      if (mounted && _tab == tab) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Не удалось загрузить подсказки предметов'),
        ));
      }
      return;
    }
    if (mounted && _tab == tab && widget.state.group == group) {
      setState(() => _subjects = subjects);
    }
  }

  @override
  Widget build(BuildContext context) {
    final homework = context.watch<HomeworkCubit>().state;
    final count = homework.items.where((task) => !task.isDone).length;
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _tab != 0) _select(0);
      },
      child: Scaffold(
        body: switch (_tab) {
          1 => SubstitutionsPage(date: widget.state.date),
          2 => HomeworkPage(subjects: _subjects),
          3 => _ProfilePage(state: widget.state),
          _ => widget.schedule,
        },
        bottomNavigationBar: NavigationBar(
          height: 72,
          backgroundColor: scheme.surface,
          indicatorColor: scheme.primaryContainer,
          selectedIndex: _tab,
          onDestinationSelected: _select,
          destinations: [
            const NavigationDestination(
                icon: Icon(Icons.calendar_today_outlined),
                selectedIcon: Icon(Icons.calendar_today),
                label: 'Сегодня'),
            const NavigationDestination(
                icon: Icon(Icons.swap_horiz_rounded), label: 'Замены'),
            NavigationDestination(
              icon: Badge.count(
                count: count,
                isLabelVisible: count > 0,
                backgroundColor: homework.overdue.isNotEmpty
                    ? scheme.error
                    : scheme.secondary,
                child: const Icon(Icons.assignment_turned_in_outlined),
              ),
              label: 'Задания',
            ),
            const NavigationDestination(
                icon: Icon(Icons.person_outline_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Профиль'),
          ],
        ),
      ),
    );
  }
}

class _ProfilePage extends StatelessWidget {
  const _ProfilePage({required this.state});

  final ScheduleState state;

  @override
  Widget build(BuildContext context) {
    final stats = context.watch<AttendanceCubit>().state.stats;
    final scheme = Theme.of(context).colorScheme;
    final group = state.group;
    return Scaffold(
      appBar: AppBar(title: const Text('Профиль')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(group ?? 'Моя группа',
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    if (stats.marked > 0) ...[
                      Text(
                          'Посещено ${stats.present} из ${stats.marked} отмеченных пар · ${stats.percent}%'),
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                          value: stats.rate,
                          borderRadius: BorderRadius.circular(8)),
                    ] else
                      const Text(
                          'Отмечайте посещаемость рядом с парой в расписании.'),
                  ]),
            ),
          ),
          const SizedBox(height: 12),
          ListTile(
            leading: const Icon(Icons.fact_check_outlined),
            title: const Text('Посещаемость'),
            subtitle: const Text('Статистика и профили предметов'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final repo = context.read<ScheduleCubit>().repository;
              final subjects =
                  group == null ? <String>[] : await repo.subjects(group);
              if (!context.mounted) return;
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => AttendancePage(subjects: subjects)));
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Настройки'),
            subtitle: const Text('Расписание, оформление и уведомления'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openSettings(context),
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Резервная копия'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final schedule = context.read<ScheduleCubit>();
              await Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const BackupPage()));
              await schedule.reload();
            },
          ),
        ],
      ),
    );
  }
}
