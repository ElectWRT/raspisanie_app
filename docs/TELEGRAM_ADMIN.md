# Telegram Mini App с ручной верификацией

Студенты открывают приложение через публичного бота. Второй бот присылает заявки администратору в личный чат. Бот и API работают на одном сервере и используют общую SQLite-базу. Студентам достаточно [короткой инструкции](TELEGRAM_GUIDE.md).

Верификация ограничивает загрузку файлов группы. Открыть сайт и подать заявку может любой посетитель. Приложение не подтверждает личность через Telegram. Для ручной проверки сверьте номер с человеком, чьи права на доступ вы можете проверить.

## Начало работы

Понадобятся домен с HTTPS, Ubuntu или Debian с Python 3.10+, два бота и числовой Telegram ID администратора. Для установки готового архива Flutter не нужен. В новом каталоге сервера выполните команды ниже.

```bash
sudo apt update
sudo apt install --yes ca-certificates curl unzip
mkdir -p "$HOME/raspisanie-telegram-v0.1.0-alpha.1"
cd "$HOME/raspisanie-telegram-v0.1.0-alpha.1"
release=https://github.com/ElectWRT/raspisanie_app/releases/download/telegram-v0.1.0-alpha.1
curl -fLO "$release/raspisanie-telegram-admin.zip"
curl -fLO "$release/raspisanie-telegram-admin.zip.sha256"
sha256sum -c raspisanie-telegram-admin.zip.sha256 && unzip raspisanie-telegram-admin.zip
```

При ошибке контрольной суммы остановитесь и скачайте файлы заново. После распаковки переходите к установке веб-сборки. В конце подключите публичного бота по разделу 4 [руководства по деплою](TELEGRAM_DEPLOY.md) и проверьте подачу заявки.

## Сборка из исходников

В готовом архиве уже есть каталог `build/web` с включённой верификацией. При сборке из исходников выполните команду в корне проекта.

```bash
VERIFY_BOT=true bash tool/build_telegram_web.sh
```

## Установка веб-сборки

Для первой установки настройте домен и установите Caddy по разделу 2 [руководства по деплою](TELEGRAM_DEPLOY.md). Из корня архива или репозитория на сервере скопируйте только веб-сборку в каталог сайта.

```bash
sudo apt install --yes rsync
sudo install -d -o root -g root -m 0755 /srv/raspisanie
sudo rsync -a --chown=root:root --chmod=D755,F644 build/web/ /srv/raspisanie/
```

Для сайта используйте блок Caddy из раздела 3 руководства. Добавьте в него маршрут API из раздела «Caddy и проверка API» ниже. Каталоги `server` и `docs` публиковать не нужно.

## Требования и файлы на сервере

Подойдут Ubuntu или Debian с Python 3.10 или новее. Установите системные пакеты:

```bash
sudo apt update
sudo apt install --yes python3 gunicorn
python3 --version
```

Создайте непривилегированного системного пользователя и каталоги для кода, данных и расписаний. Команды ниже выполняются на сервере из корня распакованного архива или репозитория. При обновлении пропустите создание пользователя и конфигурационных файлов.

```bash
sudo useradd --system --user-group --home /var/lib/raspisanie-admin --shell /usr/sbin/nologin raspisanie
sudo install -d -o root -g root -m 0755 /opt/raspisanie-admin
sudo install -d -o raspisanie -g raspisanie -m 0750 /var/lib/raspisanie-admin
sudo install -d -o root -g root -m 0755 /srv/raspisanie-groups
sudo install -o root -g root -m 0644 server/access.py server/api.py server/bot.py /opt/raspisanie-admin/
```

Каталог `/opt/raspisanie-admin` должен содержать скопированные Python-файлы сервера. Оба процесса работают с `WorkingDirectory=/opt/raspisanie-admin`. SQLite-файл будет создан по пути `/var/lib/raspisanie-admin/access.db`; не размещайте базу в каталоге сайта. Каталог `/srv/raspisanie-groups` находится вне опубликованной статики. Для группы можно положить туда необязательный файл `<группа>.md` с одним расписанием; он доступен через функцию импорта только после одобрения доступа.

Для первой проверки можно установить пример. [Файл Markdown](SCHEDULE_FORMAT.md) в UTF-8 до 1 МиБ должен содержать расписание только одной группы. Сервис выбирает файл по одобренной группе. Проверьте его содержимое перед публикацией. Не запускайте пример поверх существующего расписания.

