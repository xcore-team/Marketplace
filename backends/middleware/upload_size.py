from __future__ import annotations

import uuid
from pathlib import Path
from typing import Any

from starlette.responses import JSONResponse
from starlette.types import ASGIApp, Message, Receive, Scope, Send

_DEFAULT_MAX = 10 * 1024 * 1024  # 10 MB

_BODY_METHODS = {"POST", "PUT", "PATCH"}


class _BodyTooLarge(Exception):
    pass


def _too_large(limit: int) -> JSONResponse:
    return JSONResponse(
        status_code=413,
        content={
            "detail": f"Fichier trop volumineux. Maximum autorisé : {limit // (1024 * 1024)} MB."
        },
    )


class UploadSizeLimitMiddleware:
    """Limite la taille du corps de toutes les requêtes POST/PUT/PATCH.

    Middleware ASGI pur : il compte les octets réellement reçus. L'ancienne
    version ne lisait que Content-Length, donc un envoi en chunked (sans cet
    en-tête) passait sans limite, et un Content-Length non numérique donnait
    une erreur 500. La limite est `max_bytes` (configurée dans
    integration.yaml), la même pour toutes les routes.
    """

    def __init__(self, app: ASGIApp, max_bytes: int = _DEFAULT_MAX) -> None:
        self.app = app
        self._max = int(max_bytes)

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http" or scope.get("method") not in _BODY_METHODS:
            await self.app(scope, receive, send)
            return

        limit = self._max

        for name, value in scope.get("headers", []):
            if name == b"content-length":
                try:
                    declared = int(value)
                except ValueError:
                    await JSONResponse(
                        status_code=400, content={"detail": "Content-Length invalide."}
                    )(scope, receive, send)
                    return
                if declared > limit:
                    await _too_large(limit)(scope, receive, send)
                    return

        received = 0
        response_started = False

        async def limited_receive() -> Message:
            nonlocal received
            message = await receive()
            if message["type"] == "http.request":
                received += len(message.get("body", b""))
                if received > limit:
                    raise _BodyTooLarge()
            return message

        async def tracking_send(message: Message) -> None:
            nonlocal response_started
            if message["type"] == "http.response.start":
                response_started = True
            await send(message)

        try:
            await self.app(scope, limited_receive, tracking_send)
        except _BodyTooLarge:
            if not response_started:
                await _too_large(limit)(scope, receive, send)


def save_upload_limited(upload: Any, dest_dir: Path, owner: str, max_bytes: int) -> Path:
    """Écrit un UploadFile sur disque en refusant au-delà de max_bytes.

    Le nom de fichier est unique (uuid) : avec `{owner}_{filename}`, deux
    soumissions concurrentes du même fichier s'écrasaient l'une l'autre.
    Fonction bloquante : l'appeler via `run_in_threadpool`/`asyncio.to_thread`.
    Lève ValueError si le fichier dépasse la limite (le fichier partiel est
    supprimé).
    """
    dest = dest_dir / f"{owner}_{uuid.uuid4().hex}.zip"
    written = 0
    try:
        with dest.open("wb") as out:
            while True:
                chunk = upload.file.read(1024 * 1024)
                if not chunk:
                    break
                written += len(chunk)
                if written > max_bytes:
                    raise ValueError("upload too large")
                out.write(chunk)
    except BaseException:
        dest.unlink(missing_ok=True)
        raise
    return dest


__all__ = ["UploadSizeLimitMiddleware", "save_upload_limited"]
