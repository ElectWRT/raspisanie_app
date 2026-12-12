"""Same-origin verification API. Run under Gunicorn behind HTTPS."""

import json
import os
import sqlite3
from http import HTTPStatus
from pathlib import Path

from access import AccessError, AccessStore


def make_app(store, folder):
    def dispatch(environ):
        if environ["REQUEST_METHOD"] != "POST":
            raise AccessError(405)
        if environ.get("CONTENT_TYPE", "").split(";")[0].strip() != "application/json":
            raise AccessError(415)
        if environ.get("HTTP_SEC_FETCH_SITE") == "cross-site":
            raise AccessError(403)
        size = int(environ.get("CONTENT_LENGTH") or "0")
        if not 0 < size <= 1024:
            raise AccessError(413)
        body = json.loads(environ["wsgi.input"].read(size))
        if not isinstance(body, dict):
            raise AccessError(400)
        auth = environ.get("HTTP_AUTHORIZATION", "")
        token = auth[7:] if auth.startswith("Bearer ") else ""
        path = environ["PATH_INFO"]
        if path == "/api/verification/request":
            if set(body) != {"group", "role"}:
                raise AccessError(400)
            return store.status(token, body)
        if body:
            raise AccessError(400)
        if path == "/api/verification/status":
            return store.status(token)
        if path == "/api/verification/open":
            store.count_open()
            return {}
        if path == "/api/verification/schedule":
            return store.read_schedule(token, folder)
        raise AccessError(404)

    def serve(environ, start_response):
        try:
            result = dispatch(environ)
            status = 200
        except AccessError as error:
            status, result = error.status, {}
        except (ValueError, RecursionError):
            status, result = 400, {}
        except (OSError, sqlite3.Error):
            status, result = 503, {}
        start_response(f"{status} {HTTPStatus(status).phrase}", [
            ("Content-Type", "application/json; charset=utf-8"),
            ("Cache-Control", "private, no-store"),
        ])
        return [json.dumps(result, ensure_ascii=False).encode()]

    return serve


def create_app():
    folder = os.environ.get("SCHEDULE_DIR")
    return make_app(AccessStore.from_env(), Path(folder) if folder else None)


if os.environ.get("DB_PATH"):
    application = create_app()
