# 기존 계정 GPT 코칭 동의 관리

2026-12-04 · `feat/signup-coaching-consent` 로컬 후속 작업

## 사용자 흐름

로그인 → 프로필 → **GPT 코칭 이용 동의**에서 상태를 확인한다. 미동의 계정은 안내문 확인 후 체크하고 동의할 수 있다. 동의한 계정은 확인창에서 철회할 수 있으며 다시 동의할 수도 있다. 회원가입을 다시 할 필요는 없다.

- 기본 체크는 꺼져 있다. 취소하면 서버 상태를 변경하지 않는다.
- 전송 정보: OpenAI에 전달하는 스윙 점수·관절/구간 측정값·측정 신뢰도 등 분석 요약. 원본 영상과 가입 정보는 코칭 요청에 넣지 않는다.
- 동의하지 않아도 규칙 기반 피드백은 이용할 수 있다.
- 동의 상태는 GPT 생성 활성화, API 키 설정, 결과 검토·승인과 별개다.
- 요청 중 중복 클릭을 막는다. 변경 실패나 타임아웃이면 상태를 다시 조회하도록 안내한다.
- 철회 후 남아 있는 시각은 **마지막 동의**로 표시한다.

## API 및 보안

`GET /api/me/coaching-consent`, `PUT /api/me/coaching-consent`를 추가했다. Bearer 토큰으로 인증한 본인만 접근한다. 대상 ID를 받는 API는 없다.

PUT 동의 요청은 `{"consent": true, "notice_version": "2026-12-03-v1"}`, 철회는 `{"consent": false}`다. 문자열/숫자 동의 값, 임의 사용자 ID·시각·상태 필드, query를 통한 대상 지정은 거부한다. 시각은 서버 UTC로 기록한다. 같은 상태를 반복 요청해도 동의 시각은 갱신하지 않는다.

응답에는 `consent`, `state`, `consented_at`, `consent_version`, `current_version`을 제공한다. 응답은 `Cache-Control: no-store`다.

| 상태 | 의미 | 생성 자격 |
|---|---|---|
| `not_granted` | 미동의 또는 철회 | 없음 |
| `renewal_required` | 저장된 동의 버전이 오래됐거나 필수 시각이 없음 | 재동의 전 없음 |
| `granted` | 현재 버전의 유효한 동의 | 다른 생성 조건도 충족해야 함 |

서버 안내문 버전과 앱이 보여 주는 안내문 버전이 다르면 앱의 동의 버튼을 막는다. 철회는 계속 허용한다. 안내문을 바꿀 때에는 서버/앱 버전을 함께 갱신해야 한다.

## 철회와 기존 코칭

기존 `api/jobs.py`의 동의 재검사를 유지했다. 종합 GPT 요청과 후속 관절·구간 요청 직전에 DB의 동의 상태·버전·시각을 확인한다. 철회 후 다음 검사에서 GPT 호출을 차단하며, 동의 조회 실패도 차단으로 처리한다.

이미 외부로 전송됐거나 동의 검사를 통과해 전송 중인 요청은 취소하지 못한다. 동의 확인과 외부 HTTP 전송은 원자적 연산이 아니므로 이를 실시간 취소 보장으로 설명하지 않는다.

철회는 기존 분석·영상·코칭을 삭제하지 않는다. 기존 승인 코칭의 조회·표시도 기존 정책을 유지한다. 미승인 결과의 비공개와 규칙 기반 폴백을 바꾸지 않았다. 기존 결과까지 숨기거나 삭제하는 정책은 이번 작업에서 채택하지 않았다.

## DB 변경 및 적용 준비

기존 `0005`의 users 동의 필드를 유지하며 `0006`은 `coaching_consent_events` 이력 테이블만 추가한다. 신규 가입 동의는 `signup`, 프로필 변경은 `profile`로 기록한다. `0006` 이전 동의는 첫 변경 때 저장된 원래 시각·버전을 `prior_record`로 보존한다. 존재하지 않는 과거 사건이나 시각을 생성하지 않는다.

상태와 이력은 한 트랜잭션에서 저장한다. PostgreSQL에서는 사용자 행을 잠그고 인증 때 읽은 ORM 상태를 다시 읽어 동시 요청을 직렬화한다. 이력 테이블은 RLS를 활성화하고 `anon`/`authenticated`에 직접 권한을 부여하지 않는다. 실제 API용 DB 역할의 권한은 배포 환경에서 확인해야 한다.

배포 시 `0004 → 0005 → 0006` 순서를 확인하고 **새 코드 가동 전에 migration을 적용**해야 한다. 이번 작업에서는 운영 DB에 적용하지 않았다. DB 백업·승인 후 적용하며, 적용 전 읽기/쓰기 권한과 잠금 영향을 격리 PostgreSQL에서 확인해야 한다.

롤백은 이전 서버 버전 복귀를 우선한다. `0006 → 0005` downgrade는 현재 users 동의 필드와 분석을 보존하지만 이력 테이블을 삭제하므로, 이력 내보내기/백업과 승인이 선행되어야 한다. 단순 앱 롤백을 위해 이력을 삭제할 필요는 없다.

## 변경 파일 (이번 후속 작업)

