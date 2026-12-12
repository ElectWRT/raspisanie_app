import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/utils/week_utils.dart';

/// Полоса с днями недели и переключением между неделями.
class DaySwitcher extends StatelessWidget {
  const DaySwitcher({
    super.key,
    required this.date,
    required this.onSelect,
    this.showWeekends = true,
    this.weekOverview = false,
    this.substitutionDays = const {},
  });

  final DateTime date;
  final ValueChanged<DateTime> onSelect;

  /// Показывать субботу и воскресенье.
  final bool showWeekends;
  final bool weekOverview;

  /// Дни недели (1..7), на которые есть замены — помечаем точкой.
  final Set<int> substitutionDays;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weekStart = WeekUtils.startOfWeek(date);
    final today = WeekUtils.dayKey(DateTime.now());
    final dayCount = showWeekends ? 7 : 5;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
                padding: EdgeInsets.zero,
                tooltip: 'Предыдущая неделя',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => onSelect(_shift(date, -7)),
              ),
              Expanded(
                child: Center(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => onSelect(today),
                    icon: Icon(
                      Icons.today_outlined,
                      size: 16,
                      color: WeekUtils.dayKey(date) == today
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    label: Text(
                      weekOverview
                          ? _weekCaption(weekStart, dayCount)
                          : _caption(date),
                      style: theme.textTheme.labelLarge,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                    ),
                  ),
                ),
              ),
              IconButton(
                constraints: const BoxConstraints.tightFor(
                  width: 40,
                  height: 40,
                ),
                padding: EdgeInsets.zero,
                tooltip: 'Следующая неделя',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => onSelect(_shift(date, 7)),
              ),
            ],
          ),
          if (!weekOverview)
            Row(
              children: [
                for (var i = 0; i < dayCount; i++)
                  Expanded(
                    child: _DayChip(
                      day: _shift(weekStart, i),
                      isSelected:
                          WeekUtils.dayKey(date) == _shift(weekStart, i),
                      isToday: today == _shift(weekStart, i),
                      hasSubstitutions: substitutionDays.contains(i + 1),
                      onTap: onSelect,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  static DateTime _shift(DateTime date, int days) =>
      DateTime(date.year, date.month, date.day + days);

  static String _weekCaption(DateTime start, int dayCount) {
    final end = _shift(start, dayCount - 1);
    final endMonth = WeekUtils.monthsGenitive[end.month - 1];
    if (start.month == end.month) return '${start.day}–${end.day} $endMonth';
    final startMonth = WeekUtils.monthsGenitive[start.month - 1];
    return '${start.day} $startMonth – ${end.day} $endMonth';
  }

  static String _caption(DateTime date) =>
      '${WeekUtils.dayName(date.weekday)}, ${date.day} '
      '${WeekUtils.monthsGenitive[date.month - 1]}';
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.hasSubstitutions,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool isToday;
  final bool hasSubstitutions;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final foreground = isSelected
        ? scheme.onPrimary
        : isToday
            ? scheme.primary
            : scheme.onSurface;

    return Semantics(
        selected: isSelected,
        label: hasSubstitutions ? 'Есть замены' : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => onTap(day),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (isSelected)
                  Positioned.fill(
                    child: ClipPath(
                      clipper: const _SoftFlowerClipper(),
                      child: AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        WeekUtils.dayNameShort(day.weekday),
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: foreground.withValues(alpha: 0.85),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: isToday && !isSelected
                            ? BoxDecoration(
                                border: Border.all(
                                  color: foreground.withValues(alpha: 0.75),
                                ),
                                borderRadius: BorderRadius.circular(20),
                              )
                            : null,
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.day}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: foreground,
                                fontWeight: isSelected || isToday
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            )),
                      ),
                      const SizedBox(height: 3),
                      // Точка показывает замену; пустое место сохраняет высоту ряда.
                      Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hasSubstitutions
                              ? (isSelected
                                  ? scheme.onPrimary
                                  : scheme.tertiary)
                              : Colors.transparent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ));
  }
}

/// Ненавязчивый цветочный край у активного дня.
class _SoftFlowerClipper extends CustomClipper<Path> {
  const _SoftFlowerClipper();

  @override
  Path getClip(Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radiusX = size.width / 2;
    final radiusY = size.height / 2;
    final path = Path();
    const steps = 96;
    for (var i = 0; i <= steps; i++) {
      final angle = 2 * math.pi * i / steps;
      final wave = 0.944 + 0.056 * math.cos(10 * angle);
      final point = Offset(
        center.dx + radiusX * wave * math.cos(angle),
        center.dy + radiusY * wave * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldReclip(covariant _SoftFlowerClipper oldClipper) => false;
}
