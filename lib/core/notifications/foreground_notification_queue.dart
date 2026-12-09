import 'dart:async';

/// Напоминание, которое можно показать внутри открытого приложения.
class ForegroundNotification {
  const ForegroundNotification({
    required this.title,
    required this.body,
    this.payload,
  });

  final String title;
  final String body;
  final String? payload;
}

/// Таймеры живут только в открытой вкладке или мини-приложении.
class ForegroundNotificationQueue {
  ForegroundNotificationQueue({
    required void Function(ForegroundNotification) onDelivery,
    DateTime Function() now = DateTime.now,
  })  : _onDelivery = onDelivery,
        _now = now;

  // Браузер ограничивает задержку одного таймера. Далёкие напоминания
  // (например, о домашнем задании) ждут в несколько шагов.
  static const _maxTimerDelay = Duration(days: 1);

  final void Function(ForegroundNotification) _onDelivery;
  final DateTime Function() _now;
  final _entries =
      <int, ({ForegroundNotification notification, Timer timer})>{};

  Map<int, ForegroundNotification> get pending => {
        for (final entry in _entries.entries)
          entry.key: entry.value.notification,
      };

  bool schedule({
    required int id,
    required DateTime when,
    required ForegroundNotification notification,
  }) {
    if (!when.isAfter(_now())) return false;
    _entries[id]?.timer.cancel();
    _arm(id, when, notification);
    return true;
  }

  void clear() {
    for (final entry in _entries.values) {
      entry.timer.cancel();
    }
    _entries.clear();
  }

  void _arm(int id, DateTime when, ForegroundNotification notification) {
    final remaining = when.difference(_now());
    final delay = remaining > _maxTimerDelay ? _maxTimerDelay : remaining;
    final timer = Timer(delay, () {
      if (when.isAfter(_now())) {
        _arm(id, when, notification);
        return;
      }
      _entries.remove(id);
      _onDelivery(notification);
    });
    _entries[id] = (notification: notification, timer: timer);
  }
}
