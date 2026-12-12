import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../../../core/database/database.dart';

import '../../domain/entities/schedule_slot.dart';

/// Карточка одной пары. Замена подсвечивается цветом и показывает,
/// что стояло в расписании раньше.
class LessonCard extends StatelessWidget {
  const LessonCard({
    super.key,
    required this.slot,
    this.bell,
    this.compact = false,
    this.isNow = false,
    this.countdown,
    this.isPast = false,
    this.homeworkCount = 0,
    this.entranceIndex,
    this.attendance,
    this.onAttendanceTap,
    this.requiredItems = const [],
    this.isMajorSubject = false,
  });

  final ScheduleSlot slot;
  final BellTime? bell;

  /// Отметка посещения. null — пара ещё не отмечена.
  final AttendanceStatus? attendance;

  /// Тап по кружку отметки. null убирает кружок совсем — например,
  /// в превью настроек, где отмечать нечего.
  final VoidCallback? onAttendanceTap;

  /// Что взять на пару из профиля предмета.
  final List<String> requiredItems;

  /// Профильный предмет — помечаем, потому что пропуск дороже.
  final bool isMajorSubject;

  /// Плотная вёрстка — меньше отступов, скрыта строка «было».
  final bool compact;

  /// Пара идёт прямо сейчас.
  final bool isNow;
  final ({int minutes, double? progress})? countdown;

  /// Пара уже закончилась — гасим её, чтобы взгляд цеплялся за актуальное.
  final bool isPast;

  /// Сколько незакрытых заданий по этому предмету.
  final int homeworkCount;

  /// Позиция в списке — только для лёгкой задержки входной анимации.
  /// null отключает анимацию появления (например, в превью настроек).
  final int? entranceIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final accent = slot.isCancelled
        ? scheme.error
        : slot.isSubstitution
            ? scheme.tertiary
            : scheme.primary;

