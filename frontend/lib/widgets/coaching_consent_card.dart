import 'package:flutter/material.dart';

import '../api/auth_api.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';

// 이용 조건 안내문. 의미는 안내문 버전(AuthApi.coachingConsentVersion)과 같고 문체만 격식체.
const coachingConsentDisclosure =
    '스윙 점수, 관절·구간 측정값, 측정 신뢰도 등 분석 요약을 OpenAI에 전송하여 코칭 문장을 생성합니다.\n\n'
    '원본 영상과 가입 정보(아이디·이메일·닉네임·비밀번호)는 코칭 요청에 포함하지 않습니다.\n\n'
    '동의하지 않아도 기본 피드백을 이용할 수 있습니다. 동의하더라도 GPT 코칭이 즉시 제공되지는 않습니다. '
    '생성 기능이 제공되고 검토가 완료된 경우에만 표시합니다.';

class CoachingConsentCard extends StatefulWidget {
  const CoachingConsentCard({super.key, required this.api});
  final AuthApi api;

  @override
  State<CoachingConsentCard> createState() => _CoachingConsentCardState();
}

class _CoachingConsentCardState extends State<CoachingConsentCard> {
  CoachingConsent? _consent;
  bool _busy = true;
  bool _confirming = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!Session.instance.isLoggedIn) {
      setState(() {
        _error = '동의 상태를 확인하려면 로그인해주세요.';
        _busy = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.fetchCoachingConsent();
      if (mounted) setState(() => _consent = result);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _consent = null;
          _error = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(bool consent) async {
    if (_busy ||
        _confirming ||
        _consent == null ||
        (consent && !_consent!.noticeMatches)) {
      return;
    }
    // Lock the profile controls while the confirmation is open as well.
    setState(() => _confirming = true);
    bool checked = false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(consent ? 'GPT 코칭 이용 동의' : 'GPT 코칭 동의를 철회할까요?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  consent
                      ? coachingConsentDisclosure
                      : '철회하면 이후 GPT 생성 요청을 보내지 않고 기본 피드백을 제공해요. '
                            '이미 전송된 요청은 취소할 수 없어요.\n\n'
                            '기존 코칭과 분석 기록은 삭제하지 않으며 기존 검토·승인·표시 정책을 유지해요.',
                ),
                if (consent)
                  CheckboxListTile(
                    key: const Key('profile-consent-confirm-check'),
                    contentPadding: EdgeInsets.zero,
                    value: checked,
                    controlAffinity: ListTileControlAffinity.leading,
                    onChanged: (value) => update(() => checked = value == true),
                    title: const Text('위 내용을 확인하고 동의합니다.'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              key: const Key('profile-consent-confirm-submit'),
              onPressed: consent && !checked
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(consent ? '동의하고 저장' : '철회하기'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _confirming = false);
    if (accepted != true) {
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await widget.api.updateCoachingConsent(consent: consent);
      if (mounted) {
        setState(() {
          _consent = result;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      // A timed-out write may already have succeeded. Don't show stale consent
      // as authoritative or allow another mutation until a fresh GET succeeds.
      if (mounted) {
        setState(() {
          _consent = null;
          _error = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _timeLabel(DateTime value) {
    final time = value.toLocal();
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${time.year}.${pad(time.month)}.${pad(time.day)} ${pad(time.hour)}:${pad(time.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final value = _consent;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'GPT 코칭 이용 동의',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (_busy)
              const LinearProgressIndicator(
                key: Key('profile-consent-loading'),
              ),
            if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: AppColors.error)),
              TextButton(
                onPressed: _busy ? null : _load,
                child: const Text('동의 상태 다시 조회'),
              ),
            ],
            if (value != null) ...[
              Text(switch (value.state) {
                'granted' => '동의함',
                'renewal_required' =>
                  '새 안내문 확인 필요 · 재동의 전에는 새 GPT 코칭을 생성하지 않아요.',
                _ => '동의하지 않음 · 기본 피드백을 이용할 수 있어요.',
              }, key: const Key('profile-consent-status')),
              if (value.consentedAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '마지막 동의: ${_timeLabel(value.consentedAt!)}\n안내문 버전: ${value.consentVersion}',
                    style: const TextStyle(fontSize: 12, color: AppColors.hint),
                  ),
                ),
              if (!value.noticeMatches)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    '안내문이 변경되었습니다. 최신 앱에서 내용을 확인한 뒤 다시 동의해주세요. 동의 철회는 지금도 가능해요.',
                  ),
                ),
              const ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('전송 정보와 이용 조건 확인', style: TextStyle(fontSize: 13)),
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text(coachingConsentDisclosure),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!value.consent)
                    FilledButton(
                      key: const Key('profile-consent-agree'),
                      onPressed: _busy || _confirming || !value.noticeMatches
                          ? null
                          : () => _confirm(true),
                      child: Text(
                        value.state == 'renewal_required' ? '다시 동의하기' : '동의하기',
                      ),
                    ),
                  if (value.canWithdraw)
                    OutlinedButton(
                      key: const Key('profile-consent-withdraw'),
                      onPressed: _busy || _confirming
                          ? null
                          : () => _confirm(false),
                      child: const Text('동의 철회'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
