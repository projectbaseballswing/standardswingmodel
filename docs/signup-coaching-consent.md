# 회원가입 GPT 코칭 선택 동의

2026-12-03 · 기준 main `8be99dbd18f416404f9c6affbcd8ee2b546ebd2e`

작업 공간: `swing-signup-coaching-consent`, 브랜치: `feat/signup-coaching-consent`.
이전 `swing-coaching-display-check`의 표시 수정은 별도 패치로 가져왔으며 원본 worktree와 검증 자료는 변경하지 않았다. 이전 점검 문서 `coaching-display-audit.md`는 동의 기능 추가 전 상태를 설명한다.

## 사용자 흐름

회원가입 비밀번호 입력 아래에 **[선택] GPT 코칭 이용 및 분석 정보 전송 동의**를 추가했다.

- 기본 체크는 해제되어 있다. 동의하지 않아도 가입·로그인·점수·기본 피드백을 이용한다.
- `전송 정보 확인`을 펼치면 OpenAI에 보내는 분석 요약의 종류와 생성 후 검토 조건을 볼 수 있다.
- 동의해도 생성 설정을 자동으로 켜지 않고 GPT 응답을 자동 승인하지 않는다.
- 가입 중에는 선택과 제출 버튼을 잠가 중복 요청·선택 변경을 방지한다.
- 회원가입 실패 시 입력과 선택을 유지한다. 오래된 안내문으로 동의하면 새 안내를 확인하도록 요청한다.

코칭 입력의 현재 allowlist는 점수·관절/구간 측정값·측정 신뢰도·비교 근거다. 가입 ID·이메일·닉네임·비밀번호 및 원본 영상은 현재 `build_evidence_input` 호출에 전달하지 않는다. 외부 처리의 실제 운영 고지문은 배포 정책과 일치하는지 운영자가 확인해야 한다.

## API와 저장

기존 `POST /api/register`에 아래 선택 필드만 추가했다. 기존 가입 응답과 로그인 응답은 유지한다.

| 요청 | 동작 |
|---|---|
| 필드 생략 / `llm_coaching_consent=false` | 미동의 가입. 기존 앱 요청과 호환 |
| `llm_coaching_consent=true`, `llm_coaching_consent_version=2026-12-03-v1` | 명시 동의 저장 |
| true지만 버전 누락/불일치 | 422, 가입하지 않음 |
| 문자열 `"true"` / 숫자 1 / 임의 동의 시각 | 422, 가입하지 않음 |
| 기존 계정의 가입 요청 재전송 | 중복 응답, 기존 동의 변경 없음 |

`users`에 `llm_coaching_consent`(기본 false), `llm_coaching_consented_at`(서버 UTC 시각), `llm_coaching_consent_version`을 저장한다. 미동의는 시각·버전이 null이다. 기존 계정은 migration 후 false/null/null이며 자동 동의하지 않는다.

## 생성·승인 조건

`서버 생성 활성화 + API 키 설정 + 본인 계정의 현재 버전 동의 → 생성 가능 → 기존 검증 → 사람 승인 → 공개`

- 종합 생성 직전 사용자 DB를 확인한다. 영상 요청에 임의 동의 플래그를 넣어도 사용하지 않는다.
- `full`의 관절·구간 생성 직전에도 다시 확인한다. 이 모드는 기존과 같이 최대 두 요청이다.
- 동의 조회 실패·계정 없음·구버전·시각 누락은 생성하지 않는다. 점수·분석 성공 상태는 유지한다.
- 공개 상태 enum은 그대로 두고 `reason=consent_required`를 추가했다. API와 Flutter는 같은 fixture로 검증한다.
- 사용자 문구: **GPT 코칭 이용 동의가 확인되지 않아 기본 피드백을 제공해요.**
- 동의는 외부 생성 허용 조건이다. 후보 검증, 승인 해시, 접근 권한, `display_allowed` 정책을 바꾸지 않는다. 기존 승인된 결과의 공개/보존 정책도 변경하지 않았다.
- 이번에는 가입 시 선택만 구현했다. 기존 계정의 동의 요청, 동의 변경·철회 화면/API는 별도 후속 작업이다. 이를 위해 재가입하거나 기존 계정을 복제하지 않는다.

## DB 적용 순서와 롤백

새 migration `0005_signup_coaching_consent.py`는 `0004`에 연결된다. **운영 DB에는 미적용**이며 로컬 신규 SQLite와 임시 DB에서만 upgrade/downgrade를 검증한다.

1. 운영 반영 전 기존 백업 절차와 동의 정보의 운영 고지·변경 정책을 검토한다.
2. DB 변경 승인 후 migration `0005`를 먼저 적용한다. 그 뒤 백엔드, 마지막으로 Flutter를 배포한다.
3. 새 ORM은 동의 열을 읽으므로 `0004` DB에 새 백엔드를 먼저 배포하면 회원 조회가 실패한다. 새 Flutter를 구버전 API에 먼저 연결해도 추가 필드 때문에 가입이 422로 실패한다.
4. 롤백은 이전 앱/백엔드부터 되돌린다. `0005→0004`는 계정·점수·영상·3D를 삭제하지 않지만 새 동의 메타데이터를 제거하므로 필요한 기록을 보존한 뒤 별도로 결정한다.

