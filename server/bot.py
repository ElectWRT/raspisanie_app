"""Private Telegram admin console. Only this process needs BOT_TOKEN."""

import json
import logging
import os
import re
import sqlite3
import time
from http.client import HTTPException
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from access import AccessStore, ROLES


class TelegramError(Exception):
    def __init__(self, retry_after=5):
        self.retry_after = retry_after


def telegram_client(token):
    def send(method, **params):
        request = Request(f"https://api.telegram.org/bot{token}/{method}",
                          data=json.dumps(params).encode(),
                          headers={"Content-Type": "application/json"})
        try:
            with urlopen(request, timeout=20) as response:
                data = json.load(response)
        except HTTPError as error:
            with error:
                try:
                    data = json.load(error)
                except ValueError:
                    raise TelegramError() from None
        if not data.get("ok"):
            raise TelegramError(data.get("parameters", {}).get("retry_after", 5))
        return data["result"]
    return send


class AdminBot:
    def __init__(self, store, admin, send):
        if admin <= 0:
            raise ValueError("ADMIN_ID должен быть ID личного аккаунта")
        self.store = store
        self.admin = admin
        self.send = send

    def message(self, text, **kwargs):
        self.send("sendMessage", chat_id=self.admin, text=text, **kwargs)

    def card(self, row):
        number = row["id"]
        self.message(
            f"🔔 Запрос верификации № {number}\n"
            f"Группа: {row['group']}\nРоль: {ROLES[row['role']]}\n\n"
            "Перед одобрением сверьте номер с заявителем.",
            reply_markup={"inline_keyboard": [[
                {"text": "✅ Одобрить", "callback_data": "approve:" + number},
                {"text": "Отклонить", "callback_data": "reject:" + number},
            ]]},
        )
        self.store.notified(number)

    def notify(self):
        for row in self.store.entries("pending", unsent=True, limit=1):
            self.card(row)

    def handle(self, update):
        callback = update.get("callback_query")
        message = callback.get("message", {}) if callback else update.get("message", {})
        sender = (callback or message).get("from", {}).get("id")
        chat = message.get("chat", {})
        if sender != self.admin or chat.get("type") != "private" or chat.get("id") != self.admin:
            return
        if callback:
            self.callback(callback, message)
            return
        args = message.get("text", "").strip().split()
        if not args:
            return
        cmd = args[0].split("@")[0]
        if cmd == "/stats":
            self.message(self.store.stats())
        elif cmd == "/pending":
            rows = self.store.entries("pending", limit=3)
            if not rows:
                self.message("Нет заявок на рассмотрении.")
            for row in rows:
                self.card(row)
        elif cmd == "/active":
            page = int(args[1]) if len(args) == 2 and re.fullmatch(r"[1-9]\d{0,4}", args[1]) else 1
            rows = self.store.entries("approved", page=page - 1)
            lines = [f"{r['id']} · {r['group']} · {ROLES[r['role']]}" for r in rows]
            if len(rows) == 10:
                lines.append(f"Далее /active {page + 1}")
            self.message("\n".join(lines) or "На этой странице нет активных доступов.")
        elif cmd == "/revoke" and len(args) == 2:
            changed = self.store.decide(args[1].upper(), "revoke")
            self.message("Доступ отозван." if changed else "Активная заявка не найдена.")
        else:
            self.message("Управление расписанием\n/stats — статистика\n"
                         "/pending — первые три заявки\n/active — действующие доступы\n"
                         "/revoke НОМЕР — отозвать доступ или снять заявку")

    def callback(self, query, message):
        match = re.fullmatch(r"(approve|reject):([0-9A-F]{10})", query.get("data", ""))
        if not match:
            self.send("answerCallbackQuery", callback_query_id=query["id"], text="Неверная кнопка")
            return
        action, number = match.groups()
        changed = self.store.decide(number, action)
        result = "Одобрено" if action == "approve" else "Отклонено"
        if not changed:
            result = "Заявка уже закрыта или истекла"
        try:
            self.send("answerCallbackQuery", callback_query_id=query["id"], text=result)
        finally:
            if changed:
                summary = message.get("text", "").split("\n\n")[0] or f"Заявка № {number}"
                self.send("editMessageText", chat_id=self.admin, message_id=message["message_id"],
                          text=f"{summary}\n\n{result}")

    def run(self):
        offset = 0
        while True:
            try:
                updates = self.send("getUpdates", offset=offset, timeout=4,
                                    allowed_updates=["message", "callback_query"])
                for update in updates:
                    try:
                        self.handle(update)
                    except (OSError, HTTPException, TelegramError, ValueError):
                        # A stale callback must not block processing the next one.
                        logging.warning("Не удалось отправить ответ. Проверьте /pending или /active.")
                    offset = update["update_id"] + 1
                self.notify()
            except (OSError, HTTPException, TelegramError, ValueError, sqlite3.Error) as error:
                # The request URL contains the bot token. Never print the exception.
                logging.warning("Ошибка связи или очереди (%s). Повторяю.", type(error).__name__)
                time.sleep(max(2, getattr(error, "retry_after", 5)))


if __name__ == "__main__":
    AdminBot(AccessStore.from_env(), int(os.environ["ADMIN_ID"]),
             telegram_client(os.environ["BOT_TOKEN"])).run()
