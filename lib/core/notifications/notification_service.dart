import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'foreground_notification_queue.dart';
import 'notification_actions.dart';

export 'foreground_notification_queue.dart' show ForegroundNotification;

/// Кнопка прямо в уведомлении — действие без открытия приложения.
class QuickAction {
  const QuickAction({required this.id, required this.title});

  final String id;
  final String title;
}

/// Идентификатор кнопки «Был на всех» в напоминании об отметках.
const markAllPresentActionId = 'attendance-present';

/// Общий вид запланированного уведомления.
abstract class PendingReminder {
  DateTime get when;
  String get title;
  String get body;

  /// Кнопки в шторке. Пусто — уведомление только открывает приложение.
  List<QuickAction> get actions => const [];

  /// Куда вести при нажатии. Формат `тип:данные`, разбирается
  /// в NotificationRouter — так тап открывает нужный день или задание,
  /// а не просто выкидывает на главный экран.
  String get payload;
}

/// Ключи типов в payload уведомлений — общие для конструирования
/// и разбора, чтобы не разъехались при правке.
class NotificationPayload {
  const NotificationPayload._();

  static const lessonType = 'lesson';
  static const homeworkType = 'homework';
  static const substitutionsType = 'substitutions';
  static const attendanceType = 'attendance';

  static String forLesson(DateTime date) =>
      '$lessonType:${_dateOnly(date)}';

  static String forHomework(int id) => '$homeworkType:$id';

  /// Ведёт на день, в котором остались неотмеченные пары.
  static String forAttendance(DateTime date) =>
      '$attendanceType:${_dateOnly(date)}';

  /// Дата из payload вида `тип:ГГГГ-ММ-ДД`. null — payload без даты.
  static DateTime? dateOf(String? payload) {
    if (payload == null) return null;
    final parts = payload.split(':');
    if (parts.length < 2) return null;
    return DateTime.tryParse(parts.sublist(1).join(':'));
  }

  static String forSubstitutions(DateTime date) =>
      '$substitutionsType:${_dateOnly(date)}';

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

/// Одно запланированное напоминание о паре.
class LessonReminder implements PendingReminder {
  /// Момент, когда показать уведомление.
  @override
  final DateTime when;

  /// День, к которому относится пара — по нему открывается день при тапе.
  final DateTime date;

  /// Время звонка, «10:10».
  final String bellTime;

  /// За сколько минут до звонка.
  final int minutesBefore;

  final String subject;
  final String room;
  final String teacher;
  final int pairNumber;

  /// Пара пришла из документа замен — помечаем в тексте.
  final bool isSubstitution;

  const LessonReminder({
    required this.when,
    required this.date,
    required this.bellTime,
    required this.minutesBefore,
    required this.subject,
    required this.pairNumber,
    this.room = '',
    this.teacher = '',
    this.isSubstitution = false,
  });

  @override
  List<QuickAction> get actions => const [];

  @override
  String get payload => NotificationPayload.forLesson(date);

  @override
  String get title {
    final prefix = isSubstitution ? 'Замена · ' : '';
    return '$prefix$subject';
  }

  @override
  String get body {
    final parts = <String>[
      'Звонок в $bellTime — через $minutesBefore ${_minutesWord(minutesBefore)}',
      if (room.isNotEmpty) 'ауд. $room',
      if (teacher.isNotEmpty) teacher,
    ];
    return parts.join(' · ');
  }

  static String _minutesWord(int minutes) {
    final mod10 = minutes % 10;
    final mod100 = minutes % 100;
    if (mod10 == 1 && mod100 != 11) return 'минуту';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return 'минуты';
    }
    return 'минут';
  }
}

/// Напоминание о домашнем задании.
class HomeworkReminder implements PendingReminder {
  @override
  final DateTime when;

  /// id задания в базе — по нему открывается конкретная карточка при тапе.
  final int homeworkId;

  final String subject;
  final String description;

  /// Через сколько дней сдавать, считая от дня напоминания.
  final int daysLeft;

  /// Подпись приоритета — «Обязательно», «Желательно».
  final String priorityLabel;

  const HomeworkReminder({
    required this.when,
    required this.homeworkId,
    required this.subject,
    required this.description,
    required this.daysLeft,
    required this.priorityLabel,
  });

  @override
  List<QuickAction> get actions => const [];

  @override
  String get payload => NotificationPayload.forHomework(homeworkId);