    final timer = countdown;
    final featured = timer != null;
    final padding = featured ? 19.0 : (compact ? 9.0 : 13.0);
    final tint = featured || isNow
        ? scheme.primaryContainer
        : slot.isSubstitution
            ? Color.alphaBlend(accent.withValues(alpha: .09), scheme.surface)
            : Color.alphaBlend(
                scheme.primary.withValues(alpha: .065), scheme.surface);
    final card = AnimatedContainer(
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: tint,
        borderRadius: featured
            ? const BorderRadius.only(
                topLeft: Radius.circular(36),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(36))
            : BorderRadius.circular(compact ? 14 : 22),
      ),
      padding: EdgeInsets.all(padding),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!featured) ...[
              _PairNumber(
                  number: slot.pairNumber,
                  bell: bell,
                  accent: accent,
                  compact: compact),
              SizedBox(width: compact ? 9 : 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (featured ||
                      slot.isSubstitution ||
                      isNow ||
                      isMajorSubject ||
                      slot.subgroup != null)
                    _Badges(
                      slot: slot,
                      accent: accent,
                      isNow: isNow,
                      isNext: featured && !isNow,
                      isMajor: isMajorSubject,
                    ),
                  Text(
                    slot.isCancelled ? 'Пара снята' : slot.subject,
                    style: (featured
                            ? theme.textTheme.headlineSmall
                            : compact
                                ? theme.textTheme.titleSmall
                                : theme.textTheme.titleMedium)
                        ?.copyWith(
                      fontWeight: featured ? FontWeight.w900 : FontWeight.w700,
                      height: 1.15,
                      letterSpacing: featured ? -.6 : 0,
                      color: slot.isCancelled ? scheme.error : null,
                    ),
                  ),
                  if (featured && bell != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                          '${slot.pairNumber} пара · ${bell!.start} – ${bell!.end}',
                          style: theme.textTheme.titleSmall),
                    ),
                  if (!compact &&
                      slot.isSubstitution &&
                      slot.originalSubject != null &&
                      slot.originalSubject != slot.subject)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        'Было: ${slot.originalSubject}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                  if (!slot.isCancelled) ...[
                    SizedBox(height: compact ? 5 : 8),
                    _MetaRow(
                      teacher: slot.teacher,
                      room: slot.room,
                      compact: compact,
                    ),
                  ],
                  if (!slot.isCancelled && homeworkCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Icon(Icons.assignment_outlined,
                              size: 14, color: scheme.secondary),
                          const SizedBox(width: 4),
                          Flexible(
                              child: Text(
                            homeworkCount == 1
                                ? 'есть домашка'
                                : 'домашки: $homeworkCount',
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: scheme.secondary),
                          )),
                        ],
                      ),
                    ),
                  if (!slot.isCancelled && slot.jointGroups.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.groups_outlined,
                              size: 14, color: scheme.tertiary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              slot.jointGroups.length == 1
                                  ? 'Совмещёнка с группой '
                                      '${slot.jointGroups.single}'
                                  : 'Совмещёнка с группами '
                                      '${slot.jointGroups.join(', ')}',
                              style: theme.textTheme.labelSmall
                                  ?.copyWith(color: scheme.tertiary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!slot.isCancelled && requiredItems.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.backpack_outlined,
                              size: 14, color: scheme.primary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Взять: ${requiredItems.join(', ')}',
                              style: theme.textTheme.labelSmall
                                  ?.copyWith(color: scheme.primary),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (slot.note != null && slot.note!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        slot.note!,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
            ),
            if (featured || onAttendanceTap != null && !slot.isCancelled)
              Column(
                children: [
                  if (featured &&
                      MediaQuery.sizeOf(context).width >= 350 &&
                      MediaQuery.textScalerOf(context).scale(16) < 22)
                    const _PaperPlane(),
                  if (onAttendanceTap != null && !slot.isCancelled)
                    _AttendanceDot(status: attendance, onTap: onAttendanceTap!),
                ],
              ),
          ],
        ),
        if (timer != null) ...[
          const SizedBox(height: 12),
          Text('${isNow ? 'До звонка' : 'До начала'} ${timer.minutes} мин',
              style: theme.textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700)),
          if (timer.progress != null) ...[
            const SizedBox(height: 6),
            CustomPaint(
              size: const Size.fromHeight(14),
              painter: _WaveProgress(timer.progress!, scheme.primary),
            ),
          ],
        ],
      ]),
    );

    // Прошедшая пара гаснет плавно, а не скачком — та же причина, что и
    // выше: тикает таймер, а не действие пользователя.
    final faded = AnimatedOpacity(
      duration:
          reduceMotion ? Duration.zero : const Duration(milliseconds: 400),
      curve: Curves.easeOut,
      opacity: isPast ? 0.68 : 1,
      child: card,
    );

    final index = entranceIndex;
    if (index == null || reduceMotion) return faded;

    // Появление списка при открытии дня или свайпе между днями.
    // flutter_animate играет один раз при монтировании виджета — переключение
    // дня создаёт новые элементы ListView, так что анимация естественно
    // повторяется для каждого дня.
    return faded
        .animate(delay: Duration(milliseconds: 30 * index))
        .fadeIn(duration: 220.ms, curve: Curves.easeOut)
        .slideY(begin: 0.08, end: 0, duration: 220.ms, curve: Curves.easeOut);
  }
}

/// Кружок отметки посещения. Тап прокручивает состояния по кругу:
/// не отмечено → был → пропустил → уважительная → снова не отмечено.
/// Отдельного экрана не нужно — отмечать удобнее прямо в списке.
class _AttendanceDot extends StatelessWidget {
  const _AttendanceDot({required this.status, required this.onTap});

  final AttendanceStatus? status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, tooltip) = switch (status) {
      null => (
          Icons.radio_button_unchecked,
          scheme.outline,
          'Не отмечено — нажмите, чтобы отметить'
        ),
      AttendanceStatus.present => (
          Icons.check_circle,
          scheme.primary,
          'Был на паре'
        ),
      AttendanceStatus.absent => (Icons.cancel, scheme.error, 'Пропустил'),
      AttendanceStatus.excused => (
          Icons.verified_outlined,
          scheme.tertiary,
          'Пропустил по уважительной причине'
        ),
    };

    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Icon(icon, size: 22, color: color),
        ),
      ),
    );
  }
}

class _Badges extends StatelessWidget {
  const _Badges({
    required this.slot,
    required this.accent,
    required this.isNow,
    required this.isNext,
    this.isMajor = false,
  });

