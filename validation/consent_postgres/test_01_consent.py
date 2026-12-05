"""Original API routes against the dedicated PostgreSQL runtime role."""
from datetime import datetime, timezone
import secrets
from types import SimpleNamespace

import pytest

URL = '/api/me/coaching-consent'


def test_0004_to_0006_preserves_accounts_swings_pose_and_local_objects(pg):
    # The session fixture checks the same snapshot after EACH migration.
    assert pg.snapshot() == pg.before
    assert pg.admin.execute('SELECT version_num FROM alembic_version').fetchone() == ('0006',)
    assert pg.client.get(URL).json()['state'] == 'not_granted'
    assert pg.events() == []


def test_existing_account_grant_withdraw_regrant_and_generation_gate(pg):
    from api.jobs import JobManager
    job = SimpleNamespace(user_id=pg.owner_id)
    # Call the actual consent lookup, without constructing a worker/generator.
    eligible = lambda: JobManager._has_coaching_consent(None, job)
    assert not eligible()
    baseline = len(pg.events())
    started = datetime.now(timezone.utc)
    grant = pg.client.put(URL, json={'consent': True, 'notice_version': pg.version})
    assert grant.status_code == 200
    assert grant.headers['Cache-Control'] == 'no-store'
    granted = grant.json()
    assert granted['state'] == 'granted' and granted['consent_version'] == pg.version
    grant_time = datetime.fromisoformat(granted['consented_at'].replace('Z', '+00:00'))
    assert started <= grant_time <= datetime.now(timezone.utc)
    assert eligible()
    again = pg.client.put(URL, json={'consent': True, 'notice_version': pg.version})
    assert again.status_code == 200 and again.json() == granted
    assert len(pg.events()) == baseline + 1
    withdrawn = pg.client.put(URL, json={'consent': False})
    assert withdrawn.status_code == 200
    assert withdrawn.json()['state'] == 'not_granted'
    assert withdrawn.json()['consented_at'] == granted['consented_at']
    assert not eligible()
    regrant = pg.client.put(URL, json={'consent': True, 'notice_version': pg.version})
    assert regrant.status_code == 200 and eligible()
    assert [(e[0], e[2]) for e in pg.events()[baseline:]] == [
        (True, 'profile'), (False, 'profile'), (True, 'profile')]
    assert pg.snapshot() == pg.before


def test_prior_0005_signup_record_survives_and_enters_history_on_withdrawal(pg):
    prior = pg.client.get(URL, headers=pg.prior_headers).json()
    assert prior['state'] == 'granted'
    original_time = datetime.fromisoformat(prior['consented_at'].replace('Z', '+00:00'))
    assert pg.client.put(URL, headers=pg.prior_headers, json={'consent': False}).status_code == 200
    events = pg.admin.execute('SELECT consent,recorded_at,source FROM coaching_consent_events '
        "WHERE user_id='prior_signup' ORDER BY recorded_at,id").fetchall()
    assert [(e[0], e[2]) for e in events] == [(True, 'prior_record'), (False, 'profile')]
    assert events[0][1] == original_time


@pytest.mark.parametrize('consent', [False, True])
def test_new_signup_is_explicit_and_history_matches(pg, consent):
    uid = 'new_' + ('consented' if consent else 'opted_out')
    response = pg.client.post('/api/register', json={
        'id': uid, 'email': uid + '@example.com', 'nickname': uid,
        'password': secrets.token_urlsafe(24), 'llm_coaching_consent': consent,
        'llm_coaching_consent_version': pg.version if consent else None,
    })
    assert response.status_code == 200 and response.json()['registered']
    row = pg.admin.execute('SELECT llm_coaching_consent,llm_coaching_consented_at,'
        'llm_coaching_consent_version FROM users WHERE id=%s', (uid,)).fetchone()
    events = pg.admin.execute('SELECT consent,recorded_at,notice_version,source '
        'FROM coaching_consent_events WHERE user_id=%s', (uid,)).fetchall()
    if consent:
        assert row[0] is True and row[1] is not None and row[2] == pg.version
        assert events == [(True, row[1], pg.version, 'signup')]
    else:
        assert row == (False, None, None) and events == []


def test_identity_cannot_be_targeted_or_history_forged(pg):
    baseline = pg.events()
    assert pg.client.get(URL, headers={'Authorization': ''}).status_code == 401
    assert pg.client.put(URL, headers={'Authorization': ''}, json={'consent': False}).status_code == 401
    assert pg.client.get(URL, headers=pg.other_headers).json()['state'] == 'not_granted'
    assert pg.client.get(URL + '?user_id=legacy_owner', headers=pg.other_headers).status_code == 400
    assert pg.client.put(URL + '?user_id=legacy_owner', headers=pg.other_headers,
                         json={'consent': False}).status_code == 400
    for extra in ({'user_id': pg.owner_id}, {'consented_at': '2000-01-01T00:00:00Z'},
                  {'consent_version': pg.version}):
        assert pg.client.put(URL, headers=pg.other_headers,
            json={'consent': True, 'notice_version': pg.version, **extra}).status_code == 422
    assert pg.client.put(URL, json={'consent': 'true', 'notice_version': pg.version}).status_code == 422
    assert pg.client.put('/api/users/legacy_owner/coaching-consent', headers=pg.other_headers,
                         json={'consent': False}).status_code == 404
    assert pg.events() == baseline


def test_old_notice_requires_reconsent_and_does_not_enable_generation(pg):
    from api.jobs import JobManager
    pg.admin.execute('UPDATE users SET llm_coaching_consent=true,llm_coaching_consented_at=now(),'
        "llm_coaching_consent_version='old-test-version' WHERE id=%s", (pg.owner_id,))
    current = pg.client.get(URL)
    assert current.status_code == 200
    assert current.json()['state'] == 'renewal_required' and not current.json()['consent']
    assert not JobManager._has_coaching_consent(None, SimpleNamespace(user_id=pg.owner_id))
    baseline = pg.events()
    assert pg.client.put(URL, json={'consent': True, 'notice_version': 'old-test-version'}).status_code == 422
    assert pg.events() == baseline
    response = pg.client.put(URL, json={'consent': True, 'notice_version': pg.version})
    assert response.status_code == 200 and response.json()['state'] == 'granted'
    assert JobManager._has_coaching_consent(None, SimpleNamespace(user_id=pg.owner_id))