- 서버: `api/coaching_consent_routes.py`, `api/coaching_consent.py`, `api/database.py`, `api/register.py`, `api/main.py`
- Flutter: `frontend/lib/api/auth_api.dart`, `frontend/lib/screens/profile_screen.dart`, `frontend/lib/widgets/coaching_consent_card.dart`
- Migration: `migrations/versions/0006_coaching_consent_history.py`
- 테스트: `tests/test_profile_coaching_consent.py`, `tests/test_migrations.py`, `frontend/test/profile_coaching_consent_test.dart`
- 문서: 이 파일

기존 회원가입 동의·GPT 화면 표시 수정은 같은 미커밋 worktree에 이미 있던 변경이다. 이번 작업 전 patch와 새 파일 사본은 `.local/profile-consent/before/`에 보관했다. 원래 `0005`와 기존 검증 자료는 보존했다.

## 검증

최종 실행 결과는 아래에 기재한다. 모든 테스트는 로컬 합성 계정·격리 DB를 사용하며 실제 GPT 생성이나 운영 계정 변경이 아니다.

- 관련 백엔드 114개 통과(기존 실행 113개 + 저장 실패 롤백 1개): 동의/철회/재동의, 가입 기록, 구버전, 타인 접근, 입력 위조, 생성 중간 철회, 승인 코칭 보존, migration 포함. 이력 INSERT와 사용자 상태 UPDATE가 flush된 뒤 오류가 나도 둘 다 롤백됨을 확인했다.
- SQLite migration upgrade/downgrade 및 데이터 보존, PostgreSQL용 offline SQL 생성 검증 통과.
- PostgreSQL 실제 실행은 미검증: Windows/WSL에 PostgreSQL·Docker 실행 환경이 없고 추가 설치는 하지 않았다. 행 잠금과 RLS 실동작은 운영 적용 전 별도로 확인해야 한다.
- Flutter analyze: 문제 없음. 전체 테스트 382개 통과, 기존 skip 6개. 제외 항목은 현재 UI에서 보류된 3D 모드 토글 테스트 3개와 VM에서 실행할 수 없는 웹 전용 영상/Blob 테스트 3개다. 동의 프로필 테스트 9개와 기존 회원가입 테스트 5개는 별도 집중 실행에서도 통과했다.
- Web build 통과. 첫 빌드는 상대 출력 경로의 셰이더 파일 쓰기 오류로 실패했으며 같은 폴더의 절대 경로 지정으로 해결했다. 기존 `frontend/build/web` 시연 빌드는 보존했다.
- 실제 Chrome UI 검증 17항목 통과: 일반 로그인, 기존 미동의 조회, 동의/철회 취소, 명시적 체크, 동의/철회/재동의 실제 PUT 및 DB 이력, 재로그인 후 상태 유지, 런타임 예외 없음. 화면 7장을 저장했다.
- 앱의 기존 세션은 메모리에만 존재해 새로고침 시 재로그인이 필요하다. 초기 검증 도구의 로그인 유지 가정을 수정하여 일반 로그인 후 서버 상태를 다시 확인했다. 로그인/세션 정책은 변경하지 않았다.
- 추가 Chrome 자동 테스트 실행(`swing_upload_test.dart`, 프로필/회원가입 테스트)은 브라우저 초기화에서 멈춰 중단했다. Flutter 테스트 서버의 `/canvaskit/chromium/canvaskit.js`와 `.wasm`이 404였으며 테스트 본문에 도달하지 않았다. 현재 SDK 테스트 서버의 로컬 CanvasKit 경로 처리가 문제이고 SDK는 수정하지 않았다. 따라서 VM에서 제외된 웹 전용 3개는 이번 실행에서도 미검증이다. 위 실제 앱 Chrome 17항목 검증과 구분한다. 나머지 3개 skip은 기존 3D 토글 보류 때문이다.
- Android 실기기는 이번 작업에서 검증하지 않았다.

## 로컬 결과 확인

- 화면 갤러리: <http://127.0.0.1:9055/>
- Flutter 앱: <http://127.0.0.1:9054/>
- 격리 FastAPI: <http://127.0.0.1:9053>
- 로그·스크린샷·합성 DB·암호화 테스트 자격정보는 `.local/profile-consent/`에만 저장되며 Git 대상이 아니다.

앱은 별도의 로컬 테스트 계정으로 가입하여 확인할 수 있다. 기존 운영 계정과 연결되지 않는다. 서버가 종료됐다면 저장소 루트에서 기존 Python으로 `.local/profile-consent/preview_server.py`를 실행하고, 다른 터미널에서 `python -m http.server 9054 --bind 127.0.0.1 --directory .local/profile-consent/web` 및 `python -m http.server 9055 --bind 127.0.0.1 --directory .local/profile-consent/gallery`를 실행한다. 이때 Python 경로는 `C:\Users\DO\project\team\standardswingmodel\.venv\Scripts\python.exe`다. 각각의 터미널에서 Ctrl+C로 종료한다.

실제 OpenAI API 호출, 운영 Supabase 접근, 모델/점수/프롬프트 수정, Git commit/push/PR/병합은 수행하지 않았다.
