"""Synthetic provider responses through real generation, review and HTTP paths."""
from copy import deepcopy
from unittest.mock import Mock

import pytest

from api.database import SessionLocal, Swing, User
from api.jobs import Job, JobManager
from api.database import utcnow
from api.coaching_consent import LLM_COACHING_CONSENT_VERSION
from feedback.coaching_review import PRIVATE_KEY, approve_review, context_for, report_fingerprint
from tests.test_coaching_review import report, candidate, seed


@pytest.mark.parametrize('scope', ['overall', 'full'])
def test_fake_provider_persists_private_then_exact_synthetic_approval_displays(mock_client, monkeypatch, scope):
    import feedback.llm_coach as llm
    r=report()
    before=report_fingerprint(r)
    identifier=seed(mock_client, r)
    with SessionLocal.begin() as db:
        user=db.get(User,mock_client.test_user_id)
        user.llm_coaching_consent=True
        user.llm_coaching_consented_at=utcnow()
        user.llm_coaching_consent_version=LLM_COACHING_CONSENT_VERSION
    ctx=context_for(identifier, mock_client.test_user_id)
    extension={'joints':[{'key':'lead_elbow_angle','comment':'합성 테스트: 원본에서 팔꿈치를 확인합니다.'}],
               'phases':[{'key':'swing','card_line':'합성 테스트: 스윙 구간',
                          'comment':'합성 테스트: 측정값을 확인합니다.',
                          'tip':'합성 테스트: 일반 연습 제안이며 효과는 확인되지 않았습니다.'}]}
    provider=Mock(side_effect=[candidate(), extension])
    monkeypatch.setattr(llm, '_call_openai', provider)
    manager=object.__new__(JobManager)
    manager.coaching_enabled=True
    manager.openai_api_key='synthetic-not-a-real-key'
    manager.openai_model='offline-fake-provider'
    job=Job(identifier, {}, user_id=mock_client.test_user_id, result=deepcopy(r), status='done')
    manager._attach_overall_coaching(job)
    if scope=='full': manager._attach_extended_coaching(job)
    manager._merge_save_coaching(job)
    assert provider.call_count == (2 if scope=='full' else 1)
    with SessionLocal() as db:
        saved=deepcopy(db.get(Swing,identifier).result)
    assert saved[PRIVATE_KEY]['status']=='review_required'
    assert saved[PRIVATE_KEY]['scope']==scope
    assert report_fingerprint(saved)==before
    hidden=mock_client.get('/api/analyses/'+identifier+'?include_series=true').json()['result']
    assert hidden['coaching'] is None
    assert hidden['coaching_review']['display_allowed'] is False
    assert PRIVATE_KEY not in hidden
    # Synthetic operator test only, never approval of saved GPT A/B responses.
    saved[PRIVATE_KEY]=approve_review(saved,saved[PRIVATE_KEY],context=ctx,
        reviewer_id='synthetic-reviewer',note='Synthetic display contract test, not production approval.',
        expected_candidate_sha256=saved[PRIVATE_KEY]['candidate_sha256'])
    with SessionLocal.begin() as db: db.get(Swing,identifier).result=saved
    shown=mock_client.get('/api/analyses/'+identifier+'?include_series=true').json()['result']
    assert shown['coaching']['overall_summary']==candidate()['overall_summary']
    assert shown['coaching_review']['display_allowed'] is True
    # API schema adds optional defaults; compare the same serialized contract.
    assert PRIVATE_KEY not in shown
    assert report_fingerprint(shown)==report_fingerprint(hidden)
    if scope=='full':
        assert shown['coaching']['joints']==extension['joints']
        assert shown['coaching']['phases']==extension['phases']
    # Candidate changes cannot inherit the old approval.
    saved[PRIVATE_KEY]['candidate']['overall_coach']='Unreviewed replacement'
    with SessionLocal.begin() as db: db.get(Swing,identifier).result=saved
    changed=mock_client.get('/api/analyses/'+identifier).json()['result']
    assert changed['coaching'] is None
    assert changed['coaching_review']['reason']=='candidate_changed'


def test_signup_consent_extends_existing_account_schema():
    assert set(User.__table__.columns.keys())=={'id','email','nickname','password_hash','created_at',
        'llm_coaching_consent','llm_coaching_consented_at','llm_coaching_consent_version'}
