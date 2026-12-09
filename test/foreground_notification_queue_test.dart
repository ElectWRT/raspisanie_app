import 'package:flutter_test/flutter_test.dart';
import 'package:raspisanie_app/core/notifications/foreground_notification_queue.dart';

void main() {
  testWidgets('a foreground reminder delivers its title, body and route',
      (tester) async {
    final delivered = <ForegroundNotification>[];
    final queue = ForegroundNotificationQueue(
      onDelivery: delivered.add,
      now: tester.binding.clock.now,
    );
    final when = tester.binding.clock.now().add(const Duration(minutes: 5));

    expect(
      queue.schedule(
        id: 0,
        when: when,
        notification: const ForegroundNotification(
          title: 'Математика',
          body: 'Звонок в 08:30',
          payload: 'lesson:2026-12-09',
        ),
      ),
      isTrue,
    );
    expect(queue.pending.length, 1);
    await tester.pump(const Duration(minutes: 4));
    expect(delivered, isEmpty);

    await tester.pump(const Duration(minutes: 1));
    expect(delivered.single.title, 'Математика');
    expect(delivered.single.body, 'Звонок в 08:30');
    expect(delivered.single.payload, 'lesson:2026-12-09');
    expect(queue.pending, isEmpty);
  });

  testWidgets('clearing reminders cancels their delivery', (tester) async {
    final delivered = <ForegroundNotification>[];
    final queue = ForegroundNotificationQueue(
      onDelivery: delivered.add,
      now: tester.binding.clock.now,
    );
    final when = tester.binding.clock.now().add(const Duration(minutes: 5));
    queue.schedule(
      id: 0,
      when: when,
      notification: const ForegroundNotification(title: 'Пара', body: ''),
    );

    queue.clear();
    await tester.pump(const Duration(minutes: 5));
    expect(queue.pending, isEmpty);
    expect(delivered, isEmpty);
  });

  testWidgets('a reminder in the past is not queued', (tester) async {
    final delivered = <ForegroundNotification>[];
    final queue = ForegroundNotificationQueue(
      onDelivery: delivered.add,
      now: tester.binding.clock.now,
    );
    final when =
        tester.binding.clock.now().subtract(const Duration(minutes: 1));

    expect(
      queue.schedule(
        id: 0,
        when: when,
        notification: const ForegroundNotification(title: 'Пара', body: ''),
      ),
      isFalse,
    );
    await tester.pump(const Duration(minutes: 1));
    expect(delivered, isEmpty);
  });

  testWidgets('homework reminders can be scheduled more than 25 days ahead',
      (tester) async {
    final delivered = <ForegroundNotification>[];
    final queue = ForegroundNotificationQueue(
      onDelivery: delivered.add,
      now: tester.binding.clock.now,
    );
    final when = tester.binding.clock.now().add(const Duration(days: 30));
    queue.schedule(
      id: 0,
      when: when,
      notification: const ForegroundNotification(
        title: 'Домашка',
        body: 'Сдать отчёт',
      ),
    );

    await tester.pump(const Duration(days: 29));
    expect(delivered, isEmpty);
    await tester.pump(const Duration(days: 1));
    expect(delivered.single.title, 'Домашка');
  });
}
