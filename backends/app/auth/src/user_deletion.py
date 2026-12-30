"""Suppression définitive d'un compte, partagée par app/auth et app/xadmin.

SQL brut, hors du paquet services : xadmin importe ce module directement, sans
recharger les services et les modèles SQLAlchemy du plugin auth.
"""

from __future__ import annotations

from typing import Any

from sqlalchemy import text

# Lignes sans intérêt une fois le compte supprimé : (table, colonne).
# tests/test_user_deletion.py vérifie que toute clé étrangère vers xauth_users
# est couverte ici ou par l'anonymisation du journal d'audit.
OWNED_ROWS = (
    ("xauth_sessions", "user_id"),
    ("xauth_oauth_accounts", "user_id"),
    ("xauth_notifications", "user_id"),
    ("xauth_member_roles", "user_id"),
    ("xauth_member_permissions", "user_id"),
    ("xauth_tenant_members", "user_id"),
    ("xauth_invites", "invited_by"),
)


async def delete_user_account(session: Any, user_id: str) -> bool:
    """Supprime le compte et ses liens ; False s'il n'existe pas.

    Le journal d'audit est conservé mais anonymisé. Les plugins publiés ne sont
    pas touchés. L'appelant fait le commit.
    """
    email = await session.scalar(
        text("SELECT email FROM xauth_users WHERE id = :uid"), {"uid": user_id}
    )
    if email is None:
        return False

    for table, column in OWNED_ROWS:
        await session.execute(
            text(f"DELETE FROM {table} WHERE {column} = :uid"), {"uid": user_id}
        )
    # Certaines entrées (échec de connexion) citent l'email sans user_id.
    # strpos/instr n'étant pas portables, on compare en Python.
    rows = await session.execute(
        text("SELECT id, meta FROM xauth_audit_logs WHERE meta LIKE :pattern"),
        {"pattern": '%"email"%'},
    )
    for row in rows.fetchall():
        if f'"{email}"'.lower() in row.meta.lower():
            await session.execute(
                text("UPDATE xauth_audit_logs SET meta = NULL WHERE id = :id"), {"id": row.id}
            )
    await session.execute(
        text(
            "UPDATE xauth_audit_logs SET user_id = NULL, ip_address = NULL, user_agent = NULL "
            "WHERE user_id = :uid"
        ),
        {"uid": user_id},
    )
    await session.execute(text("DELETE FROM xauth_users WHERE id = :uid"), {"uid": user_id})
    return True
