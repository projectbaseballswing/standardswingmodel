# Swing Lab — GPT 생성·표시 점검

2026-12-02. 기준 `origin/main 8be99dbd18f416404f9c6affbcd8ee2b546ebd2e`.
작업: `swing-coaching-display-check`, `fix/coaching-display-audit`. 기존 worktree는 그대로 유지한다.

## 확인된 원인과 확인 범위

| 단계 | 확인한 사실 | 영향 |
|---|---|---|
| 환경 파일 | `api/settings.py`는 실행 worktree 루트 `.env`만 읽고, 이미 설정된 프로세스 환경 변수를 덮어쓰지 않는다 | 다른 `swing-llm/.env`의 키는 서비스에 자동 연결되지 않는다 |
| 로컬 설정 | `standardswingmodel/.env`는 키 없음·생성 비활성화. `swing-llm/.env`는 키 있음·생성 비활성화. 최종 검수 worktree에는 `.env` 없음 | 키 존재와 실제 생성 활성화는 서로 다른 조건이다. 이번 점검에서 키 값은 출력·복사하지 않았다 |
| 실제 배포 서버 | 배포 서버 환경 변수, 실행 프로세스의 키, 운영 분석 행을 조회하지 않았다 | 특정 운영 분석 건의 실패 원인·계정 상태는 아직 확정할 수 없다. 로컬 파일만으로 배포 상태를 단정하지 않는다 |
| SDK | 기존 `standardswingmodel/.venv`에는 OpenAI SDK 없음. `swing-llm/.venv`에는 있음 | 실제 서비스가 어느 Python으로 실행됐는지 확인해야 한다. 이번에는 설치하지 않았다 |
| 생성 허용 | `api/jobs.py::_attach_overall_coaching`은 `coaching_enabled`와 키가 모두 있을 때만 호출 | 기본값은 꺼짐. 기존 기록을 조회하거나 키를 나중에 설정하는 것만으로 재생성하지 않는다 |
| Mock 경로 | `complete_mock()`는 샘플 결과만 저장한다. `compare_features()`도 영상 코칭 생성 단계를 지나지 않는다 | `SWING_MOCK=1` 업로드를 실제 GPT 생성 시험으로 해석하면 안 된다 |
| 범위 | 실제 영상 `_run_video()`는 종합+부위를 먼저 생성한다. `full`이면 종합 후보가 있을 때 관절+구간을 별도로 생성 | 현재 `full`은 최대 2번의 생성 요청이다. `overall`에 관절·구간 GPT가 없는 것은 표시 버그가 아니다 |
| 동의 | `User`, 가입/로그인 스키마·라우터, migration, Flutter에서 LLM 동의 필드·검사 없음 | 최신 main 기준으로 기존 계정의 ‘동의 누락’ 가설은 뒷받침되지 않는다. 별도 미병합/배포 코드가 있다면 그 버전 확인이 필요하다 |
| 승인 | 생성 성공도 `_coaching_review.status=review_required` 또는 `blocked`로 저장. 자동 승인 없음 | 설정만 켜도 즉시 GPT 코칭이 보이는 구조가 아니다 |
| 승인 도구 | `approve_review()` 함수만 있고 운영 검토 화면·인증된 승인 API·감사 저장 도구는 없음 | 검토 권한·동시 갱신·감사 기록을 갖춘 승인 경로 준비가 필요하다. 상태 문자열 수동 변경은 해결책이 아니다 |
| Flutter 선택 오류 | 기존 `_mapReport()`는 비교 가능하면 무조건 `/comparison`의 코칭을 선택 | 비교 코칭이 없어도 현재 분석의 승인된 코칭이 사라졌다. 이번에 최소 수정 |
| 갱신 | 종합은 조회 시 스냅샷이며 기존 관절·구간 polling은 `coaching.extended_status`를 본다. 실제 진행 정보는 비공개 envelope에 있다 | 검토 대기 중 자동 반영을 보장하지 않는다. 승인 후 목록에서 분석을 다시 열어야 한다. 무제한 polling이나 미승인 후보 공개를 추가하지 않았다 |

실제 API 접근 여부·모델 사용 권한·시간 초과·응답 품질은 이번 오프라인 검사로 확인할 수 없다. 두 생성 함수의 현재 timeout은 30초, SDK 자동 재시도는 0회다. 모델·timeout·프롬프트는 수정하지 않았다.

## 저장과 공개 경로

`영상 업로드 → JobManager._run_video → generate_coaching(review_sink) → capture_review → Swing.result['_coaching_review'] → public_result/public_coaching → FeedbackRepository → Flutter`