```bash
sudo tee /srv/raspisanie-groups/ИТ-101.md >/dev/null <<'EOF'
# ИТ-101
## Понедельник
1. Базы данных | | 318
EOF
```

Создайте общий конфигурационный файл при первой установке.

```bash
sudo install -o root -g root -m 0600 /dev/null /etc/raspisanie-admin.env
sudoedit /etc/raspisanie-admin.env
```

Укажите в нём:

```dotenv
DB_PATH=/var/lib/raspisanie-admin/access.db
GROUPS_ALLOWLIST=ИТ-101,ИТ-102
SCHEDULE_DIR=/srv/raspisanie-groups
```

`GROUPS_ALLOWLIST` — список разрешённых групп через запятую. Подстройте его под группы учебного заведения. Путь `SCHEDULE_DIR` можно оставить пустым, если сервер не будет выдавать файлы расписаний.

Создайте отдельный файл секретов только для бота. Получите токен отдельного бота у [@BotFather](https://t.me/BotFather); не используйте токен публичного бота Mini App.

```bash
sudo install -o root -g root -m 0600 /dev/null /etc/raspisanie-admin-bot.env
sudoedit /etc/raspisanie-admin-bot.env
```

Внесите токен и положительный числовой Telegram ID администратора:

```dotenv
BOT_TOKEN=токен_от_BotFather
ADMIN_ID=123456789
```

Не добавляйте эти секреты в веб-сборку, репозиторий или общий env-файл. Права `0600` и владелец `root` не позволяют обычным пользователям сервера читать конфигурацию. Значения из env-файла передаёт процессу systemd; API-службе секреты бота не нужны.

## Службы systemd

Создайте `/etc/systemd/system/raspisanie-admin-api.service`:

```ini
[Unit]
Description=Расписание verification API
After=network.target

[Service]
Type=simple
User=raspisanie
Group=raspisanie
WorkingDirectory=/opt/raspisanie-admin
EnvironmentFile=/etc/raspisanie-admin.env
ExecStart=/usr/bin/gunicorn --bind 127.0.0.1:8090 --workers 1 --threads 4 api:application
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

Создайте `/etc/systemd/system/raspisanie-admin-bot.service`:

```ini
[Unit]
Description=Расписание verification admin bot
After=network.target

[Service]
Type=simple
User=raspisanie
Group=raspisanie
WorkingDirectory=/opt/raspisanie-admin
EnvironmentFile=/etc/raspisanie-admin.env
EnvironmentFile=/etc/raspisanie-admin-bot.env
ExecStart=/usr/bin/python3 bot.py
Restart=on-failure
RestartSec=3
NoNewPrivileges=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

Запустите обе службы и проверьте состояние:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now raspisanie-admin-api raspisanie-admin-bot
sudo systemctl status raspisanie-admin-api raspisanie-admin-bot --no-pager
```

Если служба не запускается, смотрите журнал соответствующей службы: `sudo journalctl -u raspisanie-admin-bot -n 100 --no-pager` или `sudo journalctl -u raspisanie-admin-api -n 100 --no-pager`. После изменения кода или общего списка групп перезапустите обе службы вместе командой `sudo systemctl restart raspisanie-admin-api raspisanie-admin-bot`. Удаление группы отзывает доступ и закрывает заявки её участников.

## Caddy и проверка API

Внутри блока сайта Caddy добавьте проксирование пути API. Путь сохраняется при передаче локальному Gunicorn; порт `8090` не нужно открывать во внешнем firewall.

```caddyfile
handle /api/verification/* {
    reverse_proxy 127.0.0.1:8090
}
```

Проверьте конфигурацию и перечитайте Caddy:

```bash
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
curl -fsS -X POST 'https://mini.example.com/api/verification/status' \
  -H 'Content-Type: application/json' \
  -d '{}'
```

Запрос `POST /api/verification/status` с пустым объектом `{}` возвращает список `groups`. Замените `mini.example.com` на домен Mini App.

## Администрирование бота

Бот работает без webhook и получает обновления через исходящее соединение. После создания через BotFather администратор должен открыть с ним личный чат и отправить `/start`. Держите бота закрытым для посторонних и не публикуйте его username как пользовательский канал подачи заявок.

Команды администратора:

- `/stats` — открытия за сегодня, 7 и 30 календарных дней по UTC, выданные доступы, заявки, решения и загрузки расписаний. Счётчик открытий отражает запросы клиента, включая перезагрузки. Уникальность посетителей не проверяется.
- `/pending` — первые три ожидающие заявки с кнопками принятия решения. Повторите после обработки.
- `/revoke НОМЕР` — отозвать одобрение или заявку по номеру.
- `/active` — действующие доступы по десять на страницу. Следующую страницу открывает `/active 2`.

## Поток подтверждения и данные

1. Студент открывает «Настройки → Верификация», выбирает группу и нажимает «Запросить верификацию». Заявку может подать любой посетитель сайта. Номер заявки служит для сверки.
2. Бот отправляет в личный чат администратора номер, группу и роль. Сверьте номер лично с заявителем и нажмите «Одобрить» или «Отклонить». Повторное нажатие не меняет решение.
3. Открытый экран проверяет решение каждые 7 секунд. После одобрения «Получить расписание группы» открывает предпросмотр. Сохранение заменит локальные пары групп из файла и указанные в нём звонки.
4. Студент может нажать «Я староста» только для своей группы. Отклонение сохраняет доступ студента. При одобрении новый номер заменяет старый. Пока обе роли могут получать расписание, право на публикацию в чате сюда не входит.
5. Для проверки отзыва выполните `/revoke НОМЕР` и обновите статус в Mini App. Локально импортированное расписание останется на устройстве.

Заявка действует 24 часа, доступ — 180 дней. Закрытые записи хранятся ещё 7 дней, дневные счётчики — 30 дней. В базе лежит SHA-256 случайного ключа. Сам ключ сохраняется в хранилище браузера вне резервной копии и даёт доступ любому, кто им владеет. Если пользователи делят один профиль браузера, доступ тоже общий. После очистки данных или смены устройства нужна новая заявка. Отправка ограничена четырьмя заявками в час на ключ и тридцатью за десять минут на группу.

Административные команды выполняются только для `ADMIN_ID` в личном чате бота. Если сообщение не пришло, проверьте `/pending`, токен, ID и отсутствие webhook. Запускайте только один экземпляр бота. [Документация Telegram Bot API](https://core.telegram.org/bots/api#getupdates)

Заявка не передаёт боту имена и Telegram ID заявителей, Telegram `initData`, номера телефонов или домашние задания. Однако журнал учёта заявок, технические журналы сервера и личные данные администратора могут содержать персональные данные или сведения, позволяющие идентифицировать человека. Ограничьте доступ к серверу и журналам, установите подходящий срок хранения и опишите эту обработку в документах учебного заведения. Наличие локального хранения или отсутствие части идентификаторов не означает освобождения от требований законодательства о персональных данных.

## Проверка и обслуживание

Из корня распакованного архива запустите тесты на временной базе. Настоящие токены и соединение с Telegram им не нужны.

```bash
python3 -B -m unittest discover -s server -v
```

| Симптом | Что проверить |
|---|---|
| В настройках нет пункта «Верификация» | Убедитесь, что опубликована сборка с `VERIFY_BOT=true`, и заново откройте Mini App. |
| API возвращает HTML или 404 | Проверьте маршрут Caddy и сохранение префикса `/api/verification/`. |
| API возвращает 502 | Проверьте службу `raspisanie-admin-api`, путь к Gunicorn и права записи на каталог базы. |
| Бот молчит | Проверьте `/start` из личного аккаунта администратора, `ADMIN_ID`, доступ к Telegram и журнал службы бота. Не публикуйте токен и полные журналы. |
| Заявка одобрена, файл не найден | Проверьте `SCHEDULE_DIR`, регистр имени файла, пробелы, расширение `.md` и права чтения пользователя `raspisanie`. |

**Обновление.** Сохраните предыдущий архив, настройки Caddy и оба env-файла в закрытом каталоге. Для согласованной копии SQLite остановите обе службы на время копирования.

```bash
sudo install -d -m 0700 /var/backups/raspisanie
sudo systemctl stop raspisanie-admin-bot raspisanie-admin-api
sudo install -m 0600 /var/lib/raspisanie-admin/access.db "/var/backups/raspisanie/access-$(date +%Y%m%d-%H%M%S).db"
sudo systemctl start raspisanie-admin-api raspisanie-admin-bot
```

Проверьте копию, распакуйте новый архив в отдельный каталог, повторите копирование веб-сборки и трёх файлов Python. Сохраните существующие env-файлы, расписания и рабочую базу. Перезапустите обе службы и проверьте `/stats`, список групп и тестовую заявку. Ограничьте сроки хранения резервных копий. Очистка рабочей базы на копии не распространяется.