  final ScheduleSlot slot;
  final Color accent;
  final bool isNow;
  final bool isNext;
  final bool isMajor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final badges = <(String, Color)>[
      if (isNow) ('Сейчас', scheme.onPrimaryContainer),
      if (isNext) ('Далее', scheme.onPrimaryContainer),
      if (slot.isSubstitution && !slot.isCancelled && !slot.isExtra)
        ('Замена', accent),
      if (slot.isExtra) ('ДОБАВЛЕНА', accent),
      if (isMajor && !slot.isCancelled) ('ПРОФИЛЬНЫЙ', scheme.secondary),
      if (slot.subgroup != null) ('${slot.subgroup} подгруппа', accent),
    ];

    if (badges.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final (label, color) in badges)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: label == 'Замена'
                    ? scheme.tertiaryContainer
                    : color.withValues(alpha: 0.09),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: label == 'Замена' ? scheme.onTertiaryContainer : color,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PairNumber extends StatelessWidget {
  const _PairNumber({
    required this.number,
    required this.accent,
    required this.compact,
    this.bell,
  });

  final int number;
  final Color accent;
  final bool compact;
  final BellTime? bell;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: compact ? 48 : 59,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bell != null) ...[
            FittedBox(
                child: Text(bell!.start,
                    style: (compact
                            ? theme.textTheme.titleSmall
                            : theme.textTheme.titleMedium)
                        ?.copyWith(fontWeight: FontWeight.w900))),
            FittedBox(
                child: Text(bell!.end,
                    style: theme.textTheme.labelMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
          ],
          const SizedBox(height: 3),
          FittedBox(
              child: Text('$number пара',
                  style: theme.textTheme.labelSmall?.copyWith(color: accent))),
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow(
      {required this.teacher, required this.room, required this.compact});

  final String teacher;
  final String room;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style =
        compact ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium;
    return Wrap(
      spacing: 10,
      runSpacing: 3,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (room.isNotEmpty)
          Text.rich(
              TextSpan(children: [
                const WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(Icons.location_on_outlined, size: 17)),
                TextSpan(text: ' $room'),
              ]),
              style: style?.copyWith(fontWeight: FontWeight.w800)),
        if (teacher.isNotEmpty)
          Text(teacher,
              style:
                  style?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

class _PaperPlane extends StatelessWidget {
  const _PaperPlane();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(64, 64),
      painter: _PlanePainter(Theme.of(context).colorScheme.primary),
    );
  }
}

class _PlanePainter extends CustomPainter {
  const _PlanePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paper = Paint()..color = color;
    canvas.drawPath(
        Path()
          ..moveTo(2, 20)
          ..lineTo(63, 1)
          ..lineTo(45, 50)
          ..lineTo(28, 35)
          ..lineTo(18, 44)
          ..lineTo(18, 29)
          ..close(),
        paper);
    paper.color = Colors.white.withValues(alpha: .42);
    canvas.drawPath(
        Path()
          ..moveTo(2, 20)
          ..lineTo(63, 1)
          ..lineTo(18, 29)
          ..close(),
        paper);
    paper.color = Colors.black.withValues(alpha: .32);
    canvas.drawPath(
        Path()
          ..moveTo(18, 29)
          ..lineTo(63, 1)
          ..lineTo(24, 32)
          ..lineTo(18, 44)
          ..close(),
        paper);
    final trail = Path()
      ..moveTo(13, 47)
      ..cubicTo(2, 50, 20, 66, 23, 55)
      ..cubicTo(26, 47, 9, 54, 2, 63);
    paper
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    final metric = trail.computeMetrics().first;
    for (double i = 0; i < metric.length; i += 6) {
      canvas.drawPath(metric.extractPath(i, i + 2.5), paper);
    }
  }

  @override
  bool shouldRepaint(_PlanePainter oldDelegate) => oldDelegate.color != color;
}

class _WaveProgress extends CustomPainter {
  const _WaveProgress(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final wave = Path()..moveTo(3, size.height / 2);
    for (double x = 4; x <= size.width - 3; x++) {
      wave.lineTo(x, size.height / 2 + 3 * math.sin((x - 3) * math.pi / 30));
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: .18);
    canvas.drawPath(wave, paint);
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress, size.height));
    canvas.drawPath(wave, paint..color = color);
  }

  @override
  bool shouldRepaint(_WaveProgress oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
