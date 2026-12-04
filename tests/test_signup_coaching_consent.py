"""Signup consent and real DB generation gates; provider responses are fake."""
from copy import deepcopy
from pathlib import Path
from unittest.mock import Mock

import pytest
from sqlalchemy.exc import OperationalError

from api.coaching_consent import LLM_COACHING_CONSENT_VERSION, has_coaching_consent
from api.database import SessionLocal, User
from api.jobs import Job, JobManager
from feedback.coaching_review import PRIVATE_KEY, context_for, public_result, report_fingerprint
from tests.test_coaching_review import candidate, report
from tests.test_members import member


def register(client, consent=None, **extra):
    body = member()
    if consent is not None:
        body['llm_coaching_consent'] = consent
    if consent is True:
        body['llm_coaching_consent_version'] = LLM_COACHING_CONSENT_VERSION
    body.update(extra)
    response = client.post('/api/register', json=body)
    return body, response


def manager():
    value = object.__new__(JobManager)
    value.coaching_enabled = True
    value.openai_api_key = 'synthetic-not-real'
    value.openai_model = 'offline'
    return value


@pytest.mark.parametrize('consent', [None, False, True])
def test_explicit_signup_choice_persists_and_login_still_works(mock_client, consent):
    body, response = register(mock_client, consent)
    assert response.json()['registered'] is True
    with SessionLocal() as db:
        row = db.get(User, body['id'])
        assert has_coaching_consent(row) == (consent is True)
        assert row.llm_coaching_consent == (consent is True)
        assert (row.llm_coaching_consented_at is not None) == (consent is True)
        assert row.llm_coaching_consent_version == (LLM_COACHING_CONSENT_VERSION if consent else None)
    logged_in = mock_client.post('/api/login', json={'id':body['id'], 'password':body['password']})
    assert logged_in.status_code == 200 and logged_in.json()['success'] is True


@pytest.mark.parametrize('extra', [
    {'llm_coaching_consent_version':None}, {'llm_coaching_consent_version':'old-notice'},
    {'llm_coaching_consent':'true'}, {'llm_coaching_consent':1},
    {'llm_coaching_consented_at':'2000-01-01'},
])
def test_malformed_stale_or_forged_consent_is_rejected(mock_client, extra):
    body, response = register(mock_client, True, **extra)
    assert response.status_code == 422
    with SessionLocal() as db:
        assert db.get(User, body['id']) is None


def test_duplicate_registration_never_changes_existing_consent(mock_client):
    body, response = register(mock_client, False)
    assert response.json()['registered'] is True
    body.update(llm_coaching_consent=True, llm_coaching_consent_version=LLM_COACHING_CONSENT_VERSION)
    assert mock_client.post('/api/register', json=body).json()['registered'] is False
    with SessionLocal() as db:
        assert not has_coaching_consent(db.get(User,body['id']))


@pytest.mark.parametrize('consent', [None, False, True])
def test_signup_choice_controls_both_requests_without_auto_approval(mock_client, monkeypatch, consent):
    import feedback.llm_coach as llm
    body, response = register(mock_client, consent)
    assert response.json()['registered'] is True
    provider = Mock(side_effect=[candidate(), {'joints':[], 'phases':[]}])
    monkeypatch.setattr(llm,'_call_openai',provider)
    r = report(); before = report_fingerprint(r)
    job = Job('consent-check', {'llm_coaching_consent': True}, user_id=body['id'], result=r, status='done')
    service = manager()
    service._attach_overall_coaching(job)
    service._attach_extended_coaching(job)
    assert provider.call_count == (2 if consent else 0)
    assert report_fingerprint(job.result) == before and job.status == 'done'
    public = public_result(job.result,context=context_for(job.analysis_id,job.user_id))
    assert public['coaching'] is None and public['coaching_review']['display_allowed'] is False
    assert public['coaching_review']['reason'] == ('awaiting_human_review' if consent else 'consent_required')


@pytest.mark.parametrize('enabled,key,reason', [(False,'synthetic','generation_disabled'), (True,'','not_configured')])
def test_consent_does_not_override_service_generation_switch(mock_client, monkeypatch, enabled, key, reason):
    import feedback.llm_coach as llm
    body,_ = register(mock_client,True)
    provider = Mock(side_effect=AssertionError('No provider request allowed'))
    monkeypatch.setattr(llm,'_call_openai',provider)
    service = manager(); service.coaching_enabled = enabled; service.openai_api_key = key
    job = Job('settings',{},user_id=body['id'],result=report())
    service._attach_overall_coaching(job)
    service._attach_extended_coaching(job)
    provider.assert_not_called()
    assert job.result[PRIVATE_KEY]['validation']['reason'] == reason


def test_second_request_rechecks_consent(mock_client, monkeypatch):
    import feedback.llm_coach as llm
    body,_ = register(mock_client,True)
    provider=Mock(return_value=candidate())
    monkeypatch.setattr(llm,'_call_openai',provider)
    service=manager();job=Job('withdraw-between-requests',{},user_id=body['id'],result=report())
    service._attach_overall_coaching(job)
    original=deepcopy(job.result[PRIVATE_KEY]['candidate'])
    # Simulate a change in the isolated DB; there is no production account edit.
    with SessionLocal.begin() as db: db.get(User,body['id']).llm_coaching_consent=False
    service._attach_extended_coaching(job)
    assert provider.call_count == 1
    assert job.result[PRIVATE_KEY]['extended_status']=='consent_required'
    assert job.result[PRIVATE_KEY]['candidate']==original
    assert job.result[PRIVATE_KEY]['approval'] is None


@pytest.mark.parametrize('field,value', [('llm_coaching_consent_version','old'), ('llm_coaching_consented_at',None)])
def test_incomplete_consent_fails_closed(mock_client, field, value):
    body,_=register(mock_client,True)
    with SessionLocal.begin() as db: setattr(db.get(User,body['id']),field,value)
    assert not manager()._has_coaching_consent(Job('a',{},user_id=body['id']))


def test_consent_lookup_failure_and_missing_owner_never_permit_generation(monkeypatch):
    import api.jobs as jobs
    service=manager()
    assert not service._has_coaching_consent(Job('a',{}))
    monkeypatch.setattr(jobs.database,'SessionLocal',Mock(side_effect=OperationalError('offline',{},Exception())))
    assert not service._has_coaching_consent(Job('a',{},user_id='unknown'))


def test_client_notice_version_matches_backend():
    dart=(Path(__file__).resolve().parents[1]/'frontend/lib/api/auth_api.dart').read_text(encoding='utf-8')
    assert f"coachingConsentVersion = '{LLM_COACHING_CONSENT_VERSION}'" in dart
