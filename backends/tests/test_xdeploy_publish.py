"""Publication d'un .xdeploy à travers le vrai ext.storage, configuré par le
vrai integration.yaml : la liste d'extensions et la taille maximale du
stockage doivent accepter ce que le middleware d'upload laisse passer."""

from __future__ import annotations

import base64
import os
from pathlib import Path

import httpx
import pytest
import yaml
from fastapi import FastAPI
from sqlalchemy.ext.asyncio import create_async_engine

pytest.importorskip("xcore")

from app.xdeploy.src.models import Base  # noqa: E402
from app.xdeploy.src.routes.hub import hub_router  # noqa: E402
from extensions.xstorage.main import FileTypeNotAllowedError, StorageService  # noqa: E402
from middleware.upload_size import UploadSizeLimitMiddleware  # noqa: E402

from .http_utils import FakeDb  # noqa: E402

_PROJECT = "prj_abc"


_MB = 1024 * 1024


def _integration() -> dict:
    path = Path(__file__).resolve().parents[1] / "integration.yaml"
    return yaml.safe_load(path.read_text())


def _storage_config() -> dict:
    return dict(_integration()["services"]["extensions"]["storage"]["config"])


def _upload_limit() -> int:
    entry = next(
        m for m in _integration()["middleware"] if "upload_size" in m["module"]
    )
    return next(c["value"] for c in entry["config"] if c["name"] == "max_bytes")


@pytest.fixture()
async def storage(tmp_path):
    service = StorageService(
        {**_storage_config(), "backend": "local", "local": {"path": str(tmp_path)}}
    )
    await service.init()
    yield service
    await service.shutdown()


@pytest.fixture()
async def client(storage):
    engine = create_async_engine("sqlite+aiosqlite:///:memory:")
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)

    async def ctx(plugin: str, action: str, payload: dict) -> dict:
        return {
            "status": "ok",
            "user_id": "dev-1",
            "project_kind": "xdeploy",
            "project_slug": _PROJECT,
        }

    app = FastAPI()
    app.include_router(hub_router(FakeDb(engine), ctx, b"k" * 32, b"s" * 32, storage))
    app.add_middleware(UploadSizeLimitMiddleware, max_bytes=_upload_limit())
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as c:
        yield c
    await engine.dispose()


async def _publish(client, ciphertext: bytes) -> httpx.Response:
    return await client.post(
        f"/v1/projects/{_PROJECT}/publish",
        headers={"X-API-Key": "xdk_test"},
        data={
            "version": "1.0.0",
            "project_name": "Demo",
            "content_sha256": "0" * 64,
            "dek": base64.b64encode(b"d" * 32).decode(),
            "signature": base64.b64encode(b"g" * 64).decode(),
            "signer_public_key": base64.b64encode(b"p" * 32).decode(),
        },
        files={"artifact": ("demo.xdeploy", ciphertext)},
    )


@pytest.mark.parametrize("size", [1024, 9 * _MB], ids=["1KB", "9MB"])
async def test_publish_then_download_xdeploy(client, size):
    ciphertext = os.urandom(size)

    resp = await _publish(client, ciphertext)
    assert resp.status_code == 201, resp.text

    download = await client.get(f"/v1/artifacts/{resp.json()['artifact_id']}/download")
    assert download.status_code == 200
    assert download.content == ciphertext


@pytest.mark.parametrize("size", [10 * _MB, 11 * _MB], ids=["10MB", "11MB"])
async def test_publish_too_large_is_a_clear_413(client, size):
    resp = await _publish(client, os.urandom(size))
    assert resp.status_code == 413
    assert "10 MB" in resp.json()["detail"]


async def test_storage_still_refuses_other_types(storage):
    with pytest.raises(FileTypeNotAllowedError):
        await storage.save(b"x", "script.py", namespace="xdeploy/prj_abc")
