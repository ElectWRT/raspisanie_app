import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../schedule/presentation/bloc/schedule_cubit.dart';
import '../schedule/presentation/pages/import_schedule_page.dart';

const verificationEnabled = kIsWeb && bool.fromEnvironment('VERIFY_BOT');

final _api = Dio(BaseOptions(
  baseUrl: '/api/verification/',
  connectTimeout: const Duration(seconds: 8),
  receiveTimeout: const Duration(seconds: 10),
  contentType: Headers.jsonContentType,
));

Future<void> countOpening() async {
  try {
    await _api.post('open', data: const <String, String>{});
  } on DioException {
    // Открытие локального расписания не зависит от работы сервера.
  }
}

class VerificationPage extends StatefulWidget {
  const VerificationPage({super.key});

  @override
  State<VerificationPage> createState() => _VerificationPageState();
}

class _VerificationPageState extends State<VerificationPage> {
  static const _key = 'verification_device_key_v1';
  Map<String, dynamic>? _status;
  String? _group;
  String? _error;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load('status');
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<String?> _deviceKey(bool create) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved != null || !create) return saved;
    final random = Random.secure();
    final key = List.generate(
            32, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
    if (!await prefs.setString(_key, key)) {
      throw StateError('Хранилище недоступно');
    }
    return key;
  }

  Future<void> _load(String action, {String? role}) async {
    if (_busy) return;
    _timer?.cancel();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await _deviceKey(action == 'request');
      final response = await _api.post<Map<String, dynamic>>(
        action,
        data:
            role == null ? <String, String>{} : {'group': _group, 'role': role},
        options: Options(headers: {
          if (token != null) 'Authorization': 'Bearer $token',
        }),
      );
      if (!mounted) return;
      final data = response.data!;
      if (action == 'schedule') {
        final cubit = context.read<ScheduleCubit>();
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              ImportSchedulePage(initialMarkdown: data['markdown'] as String),
        ));
        await cubit.reload();
        return;
      }
      final groups = List<String>.from(data['groups'] as List);
      final preferred = _group ?? context.read<ScheduleCubit>().state.group;
      _group = data['active']?['group'] ??
          data['latest']?['group'] ??
          (groups.contains(preferred) ? preferred : groups.first);
      _status = data;
    } on DioException catch (error) {
      _error = switch (error.response?.statusCode) {
        429 => 'Слишком много заявок. Попробуйте позже.',
        403 || 409 => 'Права изменились. Обновите статус.',
        404 when action == 'schedule' =>
          'Расписание группы ещё не опубликовано.',
        _ => 'Сервер верификации недоступен. Попробуйте обновить статус.',
      };
    } catch (_) {
      _error = 'Не удалось прочитать ответ или сохранить ключ на устройстве.';
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (_status?['latest']?['state'] == 'pending' && _error == null) {
          _timer = Timer(const Duration(seconds: 7), () => _load('status'));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _status;
    final active = data?['active'];
    final latest = data?['latest'];
    final pending = latest?['state'] == 'pending';
    final leader = active?['role'] == 'leader';
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Верификация'),
        actions: [
          IconButton(
            tooltip: 'Обновить статус',
            onPressed: _busy ? null : () => _load('status'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_busy && data == null) const LinearProgressIndicator(),
          if (data != null) ...[
            if (active != null) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.verified, color: theme.colorScheme.primary),
                title: Text(leader ? 'Староста' : 'Студент'),
                subtitle: Text("${active['group']} · № ${active['id']}"),
              ),
              FilledButton.icon(
                onPressed: _busy ? null : () => _load('schedule'),
                icon: const Icon(Icons.calendar_month),
                label: const Text('Получить расписание группы'),
              ),
              const SizedBox(height: 20),
            ],
            if (pending) ...[
              Text("Заявка № ${latest['id']}",
                  style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                  "${latest['group']} · ${latest['role'] == 'leader' ? 'Староста' : 'Студент'}"),
              const SizedBox(height: 8),
              const Text(
                  'Покажите этот номер администратору. После одобрения статус обновится автоматически. Заявка действует сутки.'),
            ] else ...[
              if (latest?['state'] == 'rejected')
                const Text('Заявка отклонена.'),
              if (latest?['state'] == 'revoked') const Text('Доступ отозван.'),
              if (latest?['state'] == 'expired')
                const Text('Срок действия истёк.'),
              if (active == null)
                DropdownButtonFormField<String>(
                  initialValue: _group,
                  decoration:
                      const InputDecoration(labelText: 'Учебная группа'),
                  items: [
                    for (final group in data['groups'] as List)
                      DropdownMenuItem(
                          value: group as String, child: Text(group)),
                  ],
                  onChanged:
                      _busy ? null : (value) => setState(() => _group = value),
                ),
              if (!leader) ...[
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: _busy
                      ? null
                      : () => _load('request',
                          role: active == null ? 'student' : 'leader'),
                  child: Text(
                      active == null ? 'Запросить верификацию' : 'Я староста'),
                ),
              ],
            ],
            const SizedBox(height: 20),
            const Text(
                'Администратор увидит номер заявки, группу и роль. Доступ сохранится только в этом браузере. После очистки данных потребуется новая заявка.'),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            TextButton(
              onPressed: _busy ? null : () => _load('status'),
              child: const Text('Обновить статус'),
            ),
          ],
        ],
      ),
    );
  }
}
