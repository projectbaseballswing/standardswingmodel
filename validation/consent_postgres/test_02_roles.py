"""Real PostgreSQL ACL/RLS checks; the guarded pg fixture owns the database."""

from uuid import uuid4

import psycopg
import pytest
from psycopg import sql


TABLE = "public.coaching_consent_events"
PRIVILEGES = ("SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE", "REFERENCES", "TRIGGER")


def _insert(pg):
    return (
        "INSERT INTO public.coaching_consent_events "
        "(id,user_id,consent,notice_version,recorded_at,source) "
        "VALUES (%s,%s,true,'pg-test-only',CURRENT_TIMESTAMP,'pg_role_probe')",
        (uuid4().hex, pg.owner_id),
    )


def test_history_owner_and_rls_configuration(pg):
    row = pg.admin.execute(
        "SELECT relrowsecurity,relforcerowsecurity,pg_get_userbyid(relowner) "
        "FROM pg_class WHERE oid=%s::regclass", (TABLE,),
    ).fetchone()
    assert row == (True, False, pg.runtime_role)
    assert pg.admin.execute(
        "SELECT policyname FROM pg_policies "
        "WHERE schemaname='public' AND tablename='coaching_consent_events'",
    ).fetchall() == []
    for role in (pg.runtime_role, "anon", "authenticated", "consent_rls_probe"):
        assert pg.admin.execute(
            "SELECT rolsuper,rolbypassrls FROM pg_roles WHERE rolname=%s", (role,),
        ).fetchone() == (False, False)
    # PUBLIC is a pseudo-role (ACL grantee 0), not a pg_roles entry. RLS does
    # not protect TRUNCATE, so inspect this ACL instead of checking rows alone.
    public_acl = pg.admin.execute(
        "SELECT a.privilege_type FROM pg_class c, "
        "LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner))) a "
        "WHERE c.oid=%s::regclass AND a.grantee=0", (TABLE,),
    ).fetchall()
    assert public_acl == []


@pytest.mark.parametrize("role", ("anon", "authenticated"))
def test_client_roles_have_no_history_privileges(pg, role):
    for privilege in PRIVILEGES:
        assert pg.admin.execute(
            "SELECT has_table_privilege(%s,%s,%s)", (role, TABLE, privilege),
        ).fetchone() == (False,)

    before = pg.events()
    statements = (
        ("SELECT count(*) FROM public.coaching_consent_events", ()),
        _insert(pg),
        ("UPDATE public.coaching_consent_events SET consent=false", ()),
        ("DELETE FROM public.coaching_consent_events", ()),
        ("TRUNCATE public.coaching_consent_events", ()),
    )
    for statement, parameters in statements:
        # Every attempt is rolled back even if an unexpected privilege exists.
        with pg.admin.transaction(force_rollback=True):
            pg.admin.execute(sql.SQL("SET LOCAL ROLE {}").format(sql.Identifier(role)))
            with pytest.raises(psycopg.errors.InsufficientPrivilege) as denied:
                pg.admin.execute(statement, parameters)
            assert denied.value.sqlstate == "42501"
    assert pg.events() == before


def test_owner_api_role_can_use_history_without_superuser_or_bypassrls(pg):
    before = pg.events()
    with pg.admin.transaction(force_rollback=True):
        pg.admin.execute(
            sql.SQL("SET LOCAL ROLE {}").format(sql.Identifier(pg.runtime_role)),
        )
        initial = pg.admin.execute(
            "SELECT count(*) FROM public.coaching_consent_events WHERE user_id=%s",
            (pg.owner_id,),
        ).fetchone()[0]
        statement, parameters = _insert(pg)
        pg.admin.execute(statement, parameters)
        assert pg.admin.execute(
            "SELECT count(*) FROM public.coaching_consent_events WHERE user_id=%s",
            (pg.owner_id,),
        ).fetchone()[0] == initial + 1
    assert pg.events() == before


def test_ordinary_service_role_is_not_enabled_by_table_grants_alone(pg):
    """Expected denial documents why a non-owner API role needs its own plan."""
    before = pg.events()
    with pg.admin.transaction(force_rollback=True):
        pg.admin.execute("GRANT USAGE ON SCHEMA public TO consent_rls_probe")
        pg.admin.execute(
            "GRANT SELECT,INSERT,UPDATE,DELETE ON public.coaching_consent_events "
            "TO consent_rls_probe",
        )
        pg.admin.execute("SET LOCAL ROLE consent_rls_probe")
        assert pg.admin.execute("SELECT current_user").fetchone()[0] == "consent_rls_probe"
        assert pg.admin.execute(
            "SELECT count(*) FROM public.coaching_consent_events",
        ).fetchone() == (0,)
        assert pg.admin.execute(
            "UPDATE public.coaching_consent_events SET consent=false",
        ).rowcount == 0
        assert pg.admin.execute("DELETE FROM public.coaching_consent_events").rowcount == 0
        statement, parameters = _insert(pg)
        with pytest.raises(psycopg.errors.InsufficientPrivilege) as denied:
            pg.admin.execute(statement, parameters)
        assert denied.value.sqlstate == "42501"
    assert pg.events() == before
    # Model BYPASSRLS as a separate server-role configuration, never grant it
    # to client roles or change the application's actual owner configuration.
    with pg.admin.transaction(force_rollback=True):
        pg.admin.execute('ALTER ROLE consent_rls_probe BYPASSRLS')
        pg.admin.execute('GRANT USAGE ON SCHEMA public TO consent_rls_probe')
        pg.admin.execute('GRANT SELECT,INSERT ON public.coaching_consent_events TO consent_rls_probe')
        pg.admin.execute('SET LOCAL ROLE consent_rls_probe')
        assert pg.admin.execute('SELECT rolsuper,rolbypassrls FROM pg_roles WHERE rolname=current_user').fetchone() == (False, True)
        initial = pg.admin.execute('SELECT count(*) FROM public.coaching_consent_events').fetchone()[0]
        assert initial > 0
        statement, parameters = _insert(pg)
        pg.admin.execute(statement, parameters)
        assert pg.admin.execute('SELECT count(*) FROM public.coaching_consent_events').fetchone()[0] == initial + 1
    assert pg.admin.execute("SELECT rolbypassrls FROM pg_roles WHERE rolname='consent_rls_probe'").fetchone() == (False,)
    assert pg.events() == before