  @override
  String get title => 'Домашка · $subject';

  @override
  String get body {
    final deadline = switch (daysLeft) {
      <= 0 => 'сдавать сегодня',
      1 => 'сдавать завтра',
      _ => 'сдавать через $daysLeft ${_daysWord(daysLeft)}',
    };
    return '$priorityLabel · $deadline\n$description';
  }

  static String _daysWord(int days) {
    final mod10 = days % 10;
    final mod100 = days % 100;
    if (mod10 == 1 && mod100 != 11) return 'день';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return 'дня';
    return 'дней';
  }
}

/// Напоминание отметить посещение, когда пары на сегодня закончились.
class AttendanceReminder implements PendingReminder {
  @override
  final DateTime when;

  /// День, отметки которого нужно закрыть.
  final DateTime date;

  /// Сколько пар осталось неотмеченными на момент планирования.
  final int unmarked;

  const AttendanceReminder({
    required this.when,
    required this.date,
    required this.unmarked,
  });

  @override
  String get payload => NotificationPayload.forAttendance(date);

  /// Обычный день — «был на всех», поэтому закрыть его можно одной кнопкой
  /// прямо из шторки, не открывая приложение. Исключение правят внутри.
  @override
  List<QuickAction> get actions => const [
        QuickAction(id: markAllPresentActionId, title: 'Был на всех'),
      ];

  @override
  String get title => 'Отметьте пропуски';

  @override
  String get body => 'Не забудьте отметить, если что-то пропустили сегодня: '
      '$unmarked ${_pairsWord(unmarked)} без отметки.';

  static String _pairsWord(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (mod10 == 1 && mod100 != 11) return 'пара';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return 'пары';
    return 'пар';
  }
}

/// Локальные уведомления. На Android системные напоминания переживают
/// перезагрузку, а в веб-версии работают до закрытия страницы.
class NotificationService {
  NotificationService(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;

  static const _channelId = 'lesson_reminders';
  static const _channelName = 'Напоминания о парах';
  static const _channelDescription =
      'Уведомление незадолго до звонка на пару';

  static const _alertChannelId = 'substitution_alerts';
  static const _alertChannelName = 'Новые замены';
  static const _alertChannelDescription =
      'Сообщение, когда на сайте появились новые замены';

  /// Границы пространства идентификаторов. Напоминания занимают 0..9999
  /// и полностью перепланируются, а сообщения о заменах живут выше —
  /// иначе перепланирование стирало бы их с экрана.
  static const _alertIdBase = 10000;

  /// Запоминаем сам Future, а не флаг: параллельные вызовы init()
  /// должны ждать одну и ту же инициализацию, а не запускать вторую.
  Future<void>? _initFuture;

  /// Тапы по уведомлению, пока процесс приложения жив (включая фон).
  /// Для запуска приложения тапом из полностью убитого состояния этот
  /// стрим не сработает — за это отвечает [consumeLaunchPayload].
  final _tapController = StreamController<String>.broadcast();
  Stream<String> get onNotificationTap => _tapController.stream;

  final _foregroundController =
      StreamController<ForegroundNotification>.broadcast();
  late final _foregroundQueue = ForegroundNotificationQueue(
    onDelivery: _foregroundController.add,
  );

  Stream<ForegroundNotification> get onForegroundNotification =>
      _foregroundController.stream;

  static NotificationService create() =>
      NotificationService(FlutterLocalNotificationsPlugin());

  Future<void> init() => _initFuture ??= _doInit();

  Future<void> _doInit() async {
    if (kIsWeb) return;

    tz_data.initializeTimeZones();

    // Плагин может не ответить (нет сервиса, урезанная прошивка).
    // Таймаут важнее точной зоны — иначе повиснет весь запуск.
    try {
      final info = await FlutterTimezone.getLocalTimezone()
          .timeout(const Duration(seconds: 5));
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      // Оставляем UTC: напоминания сместятся, но приложение запустится.
    }

    try {
      await _plugin
          .initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
            ),
            onDidReceiveNotificationResponse: (response) {
              final payload = response.payload;
              if (payload != null) _tapController.add(payload);
            },
            // Кнопки в шторке не открывают приложение, поэтому их нажатия
            // приходят сюда — в отдельный изолят, даже когда приложение
            // не запущено.
            onDidReceiveBackgroundNotificationResponse:
                handleBackgroundNotificationAction,
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Уведомления не заработают, но экран расписания должен открыться.
    }
  }

