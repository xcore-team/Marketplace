"""Suppression d'un compte avec clés étrangères actives, comme sur PostgreSQL."""

from __future__ import annotations

import json
import os
import os
from datetime import datetime, timedelta

import httpx
import pytest
import pytest
import pytest_asyncio
from fastapi import FastAPI
from sqlalchemy import event, inspect, select, text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.auth.src.models import Base as AuthBase
from app.auth.src.models.audit import AuditLog
from app.auth.src.models.invite import Invite
from app.auth.src.models.notification import Notification
from app.auth.src.models.oauth import OAuthAccount
from app.auth.src.models.rbac import MemberPermission, MemberRole, Permission, Role
from app.auth.src.models.session import Session
from app.auth.src.models.tenant import Tenant
from app.auth.src.models.user import TenantMember, User
from app.auth.src.routes.admin import admin_router as auth_admin_router
from app.auth.src.user_deletion import OWNED_ROWS
from app.marketplace.src.models.base import Base as MarketBase
from app.marketplace.src.models.github import DeveloperGitHubToken
from app.marketplace.src.models.plugin import Plugin
from app.xadmin.src.routes.users import users_router

from .http_utils import FakeDb, auth_header

EMAIL = "bob@example.com"


@pytest_asyncio.fixture()
async def engine():
    # TEST_DATABASE_URL=postgresql+psycopg://… rejoue ce test sur PostgreSQL.
    url = os.environ.get("TEST_DATABASE_URL", "sqlite+aiosqlite:///:memory:")
    eng = create_async_engine(url)
    if url.startswith("sqlite"):
        # SQLite ignore les clés étrangères par défaut : c'est ce qui masquait le bug.
        @event.listens_for(eng.sync_engine, "connect")
        def _fk(conn, _):
            conn.execute("PRAGMA foreign_keys=ON")

    async with eng.begin() as conn:
        # Les tables sont supprimées à la fin : ne jamais toucher une base existante.
        if await conn.run_sync(lambda c: inspect(c).get_table_names()):
            pytest.fail("TEST_DATABASE_URL doit désigner une base vide")
        for base in (AuthBase, MarketBase):
            await conn.run_sync(base.metadata.create_all)

    soon = datetime.utcnow() + timedelta(days=1)
    own = {"user_id": "bob", "tenant_id": "t1"}
    async with async_sessionmaker(eng)() as s:
        s.add_all([Tenant(id="t1", name="T", slug="t"), User(id="bob", email=EMAIL),
                   User(id="admin-1", email="admin@example.com"),
                   Permission(id="p1", name="x:y")])
        await s.flush()
        s.add(Role(id="r1", tenant_id="t1", name="member"))
        await s.flush()
        s.add_all([
            TenantMember(**own, role_id="r1"),
            MemberRole(**own, role_id="r1"),
            MemberPermission(**own, permission_id="p1"),
            Session(**own, refresh_token="tok", expires_at=soon),
            OAuthAccount(user_id="bob", provider="github", provider_user_id="1"),
            Notification(user_id="bob", title="hi"),
            Invite(tenant_id="t1", invited_by="bob", email="c@example.com", expires_at=soon),
            AuditLog(id="a-login", **own, action="login.success", ip_address="1.2.3.4", user_agent="UA"),
            AuditLog(id="a-failed", action="login.failed", meta=json.dumps({"email": EMAIL})),
            AuditLog(id="a-other", user_id="admin-1", action="login.success", ip_address="5.6.7.8"),
            DeveloperGitHubToken(user_id="bob", github_login="bob", github_user_id="1", access_token="x"),
            Plugin(slug="demo", name="demo", developer_id="bob", is_published=True),
        ])
        await s.commit()
    yield eng
    async with eng.begin() as conn:
        for base in (MarketBase, AuthBase):
            await conn.run_sync(base.metadata.drop_all)
    await eng.dispose()


@pytest_asyncio.fixture()
async def client(engine, fake_auth):
    fake_auth.register_user("admin", sub="admin-1", roles=["user:delete"])
    app = FastAPI()
    db = FakeDb(engine)
    app.include_router(users_router(db), prefix="/xadmin")
    app.include_router(auth_admin_router(db), prefix="/auth")
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://t") as c:
        c.headers.update(auth_header("admin"))
        yield c


@pytest.mark.parametrize("base", ["/xadmin/users", "/auth/admin/users"])
async def test_delete_user_removes_links_and_anonymizes_audit(client, engine, base):
    assert (await client.delete(f"{base}/bob")).status_code == 204

    async with async_sessionmaker(engine)() as s:
        assert await s.get(User, "bob") is None
        for table, column in OWNED_ROWS:
            assert (await s.execute(text(f"SELECT COUNT(*) FROM {table} WHERE {column} = 'bob'"))).scalar() == 0, table
        login = await s.get(AuditLog, "a-login")
        assert (login.action, login.user_id, login.ip_address, login.user_agent) == ("login.success", None, None, None)
        assert (await s.get(AuditLog, "a-failed")).meta is None
        assert (await s.get(AuditLog, "a-other")).ip_address == "5.6.7.8"
        # Le plugin publié reste au catalogue.
        assert (await s.scalar(select(Plugin).where(Plugin.slug == "demo"))).is_published

    assert (await client.delete(f"{base}/bob")).status_code == 404


@pytest.mark.parametrize("base", ["/xadmin/users", "/auth/admin/users"])
async def test_cannot_delete_own_account(client, base):
    assert (await client.delete(f"{base}/admin-1")).status_code == 400


def test_every_foreign_key_to_users_is_handled():
    """Une nouvelle table liée à xauth_users doit être ajoutée à OWNED_ROWS."""
    refs = {
        (table.name, fk.parent.name)
        for table in AuthBase.metadata.tables.values()
        for fk in table.foreign_keys
        if fk.column.table.name == "xauth_users"
    }
    assert refs == set(OWNED_ROWS) | {("xauth_audit_logs", "user_id")}
