"""Real API requests with observed PostgreSQL row-lock waits, not timer claims."""

from concurrent.futures import ThreadPoolExecutor
from threading import Event, Lock
from time import monotonic, sleep
from unittest.mock import patch


URL = "/api/me/coaching-consent"


def _put(pg, body):
    with pg.fresh_client() as client:
        return client.put(URL, json=body)


def _wait_for_blocked_request(pg, blocker_pid):
    deadline = monotonic() + 3.0
    while monotonic() < deadline:
        rows = pg.admin.execute(
            "SELECT pid,pg_blocking_pids(pid) FROM pg_stat_activity "
            "WHERE datname=%s AND usename=%s AND wait_event_type='Lock' "
            "AND query ILIKE '%%FOR UPDATE%%' AND query ILIKE '%%users%%'",
            (pg.db_name, pg.runtime_role),
        ).fetchall()
        for waiting_pid, blockers in rows:
            if blocker_pid in blockers:
                assert waiting_pid != blocker_pid
                print(f'Independent PostgreSQL connections: waiting_pid={waiting_pid}, blocker_pid={blocker_pid}')
                return
        sleep(0.025)
    raise AssertionError("No PostgreSQL row-lock wait linked to the first API request")


def _concurrent_grant_then(pg, second_body):
    # Import only after the guarded fixture has selected the isolated PG DB.
    import api.coaching_consent_routes as routes
    from api.coaching_consent import LLM_COACHING_CONSENT_VERSION

    assert pg.client.put(URL, json={"consent": False}).status_code == 200
    baseline = pg.events()
    grant = {"consent": True, "notice_version": LLM_COACHING_CONSENT_VERSION}
    if second_body is None:
        second_body = grant.copy()

    entered, release = Event(), Event()
    guard = Lock()
    first = {"claimed": False, "pid": None}
    add_event = routes.add_consent_event

    def gate_after_first_grant(db, user, **values):
        add_event(db, user, **values)
        with guard:
            selected = (
                user.user_id == pg.owner_id
                and values["source"] == "profile"
                and values["consent"] is True
                and not first["claimed"]
            )
            if selected:
                first["claimed"] = True
        if selected:
            # Preserve the real DB writes and row lock, pausing only commit.
            db.flush()
            first["pid"] = db.connection().exec_driver_sql("SELECT pg_backend_pid()").scalar_one()
            entered.set()
            if not release.wait(10):
                raise AssertionError("Timed out waiting to release the controlled API transaction")

    with patch.object(routes, "add_consent_event", gate_after_first_grant):
        with ThreadPoolExecutor(max_workers=2) as pool:
            first_result = pool.submit(_put, pg, grant)
            try:
                assert entered.wait(5), "First API request did not reach the held transaction"
                second_result = pool.submit(_put, pg, second_body)
                _wait_for_blocked_request(pg, first["pid"])
            finally:
                # Release even when lock evidence/assertions fail. The fixture
                # also bounds database lock and statement wait durations.
                release.set()
            one = first_result.result(timeout=5)
            two = second_result.result(timeout=5)
    assert one.status_code == 200
    assert two.status_code == 200
    events = pg.events()
    assert events[:len(baseline)] == baseline
    return one.json(), two.json(), events[len(baseline):]


def test_concurrent_grant_then_withdraw_refreshes_auth_snapshot(pg):
    one, two, events = _concurrent_grant_then(pg, {"consent": False})
    assert one["state"] == "granted"
    assert two["state"] == "not_granted" and two["consent"] is False
    assert two["consented_at"] == one["consented_at"]
    assert [(event[0], event[2]) for event in events] == [(True, "profile"), (False, "profile")]
    assert events[0][1] <= events[1][1]
    # Second authentication observed the old false row while the first grant
    # was uncommitted. FOR UPDATE + populate_existing must refresh it to true
    # before withdrawal; otherwise the second request incorrectly becomes a no-op.
    current = pg.client.get(URL).json()
    assert current["state"] == "not_granted" and current["consent"] is False


def test_concurrent_duplicate_grants_do_not_rewrite_time_or_history(pg):
    one, two, events = _concurrent_grant_then(pg, None)
    assert one == two
    assert one["state"] == "granted"
    assert [(event[0], event[2]) for event in events] == [(True, "profile")]
    assert pg.client.get(URL).json() == one
