"""Real isolated account/session DB with fake GPT provider only."""
from copy import deepcopy
from unittest.mock import Mock

import pytest
from sqlalchemy import select

from api.coaching_consent import LLM_COACHING_CONSENT_VERSION as VERSION
from api.database import SessionLocal, User, Swing, CoachingConsentEvent, utcnow
from api.jobs import Job
from feedback.coaching_review import PRIVATE_KEY, context_for, public_result
from tests.test_signup_coaching_consent import manager, register
from tests.test_coaching_review import report, candidate, approved, seed
from tests.auth_helpers import authenticate

URL='/api/me/coaching-consent'
AGREE={'consent':True,'notice_version':VERSION}


def events(uid):
    with SessionLocal() as db:
        return db.scalars(select(CoachingConsentEvent).where(CoachingConsentEvent.user_id==uid)
                          .order_by(CoachingConsentEvent.recorded_at)).all()


def test_existing_account_agree_withdraw_reagree_and_noop(mock_client):
    c=mock_client;uid=c.test_user_id
    assert c.get(URL).json()['state']=='not_granted'
    first=c.put(URL,json=AGREE)
    assert first.status_code==200 and first.headers['cache-control']=='no-store'
    a=first.json();assert a['consent'] and a['consented_at'] and a['consent_version']==VERSION
    assert c.put(URL,json=AGREE).json()==a
    b=c.put(URL,json={'consent':False}).json()
    assert b['state']=='not_granted' and not b['consent'] and b['consented_at']==a['consented_at']
    assert c.put(URL,json={'consent':False}).json()==b
    assert c.put(URL,json=AGREE).json()['state']=='granted'
    assert [e.consent for e in events(uid)]==[True,False,True]
    assert events(uid)[0].recorded_at is not None


def test_signup_history_and_prior_signup_snapshot_are_preserved(mock_client):
    body,r=register(mock_client,True);assert r.json()['registered']
    assert len(events(body['id']))==1 and events(body['id'])[0].source=='signup'
    authenticate(mock_client,body['id'])
    original=mock_client.get(URL).json()
    mock_client.put(URL,json={'consent':False})
    mock_client.put(URL,json=AGREE)
    assert [e.consent for e in events(body['id'])]==[True,False,True]
    assert events(body['id'])[0].source=='signup'
    # Simulate an existing 0005 account with no history rows (no invented time).
    authenticate(mock_client)
    uid=mock_client.test_user_id;old_time=utcnow()
    with SessionLocal.begin() as db:
        user=db.get(User,uid);user.llm_coaching_consent=True
        user.llm_coaching_consent_version=VERSION;user.llm_coaching_consented_at=old_time
    assert mock_client.put(URL,json={'consent':False}).status_code==200
    history=events(uid)
    assert [e.source for e in history]==['prior_record','profile']
    assert history[0].recorded_at.replace(tzinfo=old_time.tzinfo)==old_time


def test_stale_notice_requires_reconsent_but_always_allows_withdrawal(mock_client):
    uid=mock_client.test_user_id
    with SessionLocal.begin() as db:
        user=db.get(User,uid);user.llm_coaching_consent=True
        user.llm_coaching_consent_version='old';user.llm_coaching_consented_at=utcnow()
    state=mock_client.get(URL).json()
    assert state['state']=='renewal_required' and not state['consent']
    assert not manager()._has_coaching_consent(Job('a',{},user_id=uid))
    assert mock_client.put(URL,json={'consent':True,'notice_version':'old'}).status_code==422
    assert mock_client.put(URL,json={'consent':False,'notice_version':'old'}).status_code==200
    assert mock_client.put(URL,json=AGREE).json()['state']=='granted'


@pytest.mark.parametrize('extra', [
    {'user_id':'another'}, {'user':'another'}, {'consented_at':'2000-01-01'},
    {'state':'granted'}, {'consent':'true'}, {'consent':1},
    {'notice_version':None}, {'notice_version':'stale'},
])
def test_spoofed_identity_time_flags_or_stale_notice_rejected(mock_client,extra):
    assert mock_client.put(URL,json={**AGREE,**extra}).status_code==422
    assert not mock_client.get(URL).json()['consent']


def test_auth_and_cross_account_targets(mock_client):
    c=mock_client; first=c.test_user_id; token=c.headers['Authorization']
    c.put(URL,json=AGREE)
    authenticate(c); second=c.test_user_id
    assert first!=second and not c.get(URL).json()['consent']
    for method in ('get','put'):
        kwargs={'json':AGREE} if method=='put' else {}
        assert getattr(c,method)(URL+'?user_id='+first,**kwargs).status_code==400
        assert getattr(c,method)(f'/api/users/{first}/coaching-consent',**kwargs).status_code==404
    assert c.put(URL,json={**AGREE,'user_id':first}).status_code==422
    c.headers['Authorization']=token
    assert c.get(URL).json()['consent']
    c.headers.pop('Authorization')
    assert c.get(URL).status_code==401
    assert c.put(URL,json=AGREE).status_code==401


def test_withdrawal_blocks_both_generation_steps_and_preserves_old_approved_result(mock_client,monkeypatch):
    import feedback.llm_coach as llm
    c=mock_client;uid=c.test_user_id;c.put(URL,json=AGREE)
    r=report();identifier=seed(c,r);ctx=context_for(identifier,uid)
    r[PRIVATE_KEY]=approved(r,ctx)
    with SessionLocal.begin() as db: db.get(Swing,identifier).result=deepcopy(r)
    before=c.get(f'/api/analyses/{identifier}').json()['result']
    provider=Mock(return_value=candidate());monkeypatch.setattr(llm,'_call_openai',provider)
    service=manager(); job=Job('new',{},user_id=uid,result=report())
    service._attach_overall_coaching(job);assert provider.call_count==1
    c.put(URL,json={'consent':False})
    service._attach_extended_coaching(job)
    service._attach_overall_coaching(Job('later',{},user_id=uid,result=report()))
    assert provider.call_count==1
    assert job.result[PRIVATE_KEY]['extended_status']=='consent_required'
    assert c.get(f'/api/analyses/{identifier}').json()['result']==before
    with SessionLocal() as db: assert db.get(Swing,identifier).result==r
    c.put(URL,json=AGREE)
    service._attach_overall_coaching(Job('after-reagree',{},user_id=uid,result=report()))
    assert provider.call_count==2


def test_history_write_failure_rolls_back_consent_and_both_history_events(mock_client,monkeypatch):
    import api.coaching_consent_routes as routes
    from sqlalchemy.exc import SQLAlchemyError

    c=mock_client;uid=c.test_user_id
    # Pre-0006 signup grant: preserve its real timestamp if a change succeeds.
    with SessionLocal.begin() as db:
        user=db.get(User,uid)
        user.llm_coaching_consent=True
        user.llm_coaching_consented_at=utcnow()
        user.llm_coaching_consent_version=VERSION
    before=c.get(URL).json()
    assert events(uid)==[]
    original=routes.add_consent_event
    staged=[]

    def fail_before_commit(db,user,**values):
        original(db,user,**values)
        db.flush()  # Exercise rollback after the writes reached the database.
        staged.append(values['source'])
        if values['source']=='profile':
            raise SQLAlchemyError('Synthetic history persistence failure')

    monkeypatch.setattr(routes,'add_consent_event',fail_before_commit)
    response=c.put(URL,json={'consent':False})
    assert response.status_code==503
    assert staged==['prior_record','profile']
    assert c.get(URL).json()==before
    assert events(uid)==[]  # Neither the snapshot nor withdrawal survives.
