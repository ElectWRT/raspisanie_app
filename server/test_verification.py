import io
import json
import secrets
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from unittest.mock import patch

from access import AccessStore
from api import make_app
from bot import AdminBot


class VerificationTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.path = self.root / "access.db"
        self.store = AccessStore(self.path, ["ИТ-101", "ИТ-102"])
        self.app = make_app(self.store, self.root)
        self.token = secrets.token_hex(32)
        self.sent = []
        self.bot = AdminBot(self.store, 123, self.send)

    def send(self, method, **payload):
        self.sent.append((method, payload))
        return True

    def post(self, endpoint, data=None, token=None):
        body = json.dumps(data or {}).encode()
        response = []
        environ = {
            "REQUEST_METHOD": "POST", "PATH_INFO": "/api/verification/" + endpoint,
            "CONTENT_TYPE": "application/json", "CONTENT_LENGTH": str(len(body)),
            "HTTP_AUTHORIZATION": "Bearer " + (token if token is not None else self.token),
            "wsgi.input": io.BytesIO(body),
        }
        result = b"".join(self.app(environ, lambda status, headers: response.append(status)))
        return int(response[0][:3]), json.loads(result)

    def request(self, role="student", group="ИТ-101"):
        return self.post("request", {"group": group, "role": role})

    def callback(self, data, sender=123, chat=123):
        self.bot.handle({"callback_query": {
            "from": {"id": sender}, "id": "test", "data": data,
            "message": {"chat": {"type": "private", "id": chat}, "message_id": 88},
        }})

    def command(self, text, sender=123):
        self.bot.handle({"message": {
            "chat": {"type": "private", "id": sender}, "from": {"id": sender},
            "text": text,
        }})

    def test_polling_delivers_card_and_advances_offset(self):
        number = self.request()[1]["latest"]["id"]
        offsets = []

        def telegram(method, **payload):
            if method != "getUpdates":
                return self.send(method, **payload)
            offsets.append(payload["offset"])
            if len(offsets) == 1:
                return []
            if len(offsets) == 2:
                card = self.sent[0][1]
                self.assertIn(number, card["text"])
                button = card["reply_markup"]["inline_keyboard"][0][0]
                return [{"update_id": 41, "callback_query": {
                    "id": "test", "from": {"id": 123}, "data": button["callback_data"],
                    "message": {"chat": {"type": "private", "id": 123}, "message_id": 19,
                                "text": card["text"]},
                }}]
            raise StopIteration

        with self.assertRaises(StopIteration):
            AdminBot(self.store, 123, telegram).run()
        self.assertEqual(offsets, [0, 0, 42])
        self.assertEqual([method for method, _ in self.sent],
                         ["sendMessage", "answerCallbackQuery", "editMessageText"])
        self.assertIn("Одобрено", self.sent[-1][1]["text"])
        self.assertEqual(self.post("status")[1]["active"]["id"], number)

    def test_roundtrip(self):
        self.assertEqual(self.post("schedule")[0], 403)
        self.assertEqual(self.post("status", token="")[1]["groups"], ["ИТ-101", "ИТ-102"])
        with ThreadPoolExecutor(4) as pool:
            numbers = [future.result()[1]["latest"]["id"]
                       for future in [pool.submit(self.request) for _ in range(4)]]
        self.assertEqual(len(set(numbers)), 1)
        self.bot.notify()
        self.bot.notify()
        self.assertEqual(len(self.sent), 1)
        method, message = self.sent[0]
        self.assertEqual(method, "sendMessage")
        self.assertIn(numbers[0], message["text"])
        self.assertNotIn(self.token, repr(self.sent))
        self.assertNotIn(self.token.encode(), self.path.read_bytes())
        approve, deny = message["reply_markup"]["inline_keyboard"][0]
        self.callback(approve["callback_data"], sender=456)
        self.callback(approve["callback_data"], chat=456)
        self.assertIsNone(self.post("status")[1]["active"])
        self.callback(approve["callback_data"])
        self.callback(deny["callback_data"])
        self.assertEqual(self.post("status")[1]["active"]["role"], "student")
        (self.root / "ИТ-101.md").write_text("# ИТ-101", encoding="utf-8")
        self.assertEqual(self.post("schedule")[1]["markdown"], "# ИТ-101")
        self.assertEqual(self.post("schedule", token=secrets.token_hex(32))[0], 403)
        self.command("/revoke " + numbers[0])
        self.assertEqual(self.post("schedule")[0], 403)

    def test_role_boundaries(self):
        self.assertEqual(self.request("admin")[0], 400)
        self.assertEqual(self.request(group="../other")[0], 400)
        self.assertEqual(self.request("leader")[0], 403)
        number = self.request()[1]["latest"]["id"]
        self.callback("approve:" + number)
        self.assertEqual(self.request("leader", "ИТ-102")[0], 403)
        upgrade = self.request("leader")[1]["latest"]["id"]
        self.assertNotEqual(upgrade, number)
        self.callback("reject:" + upgrade)
        self.assertEqual(self.post("status")[1]["active"]["role"], "student")
        self.assertEqual(self.post("status")[1]["latest"]["state"], "rejected")

    def test_revoke_cancels_pending_upgrade(self):
        number = self.request()[1]["latest"]["id"]
        self.callback("approve:" + number)
        upgrade = self.request("leader")[1]["latest"]["id"]
        self.command("/revoke " + number)
        self.callback("approve:" + upgrade)
        self.assertIsNone(self.post("status")[1]["active"])

    def test_retry_expiry_and_stats(self):
        self.post("open", token="")
        number = self.request()[1]["latest"]["id"]
        retry = AdminBot(AccessStore(self.path, ["ИТ-101"]), 123, self.send)
        with patch.object(retry, "send", side_effect=OSError):
            with self.assertRaises(OSError):
                retry.notify()
        retry.notify()
        self.assertIn(number, self.sent[-1][1]["text"])
        self.sent.clear()
        self.command("/stats", 456)
        self.assertFalse(self.sent)
        self.command("/stats")
        self.assertIn("Сегодня: 1", self.sent[-1][1]["text"])
        self.assertIn("Ожидают: 1", self.sent[-1][1]["text"])
        with patch("access.time.time", return_value=4102444800):
            self.callback("approve:" + number)
            self.assertIsNone(self.post("status")[1]["active"])

    def test_promotion(self):
        self.callback("approve:" + self.request()[1]["latest"]["id"])
        self.callback("approve:" + self.request("leader")[1]["latest"]["id"])
        self.assertEqual(self.post("status")[1]["active"]["role"], "leader")
        self.command("/stats")
        self.assertIn("Старосты: 1", self.sent[-1][1]["text"])

    def test_removed_group_cannot_be_approved_or_restored(self):
        number = self.request()[1]["latest"]["id"]
        limited = AccessStore(self.path, ["ИТ-102"])
        self.assertFalse(limited.decide(number, "approve"))
        self.assertFalse(limited.entries("pending"))
        self.assertEqual(limited.status(self.token, {
            "group": "ИТ-102", "role": "student",
        })["latest"]["group"], "ИТ-102")

    def test_request_has_no_identity_fields(self):
        self.assertEqual(self.post("request", {"group": "ИТ-101", "role": "student",
                                               "username": "name"})[0], 400)
        self.assertEqual(self.post("request", {"group": "ИТ-101", "role": "student"},
                                   token="")[0], 401)
        self.assertFalse(self.store.entries("pending"))


if __name__ == "__main__":
    unittest.main()
