"""OPENAI_COACHING_AUTO_APPROVE: 사람 검토 없이 생성 후보를 즉시 노출하는 경로.

모두 합성 데이터. OpenAI 요청·실계정·실제 사람 승인 없음. 생성은 mock 으로 대체한다.
"""
from unittest.mock import Mock

import api.jobs as jobs
from api.jobs import Job, JobManager
from feedback.coaching_review import PRIVATE_KEY, context_for, public_result
from tests.test_coaching_review import candidate, report


def _manager(auto_approve):
    manager = object.__new__(JobManager)
    manager.openai_api_key, manager.openai_model = 'offline-key', 'offline'
    manager.coaching_enabled = True
    manager.coaching_auto_approve = auto_approve
    # Consent gating is covered by its own suites; grant it here so these tests
    # exercise only the auto-approve path (synthetic owner has no DB consent row).
    manager._has_coaching_consent = lambda job: True
    return manager


def _generate_sink(r, *, review_sink, **kwargs):
    review_sink.update(candidate=candidate(), validation={})
    return None


def test_auto_approve_publishes_generated_coaching(monkeypatch):
    monkeypatch.setattr(jobs, 'generate_coaching', Mock(side_effect=_generate_sink))
    job = Job('auto', {}, status='done', user_id='owner', result=report())
    _manager(True)._attach_overall_coaching(job)

    assert job.result[PRIVATE_KEY]['status'] == 'approved'
    public = public_result(job.result, context=context_for('auto', 'owner'))
    assert public['coaching']['overall_summary'] == candidate()['overall_summary']
    assert public['coaching_review']['source'] == 'openai'
    assert public['coaching_review']['display_allowed'] is True


def test_without_auto_approve_stays_pending_for_human_review(monkeypatch):
    monkeypatch.setattr(jobs, 'generate_coaching', Mock(side_effect=_generate_sink))
    job = Job('manual', {}, status='done', user_id='owner', result=report())
    _manager(False)._attach_overall_coaching(job)

    assert job.result[PRIVATE_KEY]['status'] == 'review_required'
    public = public_result(job.result, context=context_for('manual', 'owner'))
    assert public['coaching'] is None
    assert public['coaching_review']['source'] == 'rules'


def test_auto_approve_default_is_off():
    import inspect
    assert inspect.signature(JobManager).parameters['coaching_auto_approve'].default is False