이 문서는 운영 migration 실행 승인이 아니다. 실제 API 키·DB 주소·회원 정보를 복사하지 않았다.

## 검증 기록

검증 로그와 브라우저 캡처는 Git에서 제외된 `.local/signup-consent/`에 둔다. 실제 OpenAI 호출 0회, 운영 Supabase 접근 0회다. 생성 테스트는 가짜 provider 응답만 사용한다.

초기 backend 실행의 migration 6건은 Windows 임시 폴더 접근 권한 때문에 실행되지 않았다. workspace 내부의 고유 `--basetemp`로 재실행하여 migration 7건이 통과했다. 기존 임시 폴더는 삭제하지 않았다.

초기 Flutter 테스트에서는 동의 카드의 `DecoratedBox`가 ListTile의 Material 잉크를 가리는 assertion을 발견했다. Material 배경으로 수정한 뒤 관련 테스트 23개가 통과했다. 동의/미동의 가입, 오래된 버전 오류, 제출 중 선택 잠금, API 사유·화면 표시와 기존 승인 차단을 포함한다.

| 최종 검증 | 결과 |
|---|---|
| 관련 백엔드 | 146 통과. 가입·로그인·동의 저장·생성 차단·승인·migration·분석 조회·목록·3D 접근 권한 포함 |
| Flutter analyze | 통과 |
| Flutter 전체 테스트 | 373 통과, 기존 6건 제외 |
| Web build | 일반 `main.dart` release 빌드 성공. 로컬 API `9050` 연결 |
| Chrome 실제 조작 | 15/15 통과. 미체크 기본값, 안내문 펼치기, 명시 선택, 동의·미동의 가입·DB 저장·로그인·로그아웃 |
| 보호 파일 | 기존 설정·인증·점수 모델·GPT 프롬프트/검증·원본 fixture·패키지 lock 등 14개가 기준 main과 동일 |

백엔드 전체 suite를 이번에 재실행한 것은 아니며 위의 관련 11개 파일을 실행했다. 기존 Starlette/httpx 사용 중단 예정 경고 1건은 유지했고 패키지를 변경하지 않았다. Flutter 제외 6건은 기존 P0/원본 토글 3건과 VM에서 제외되는 웹 전용 Blob 3건이다. 웹 전용 Blob 3건은 이번에 별도 실행하지 않았다. 실제 GPT 생성, 운영 DB migration, Android 실기기는 이번 검증 범위가 아니다.

첫 Chrome 자동화는 로그인 버튼의 좌표 클릭이 실행되지 않아 대기 시간 초과가 발생했다. 실제 버튼의 접근성 click으로 검사 도구만 수정한 뒤 최종 15건 모두 통과했다. 실패 중 만들어진 로컬 합성 계정도 삭제하지 않았다. 실제 화면과 API·SQLite 저장 상태를 확인했으며 앱 로그인 코드는 수정하지 않았다.

## 주요 변경 파일

- 동의 계약·저장: `api/coaching_consent.py`, `api/register.py`, `api/database.py`
- 생성 직전 동의 검사: `api/jobs.py`
- 동의 미확인 상태 안내: `feedback/coaching_review.py`, `frontend/lib/models/feedback.dart`, 공유 notice fixture
- 가입 UI·전송: `frontend/lib/screens/signup_screen.dart`, `frontend/lib/api/auth_api.dart`
- DB 변경: `migrations/versions/0005_signup_coaching_consent.py`
- 신규 테스트: `tests/test_signup_coaching_consent.py`, `frontend/test/signup_coaching_consent_test.dart`
- 기존 가입·migration·코칭 lifecycle 테스트는 새 명시 동의 조건에 맞춰 보완했다. 이전 표시 수정의 관련 테스트도 유지한다.

## 로컬 화면

- Flutter: `http://127.0.0.1:9051/` → 회원가입
- 격리 FastAPI: `http://127.0.0.1:9050/api/health`
- 캡처 갤러리: `http://127.0.0.1:9052/`

이 서버는 새 `.local/signup-consent/preview.db`와 로컬 Storage만 사용한다. 네트워크를 loopback으로 제한하고 생성 플래그·키를 비운 실행기다. 새 테스트 계정의 암호·Bearer 토큰은 결과 파일에 기록하지 않는다. 기존 시연 서버와 프로필은 유지한다.

Commit·Push·PR·Merge는 수행하지 않았다. 모델 0.2 계산·피처, 프롬프트, GPT 우선순위 및 승인 규칙은 변경하지 않았다.