- 종합 후보를 비공개 JSON에 저장한 뒤 분석 완료 상태를 저장한다. `full` 확장은 이후 병합 저장하여 다른 3D·비교 쓰기를 보존한다.
- 원래 `result.coaching`은 `null`로 저장한다. API 응답에서만 검토 완료 후보를 공개한다.
- 보고서·후보·사용자·분석 ID·정책 버전·승인 기록 검증이 모두 맞아야 표시된다. 확장 후보가 바뀌면 이전 승인은 무효다.
- `/comparison` GET은 GPT 생성 API가 아니다. 승인된 비교 캐시가 있을 때만 비교 코칭을 반환한다.
- 새 계정과 기존 계정의 생성 조건은 같다. 과거 분석에 생성/검토 기록이 없으면 `not_generated`이며, 회원 재가입으로 해결할 문제가 아니다.

| 공개 상태 / 사유 | 본문 | 사용자 안내 |
|---|---|---|
| `generation_failed / generation_disabled` | `coaching=null`, rules | 현재는 분석 결과를 바탕으로 기본 피드백을 제공해요. |
| `generation_failed / not_configured`, `not_generated` | `coaching=null`, rules | 현재는 기본 피드백을 제공하고 있어요. |
| `generation_failed / generation_failed` | `coaching=null`, rules | AI 코칭을 불러오지 못해 기본 피드백을 제공해요. |
| `review_required` | `coaching=null`, rules | 사람 검토 필요 안내 |
| `blocked` | `coaching=null`, rules | 검증 조건 미충족 안내 |
| `approved / human_review_completed` | 승인된 후보, openai | GPT 코칭 · 검토 완료 + 비교 기준 표시 |

저신뢰·측정 불가 항목은 승인된 묶음이 있더라도 기존 품질 필터로 기본 안내를 사용한다. 출처는 승인된 실제 표시 문장 기준이다.

## 최소 수정

1. 승인된 비교 코칭이 실제로 있을 때만 우선 선택한다. 없거나 잘못된 응답이면 **별도로 승인된 현재 분석 코칭**을 유지한다. 둘 다 미승인이면 기존 규칙 안내를 유지한다.
2. ‘기준 스윙과 비교한 코칭’ / ‘이전 스윙과 비교한 코칭’을 구분한다. 점수 증감이 보인다고 기준 대비 코칭을 이전 대비 생성 결과라고 설명하지 않는다.
3. 종합·관절·구간에 공통 상태 안내를 표시한다. 개별 관절·구간의 기본 설명/GPT 출처 표시는 유지한다. 승인 메타데이터만 있고 품질 필터로 본문을 숨긴 경우에도 GPT가 표시됐다고 안내하지 않는다.
4. GPT 카드 안의 규칙 기반 ‘잘한 점’, 부위 요약, 구간 요약의 출처를 문장 단위로 구분한다. GPT 승인 헤더 때문에 기본 설명까지 GPT 문장으로 보이지 않게 한다.

백엔드 승인·검증 코드, 공개 API 계약, 생성 조건·비용 정책, 프롬프트, 점수 및 모델 파일은 수정하지 않았다. 동의 DB migration이나 계정 자동 동의 처리도 추가하지 않았다.

## 로컬 검증

저장된 `analysis_sample.json` 측정값을 사용하고 코칭만 명확히 `[합성 테스트]`로 작성했다. 가짜 provider 응답을 기존 생성 함수에 주입한 뒤 실제 비공개 저장·승인 함수·인증 조회를 검증했다. 합성 승인은 실제 GPT A/B나 운영 사용자 코칭의 승인이 아니다.

| 검증 | 결과 |
|---|---|
| 생성 조건·비공개 저장·승인·조회 관련 백엔드 | 59 통과. 가짜 provider에서 overall 1회/full 2회 경로를 확인. 실제 OpenAI 요청 0회 |
| 전체 백엔드 | 348 통과, 16 제외. 저장·인증·소유권·삭제·3D·비교·승인·출력 정책 회귀 포함 |
| Flutter analyze | 최종 서비스 코드 통과 |
| Flutter 전체 테스트 | 최종 코드 367 통과, 6 제외 |
| Web release | 최종 코드 빌드 성공. 독립 로컬 API `9046`을 바라보는 일반 `main.dart` release 빌드 |
| Chrome + 로컬 API | 48/48 통과. 로그인, 11개 공개 상태, 비로그인 401, 같은 계약 비교, 5상태의 종합·관절·구간 이동 및 출처 표시 확인. 실제 Flutter 캡처 25장 |
| 실제 저장 A/B | 읽기 전용 재검사: A blocked(구조 차단 1건), B review_required. 파일 SHA 동일, 승인 없음 |
| 보호 파일 | 설정·승인·정책·모델·API·원본 fixture·패키지 lock 등 13개 파일이 기준 main과 동일 |

백엔드 제외 16건: 새 worktree에 원본 `data/skeletons`를 복사하지 않아 실제 스켈레톤 기반 비교 12건과 이벤트 2건 제외, 운영 Supabase opt-in 1건 제외, Windows symlink 생성 권한 1건 제외. 실제 영상 재추론을 했다고 보고하지 않는다.

Flutter 제외 6건: 기존 P0/원본 모드 토글 테스트 3건은 기존 보류 상태, 웹 전용 Blob 테스트 3건은 VM 실행 대상이 아니다. 이번 작업에서 그 웹 전용 3건을 별도로 실행하지 않았으며 Chrome 코칭 화면 검증과 혼동하지 않는다. Android 실기기·새 영상 업로드→실제 추론→실제 GPT 생성은 미검증이다.

