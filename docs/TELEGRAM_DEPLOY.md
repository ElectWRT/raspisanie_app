# Деплой Telegram Mini App на Ubuntu и Debian

Веб-сборку «Расписания» можно опубликовать через Caddy и подключить к Telegram-боту. Caddy отдаёт файлы приложения по HTTPS. Расписание, задания, посещаемость и настройки сохраняются в браузере пользователя.

**Выберите вариант установки.** Команды ниже собирают локальную версию без заявок. Если нужны ручное подтверждение доступа и статистика, начните с [инструкции для администратора](TELEGRAM_ADMIN.md). В готовом ZIP уже есть веб-сборка с верификацией. Повторять раздел 1 для неё не нужно.

## Что потребуется

- отдельная ветка `feature/telegram-mini-app` и исходники приложения;
- Flutter SDK (сборка проверяется на Flutter 3.41.7), Bash, curl, rsync и утилита sha256sum или shasum;
- публичное доменное имя, у которого DNS-записи `A` и/или `AAAA` ведут на сервер;
- Ubuntu Server или Debian с доступом по SSH и правами `sudo`;
- доступ к @BotFather для настройки бота.

Не размещайте в клиентском приложении токены бота, пароли и другие секреты. Flutter Web — публичная загрузка файлов; всё, что включено в bundle, доступно пользователю.

## 1. Собрать Flutter Web

Если сборка выполняется на чистом Ubuntu или Debian, установите Flutter.
Достаточно веб-инструментов SDK.

```bash
sudo apt update
sudo apt install --yes ca-certificates curl git unzip xz-utils zip libglu1-mesa rsync
git clone --branch 3.41.7 --depth 1 https://github.com/flutter/flutter.git "$HOME/flutter-3.41.7"
export PATH="$HOME/flutter-3.41.7/bin:$PATH"
flutter --version
flutter precache --web
```

Клонируйте ветку и запустите сборку.

```bash
git clone --branch feature/telegram-mini-app https://github.com/ElectWRT/raspisanie_app.git raspisanie-telegram
cd raspisanie-telegram
bash tool/build_telegram_web.sh
```

Скрипт создаёт каталог `build/web` с файлами Flutter, SQLite `sqlite3.wasm` и обработчиком базы `drift_worker.js`. Для запуска нужна вся папка. Если приложение сообщает, что не может открыть базу, проверьте доступность этих двух файлов и тип ответа `application/wasm` для SQLite во вкладке Network браузера.

## 2. Установить Caddy на сервер

Подключитесь к серверу и выполните официальную установку пакета Caddy:

```bash
sudo apt update
sudo apt install --yes debian-keyring debian-archive-keyring apt-transport-https curl gnupg rsync
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | sudo gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | sudo tee /etc/apt/sources.list.d/caddy-stable.list
sudo chmod o+r /usr/share/keyrings/caddy-stable-archive-keyring.gpg
sudo chmod o+r /etc/apt/sources.list.d/caddy-stable.list
sudo apt update
sudo apt install --yes caddy
```

Пакет устанавливает Caddy как systemd-службу. Официальная инструкция: <https://caddyserver.com/docs/install>.

Разрешите входящие TCP-подключения на 80 и 443 в firewall сервера и в сетевых правилах облачного провайдера. Если включаете UFW, сначала убедитесь, что SSH разрешён, чтобы сохранить доступ:

```bash
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw status
```

Выполняйте `sudo ufw enable` только если решили включить UFW и проверили правила SSH. Если SSH работает на нестандартном порту, разрешите именно его до включения firewall. Документация Ubuntu: <https://ubuntu.com/server/docs/how-to/security/firewalls/>.

## 3. Разместить файлы и настроить сайт

На машине сборки подставьте имя пользователя и адрес сервера. Выполните команды из каталога проекта.

```bash
ssh DEPLOY_USER@SERVER 'install -d -m 0700 "$HOME/raspisanie-web-upload"'
rsync -av --delete build/web/ DEPLOY_USER@SERVER:raspisanie-web-upload/
```

`--delete` удаляет файлы прошлой сборки из `raspisanie-web-upload`. Указывайте выделенный каталог.

Дальнейшие команды выполните на сервере под тем же пользователем.

Caddy должен читать каталог сайта. Размещайте его под `/srv` или `/var/www`, а не в домашнем каталоге пользователя: у системной службы часто нет права прохода через `/home`.

```bash
sudo install -d -o root -g root -m 0755 /srv/raspisanie
sudo rsync -a --delay-updates --delete "$HOME/raspisanie-web-upload/" /srv/raspisanie/
sudo chown -R root:root /srv/raspisanie
sudo find /srv/raspisanie -type d -exec chmod 755 {} +
sudo find /srv/raspisanie -type f -exec chmod 644 {} +
```

Замените `mini.example.com` на свой домен. Чтобы не затереть существующие сайты, сохраните текущий Caddyfile, затем откройте его редактором и добавьте отдельный сайт-блок с новым hostname. Не удаляйте существующие блоки. Если основной Caddyfile уже использует `import` для отдельных файлов, можно добавить блок в подключаемый им файл.

```bash
sudo cp -a /etc/caddy/Caddyfile "/etc/caddy/Caddyfile.backup-$(date +%Y%m%d-%H%M%S)"
sudoedit /etc/caddy/Caddyfile
```

Добавьте в файл:

```caddyfile
mini.example.com {
    root * /srv/raspisanie
    encode zstd gzip
    header /index.html Cache-Control "no-cache"
    header / Cache-Control "no-cache"
    header /flutter_bootstrap.js Cache-Control "no-cache"
    file_server
}
```