  /// Payload уведомления, которым приложение было запущено из полностью
  /// убитого состояния — есть только один раз, сразу после старта.
  Future<String?> consumeLaunchPayload() async {
    if (kIsWeb) return null;

    await init();
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details?.didNotificationLaunchApp ?? false) {
        return details?.notificationResponse?.payload;
      }
    } catch (_) {
      // Не критично: просто откроется главный экран как обычно.
    }
    return null;
  }

  /// Спрашивает разрешение на уведомления (Android 13+).
  /// Возвращает false, если пользователь отказал.
  Future<bool> requestPermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? false;
  }

  /// Разрешение на точное время срабатывания (Android 12+).
  Future<bool> requestExactAlarmPermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestExactAlarmsPermission() ?? false;
  }

  /// Перепланирует все напоминания: старые снимаются, новые ставятся.
  ///
  /// [exact] требует разрешения на точные будильники. Без него Android
  /// доставляет уведомление приблизительно — обычно с задержкой до
  /// нескольких минут.
  Future<int> reschedule(
    List<PendingReminder> reminders, {
    bool exact = false,
  }) async {
    if (kIsWeb) {
      _foregroundQueue.clear();
      var scheduled = 0;
      for (final reminder in reminders) {
        final queued = _foregroundQueue.schedule(
          id: scheduled,
          when: reminder.when,
          notification: ForegroundNotification(
            title: reminder.title,
            body: reminder.body,
            payload: reminder.payload,
          ),
        );
        if (queued) scheduled++;
      }
      return scheduled;
    }

    await init();
    await cancelReminders();

    final now = DateTime.now();
    var scheduled = 0;

    for (final reminder in reminders) {
      if (!reminder.when.isAfter(now)) continue;

      await _plugin.zonedSchedule(
        id: scheduled,
        title: reminder.title,
        body: reminder.body,
        payload: reminder.payload,
        scheduledDate: tz.TZDateTime.from(reminder.when, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.reminder,
            // Текст задания бывает длинным — даём развернуть уведомление.
            styleInformation: BigTextStyleInformation(
              reminder.body,
              contentTitle: reminder.title,
            ),
            actions: [
              for (final action in reminder.actions)
                AndroidNotificationAction(
                  action.id,
                  action.title,
                  // Приложение не открываем: нажатие уходит в фоновый
                  // изолят, а уведомление само пропадает из шторки.
                  showsUserInterface: false,
                  cancelNotification: true,
                ),
            ],
          ),
        ),
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
      scheduled++;
    }

    return scheduled;
  }

  Future<void> cancelAll() async {
    if (kIsWeb) {
      _foregroundQueue.clear();
      return;
    }
    await _plugin.cancelAll();
  }

  /// Снимает только напоминания, не трогая сообщения о новых заменах.
  Future<void> cancelReminders() async {
    if (kIsWeb) {
      _foregroundQueue.clear();
      return;
    }

    for (final request in await _plugin.pendingNotificationRequests()) {
      if (request.id < _alertIdBase) {
        await _plugin.cancel(id: request.id);
      }
    }
  }

  /// Показывает сообщение о том, что появились новые замены.
  ///
  /// [slot] разводит сообщения о разных днях: с одним id уведомление о
  /// заменах на завтра стирало бы с экрана ещё не прочитанное о сегодня.
  Future<void> showSubstitutionAlert({
    required String title,
    required String body,
    String? payload,
    int slot = 0,
  }) async {
    if (kIsWeb) {
      _foregroundController.add(ForegroundNotification(
        title: title,
        body: body,
        payload: payload,
      ));
      return;
    }

    await init();
    await _plugin.show(
      id: _alertIdBase + 1 + slot.clamp(0, 999),
      title: title,
      body: body,
      payload: payload,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _alertChannelId,
          _alertChannelName,
          channelDescription: _alertChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(body, contentTitle: title),
        ),
      ),
    );
  }

  Future<List<PendingNotificationRequest>> pending() async {
    if (kIsWeb) {
      return [
        for (final entry in _foregroundQueue.pending.entries)
          PendingNotificationRequest(
            entry.key,
            entry.value.title,
            entry.value.body,
            entry.value.payload,
          ),
      ];
    }
    return _plugin.pendingNotificationRequests();
  }
}