초기 검증 중 새 테스트의 사용하지 않는 import 경고 1건을 제거했다. 추가 출처 테스트 4건은 이전 부위 점수를 누락한 테스트 데이터 때문에 기존 품질 필터가 정상적으로 기본 설명을 선택해 실패했다. 비교 가능한 이전 부위 점수를 명시한 합성 데이터로 보완한 뒤 전체 367개가 통과했다. 저신뢰 필터를 느슨하게 하지 않았다.

Chrome 세부 관절 검사에서는 자동화가 예전 항목명을 찾거나 상위 접근성 영역을 클릭해 실패했다. 현재 ‘앞팔 팔꿈치’ 버튼을 고정 영상 아래로 스크롤한 뒤 클릭하도록 로컬 검사 도구만 수정했다. 최종 48개 확인은 모두 통과했고 JavaScript 런타임 예외는 없었다. 실제 캡처에서 관절 GPT 문구·기본 설명과 구간 GPT 문구·측정 설명이 분리되어 보이는 것을 확인했다.

로컬 미리보기는 `http://127.0.0.1:9048/`이며 5상태×5화면의 실제 Flutter 캡처와 접근성 텍스트를 제공한다. API `9046`, Flutter `9047`은 독립 SQLite와 합성 코칭 전용이다. 과거 시연 환경 `9036/9037`은 변경하지 않았다. 실제 저장 GPT B의 원문은 미리보기 앱에 넣지 않았다.

최종 HTTP 확인: 갤러리·Flutter·백엔드 health 모두 200, 갤러리에 연결된 캡처 25/25개 모두 200. 갤러리는 로그인 없이 캡처를 볼 수 있다. 앱의 별도 테스트 계정은 로컬에서만 사용했으며 암호를 문서에 공개하지 않는다.

증거: `.local/coaching-display/`의 `backend-all.log`, `flutter-all-final.log`, `flutter-analyze-verified.log`, `web-build-final.log`, `browser-checks.json`, `saved-gpt-policy-audit.json`, `protected-files.json`. 로컬 테스트 계정·DB·비밀번호 및 캡처는 서비스 배포 자료가 아니다.

주요 코드 위치: `api/settings.py:13,46`, `api/jobs.py:230,270,293,314,381`, `api/database.py:54`, `feedback/coaching_review.py:55,94,170,220`, `api/swings.py:201`, `frontend/lib/data/feedback_repository.dart:148,375`, `frontend/lib/models/feedback.dart:375,421`, `frontend/lib/widgets/coaching_status_note.dart`.

## 운영 적용 전 남은 일

1. 배포 서버의 Git SHA, Python 경로, 환경 변수 주입 방식과 Mock 여부를 운영자가 확인한다. 키 값 대신 인식 여부만 기록한다. 준비 없이 생성부터 켜지 않는다.
2. 사용자가 분석 정보를 외부 LLM으로 보내는 흐름에 대한 동의가 제품 요건이면 별도 설계한다. 목적·전송 항목·버전·시각·철회 및 기존 사용자 안내를 정하고, 기존 계정을 임의로 동의 처리하지 않는다. 현재 ‘동의 누락’은 코드의 차단 원인이 아니다.
3. 기존 `docs/coaching-review-lifecycle.md`의 검토자 권한, 검토 대상 해시/CAS, 짧은 트랜잭션, 승인·철회 감사 기록을 구현·검증한다. 유료 생성과 승인 공개는 별도 단계로 유지한다.
4. 별도 호출 승인 후 제한된 실제 영상 1건으로 모델 접근·지연·요금·출력 검사→사람 검토→공개 응답→세 화면을 확인한다. `full`의 2요청 비용도 명시한다.
5. 승인 후 재조회 UX와 공개 가능한 진행 상태를 별도 검토한다. 이번에는 기존 화면을 재진입해 최신 승인 결과를 확인하며 기존 기록 자동 재생성은 하지 않는다.

## 변경 파일

- `frontend/lib/data/feedback_repository.dart`
- `frontend/lib/models/feedback.dart`
- `frontend/lib/widgets/coaching_status_note.dart`
- `frontend/lib/screens/overall_feedback_screen.dart`
- `frontend/lib/screens/joint_analysis_screen.dart`
- `frontend/lib/screens/phase_feedback_screen.dart`
- `frontend/test/coaching_display_selection_test.dart`
- `tests/test_coaching_display_pipeline.py`
- 이 문서

`.local/coaching-display/`의 임시 SQLite, DPAPI 암호화된 로컬 전용 비밀번호, 화면 캡처·로그·브라우저 프로필·가짜 응답은 Git 제외 자료다. 기존 파일·원본 영상·DB는 변경하지 않았다. Commit·Push·PR·Merge 및 OpenAI·운영 Supabase 호출은 수행하지 않았다.