Проверьте конфигурацию и перечитайте её службой:

```bash
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
sudo systemctl status caddy --no-pager
curl -I https://mini.example.com/
```

Caddy автоматически запросит и будет обновлять публичный TLS-сертификат и перенаправлять HTTP на HTTPS. Для этого DNS домена должен указывать на сервер, а порты 80 и 443 должны быть доступны извне. Проверьте и запись `AAAA`: если IPv6 объявлен, но сервер по нему недоступен, часть клиентов может не открыть сайт. Официально: <https://caddyserver.com/docs/automatic-https>.

По умолчанию Flutter Web использует URL с `#` для маршрута, и достаточно `file_server`. Если приложение настроено на URL-маршруты без `#`, настройте SPA fallback и убедитесь, что отсутствующие файлы `.wasm`, worker и `assets/` возвращают 404, а не HTML `index.html`. Иначе браузер покажет ошибку MIME или загрузки ресурсов. Не включайте directory browsing.

## 4. Настроить запуск в Telegram

1. Создайте бота или выберите существующего через [@BotFather](https://t.me/BotFather).
2. Откройте настройки бота: `/mybots` → выберите бота → **Bot Settings** → **Configure Mini App** (название пунктов интерфейса Telegram может меняться).
3. Включите Main Mini App и укажите публичный HTTPS URL, например `https://mini.example.com/`. URL должен открываться без авторизации и отдавать приложение со всеми его web-файлами.
4. В профиле бота появится кнопка запуска. Если нужна отдельная кнопка меню в чате с ботом, настройте Menu Button в BotFather (`/setmenubutton` или **Bot Settings → Menu Button**) и укажите HTTPS URL.
5. Проверьте запуск в Telegram Android, iOS и Desktop, если эти платформы входят в целевую аудиторию.

Официальные варианты запуска и настройки: <https://core.telegram.org/bots/webapps>. Для Main Mini App прямые ссылки имеют вид:

```text
https://t.me/<botusername>?startapp
https://t.me/<botusername>?startapp=<parameter>
```

В `<botusername>` подставьте username бота без `@`. Параметр `startapp` необязателен; Telegram передаст его приложению как start parameter. Не используйте ссылку с параметром как механизм авторизации или хранения пользовательских данных.

Подтверждение доступа к импорту расписаний можно развернуть отдельно и по желанию. Инструкция по серверной части, администрированию и ограничениям данных находится в [руководстве по боту подтверждения](TELEGRAM_ADMIN.md).

## 5. Проверить опубликованную сборку

С сервера или локальной машины проверьте TLS, заголовок и загрузку основных файлов:

```bash
curl -I https://mini.example.com/
curl -fsS https://mini.example.com/ | head
curl -I https://mini.example.com/sqlite3.wasm
curl -I https://mini.example.com/drift_worker.js
```

`sqlite3.wasm` должен отдаваться с типом `application/wasm`. В браузере откройте Mini App и проверьте Console и Network на ошибки загрузки. Импортируйте [демонстрационное расписание](../samples/demo_schedule.md) и перезапустите приложение в том же Telegram-клиенте. Проверьте, что группа осталась доступна, и попробуйте экспорт и восстановление резервной копии.

При обновлении повторите сборку и синхронизацию в выделенный каталог. Клиент может держать предыдущие ресурсы в кеше или уже иметь открытую старую вкладку; после выкладки проверьте запуск в новой вкладке и принудительно обновите сайт при необходимости.

## Источники замен и CORS

Пользователь указывает страницу замен или прямую ссылку на DOCX в настройках. Браузер обращается к источнику напрямую. Сайт и конечный адрес файла должны работать по HTTPS и разрешать запросы с домена Mini App через CORS. Если сайт блокирует запрос, можно загрузить DOCX вручную в разделе «Источник замен».

Если у учебного заведения есть свой сервер Mini App, администратор может публиковать общедоступный DOCX на том же домене. Для этого сохраните документы в отдельный каталог, например `/srv/raspisanie-documents`, и добавьте этот фрагмент внутрь блока сайта в Caddyfile.

```caddyfile
handle_path /documents/* {
    root * /srv/raspisanie-documents
    file_server
}
```

После проверки конфигурации и перезагрузки Caddy введите в приложении прямую ссылку `https://mini.example.com/documents/replacements.docx`. Этот способ подходит для документов, которые учебное заведение публикует для всех. Данные из пользовательских резервных копий оставляйте на устройстве.

## Данные и границы деплоя

Локальная база относится к домену и профилю браузера или Telegram на конкретном устройстве. После очистки данных сайта или смены домена восстановите её из резервной копии JSON. Так же можно перенести расписание с Android или на другое устройство.

Для загрузки веб-версии нужна сеть. Уже открытое приложение читает сохранённое расписание с устройства. Напоминания показываются внутри открытой Mini App, а проверка замен выполняется при открытии или вручную. Для системных уведомлений и фоновой проверки с закрытым приложением используйте Android-версию.

## Официальные ссылки

- Telegram Mini Apps: <https://core.telegram.org/bots/webapps>
- Установка Caddy на Debian/Ubuntu: <https://caddyserver.com/docs/install>
- Caddy Automatic HTTPS: <https://caddyserver.com/docs/automatic-https>
- Caddy static file server: <https://caddyserver.com/docs/caddyfile/directives/file_server>
- Flutter: сборка и выпуск Web-приложения: <https://docs.flutter.dev/deployment/web>
- Flutter: установка SDK вручную: <https://docs.flutter.dev/install/manual>
- Ubuntu UFW: <https://ubuntu.com/server/docs/how-to/security/firewalls/>
