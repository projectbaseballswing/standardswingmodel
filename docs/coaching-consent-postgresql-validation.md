# PR #96 — PostgreSQL 최종 검증 준비

2026-12-05 · `feat/signup-coaching-consent` · PR HEAD `94bb421c17fdabacea6a70967267cd834754893f`

## GitHub Actions 검증 추가

로컬 설치 없이 실제 PostgreSQL 검증을 실행하도록 `.github/workflows/swing-integration.yml`에 `postgres-consent` job을 추가했다. 기존 Backend·Flutter/Web job은 유지한다. PR #96은 Draft로 유지하며 이 job의 결과만으로 운영 배포를 승인하지 않는다.

- Ubuntu runner + 공식 `postgres:16` 서비스, `127.0.0.1:55432`에만 포트 연결.
- 서비스 전용 합성 계정/DB/비밀번호를 사용하고 저장소 secrets, 운영 주소, Supabase 자격정보는 참조하지 않는다.
- `POSTGRES_INITDB_ARGS=--set=cluster_name=swing-consent-pr96-isolated`로 서버 생성 시 격리 마커를 설정한다. Docker create 옵션에 PostgreSQL 서버 인자를 섞지 않는다.
- 기존 엄격한 주소·빈 클러스터·역할 확인을 그대로 사용한다. 실제 연결 실패나 다른 서버/DB이면 실패하며 SQLite 또는 skip으로 대체하지 않는다.
- PostgreSQL suite 15개를 실제 실행하고 JUnit만 `consent-postgres-results` artifact로 7일 보관한다. DB 파일·영상·자격정보는 artifact에 포함하지 않는다.
- 기존 Backend job이 안전가드 테스트 19개도 함께 실행한다.
- 일반 non-owner 역할의 거부와 별도로, 동일 probe에 트랜잭션 안에서만 BYPASSRLS를 부여해 허용 차이를 검사한 후 rollback한다. 서비스 migration이나 일반 사용자 권한은 완화하지 않는다.

실행 결과는 [PR #96 Checks](https://github.com/projectbaseballswing/standardswingmodel/pull/96/checks)에서 해당 HEAD의 세 job을 확인한다. 문법 검사·수집 성공과 실제 job 성공을 구분한다. GitHub runner 이외 로컬 패키지 설치는 수행하지 않았다.

구성 근거: [GitHub PostgreSQL 서비스 가이드](https://docs.github.com/en/actions/tutorials/use-containerized-services/create-postgresql-service-containers), [PostgreSQL 16 initdb 설정](https://www.postgresql.org/docs/16/app-initdb.html).

## 로컬 검증 기록 (Actions 도입 전)

**실제 PostgreSQL migration·동시성·RLS 검증은 미실행이다. PR은 Draft로 유지한다.**

Windows PATH·설치 위치·레지스트리·기존 portable 파일과 WSL Ubuntu 24.04를 확인했지만 PostgreSQL 서버 또는 Docker/Podman 실행 환경을 찾지 못했다. 패키지 설치·다운로드, DB 서버 시작, 운영 Supabase 접속, 실제 GPT 호출은 하지 않았다. 로컬 환경 조사 기록은 `.local/consent-postgres-final/environment-audit-20261205.json`에 보존했다.

GitHub Actions 실행 [47332335166](https://github.com/projectbaseballswing/standardswingmodel/actions/runs/47332335166)의 `backend`, `flutter-web`은 모두 성공이다. 웹 전용 Blob 테스트도 해당 CI에서 성공했다. **이 CI 성공은 PostgreSQL 실행을 의미하지 않는다.** 기존 `tests/conftest.py`는 `DATABASE_URL`을 SQLite로 바꾸므로 해당 테스트에 PG 주소만 넣어서는 PostgreSQL 검증이 되지 않는다.

이번에는 서비스 코드·migration·승인 정책을 바꾸지 않고 별도 검증 코드와 절차를 준비했다. 아래 PostgreSQL suite의 결과를 얻기 전에는 배포 준비 완료로 판단하지 않는다.

이번 로컬 실행 결과:

- 주소·환경 안전가드 단위 테스트 **19개 통과**.
- 주소 누락과 비-loopback 주소의 별도 실행 **2건 모두 DB 연결 전 차단**(의도한 pytest exit 1).
- PostgreSQL 테스트 **15개 수집 성공**, Python 파일 6개 문법 확인. **15개 실행 통과를 뜻하지 않는다.**
- 기존 추적 소스의 Git diff 없음. 신규 문서·검증 코드 8파일만 미추적 상태이며 `.local` 증거는 Git 제외.

실행 요약은 `.local/consent-postgres-final/validation-summary-20261205.json`에 저장했다. 서비스 코드를 수정하지 않았으므로 이번에 Flutter 전체 테스트/빌드를 반복하지 않았으며, 위 GitHub 실행의 성공 결과를 재확인했다.

## 별도 검증 코드

`validation/consent_postgres/`는 기존 SQLite fixture와 분리했다. 반드시 아래의 `--confcutdir` 명령으로 단독 실행한다. 운영 `.env`를 읽지 않으며 `DATABASE_URL`도 입력으로 사용하지 않는다.

| 파일 | 실제 PostgreSQL에서 확인할 내용 |
|---|---|
| `safety.py`, `conftest.py` | 명시적 loopback 주소·전용 사용자·DB·cluster_name 확인, 기존 데이터/역할이 있는 클러스터 거부, `.env`/외부 HTTP 차단 |
| `test_01_consent.py` | 0004→0005→0006, 기존 합성 회원·Swing·pose_3d·로컬 객체 해시 보존, 기존 회원 false 기본값, 가입/동의/철회/재동의/구버전/타인 접근 차단 |
| `test_02_roles.py` | anon/authenticated의 유효 ACL, RLS default deny, 일반 테이블 소유자와 non-owner 서버 역할 차이 |
| `test_03_concurrency.py` | 실제 API 동시 요청과 `pg_blocking_pids()` 연결, 동의→철회 최종 상태, 중복 동의 이력 1건 |
| `test_04_rollback.py` | 0006→0005→0004에서 동의 정보 손실 범위, 기존 회원·분석·3D·로컬 객체 보존 |

`tests/test_consent_postgres_safety.py`는 주소 검증만 하는 네트워크 없는 단위 테스트다. 이것의 통과나 PostgreSQL suite의 `--collect-only` 성공을 실제 PostgreSQL 검증으로 기록하면 안 된다.

합성 회원과 점수 77.3의 고정 리포트, 영상·3D를 대신하는 작은 합성 파일만 사용한다. 실제 스윙 재분석·원격 Storage·기존 사용자 데이터는 사용하지 않는다. fixture는 실제 로그인·가입·동의 API 라우터와 DB 세션을 사용하지만 분석 worker를 시작하지 않는다. GPT 생성은 비활성화하고 키를 비우며, 생성 자격 재조회 함수까지만 검사한다.

## 팀원 실행 조건

- 별도 개발 PC의 **로컬 Docker**와 이미 확보된 `postgres:16` 이미지, 프로젝트 Python 의존성이 필요하다. 이 문서는 설치/다운로드를 수행하지 않는다.
- PostgreSQL 16을 기준 환경으로 선택했다. 운영 DB 버전과 역할 설정이 확인된 것은 아니다. 운영과 같은 주 버전에서의 별도 검증도 필요하다.
- 로컬 전용 포트 `127.0.0.1:55432`를 사용한다. 포트 포워딩·터널·원격 Docker context를 사용하지 않는다.
- 기존 컨테이너·DB·볼륨을 재사용하지 않는다. 빈 schema뿐 아니라 클러스터 DB 목록과 역할 목록도 검사한다. 실패 시 자동 DROP/reset/retry하지 않는다.
- 아래 실행으로 만들어진 컨테이너에는 합성 자료만 들어간다. 실패한 자료도 남기므로 재실행은 새 suffix와 새 클러스터에서 진행한다.

### PowerShell 실행 예시

먼저 PR #96 브랜치의 이 검증 파일들을 포함한 작업 디렉터리로 이동한다. 현재 로컬 경로 예시는 다음과 같다. 비밀번호·DSN은 출력하거나 보고서에 붙이지 않는다.

```powershell
Set-Location C:\Users\DO\project\team\swing-signup-coaching-consent
$pgPython = 'C:\Users\DO\project\team\standardswingmodel\.venv\Scripts\python.exe'

# 기존 설치 확인만 한다. 설치/다운로드 또는 원격 Docker는 허용하지 않는다.
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT) { throw 'Docker 환경 override를 별도 확인하세요.' }
$pgDockerEndpoint = docker context inspect --format '{{.Endpoints.docker.Host}}'
if ($LASTEXITCODE -ne 0 -or $pgDockerEndpoint -notmatch '^(npipe://|unix://)') {
    throw '로컬 Docker context가 필요합니다.'
}
docker image inspect postgres:16 --format '{{.Id}}'
if ($LASTEXITCODE -ne 0) { throw '기존 postgres:16 이미지가 없습니다. 자동 다운로드하지 않습니다.' }
if (Get-NetTCPConnection -LocalPort 55432 -State Listen -ErrorAction SilentlyContinue) {
    throw '55432 포트를 사용 중입니다. 기존 프로세스를 종료하거나 재사용하지 마세요.'
}

$pgSuffix = [guid]::NewGuid().ToString('N').Substring(0, 8)
$pgContainer = "swing-consent-pr96-$pgSuffix"
$pgDatabase = "consent_pr96_$pgSuffix"
$pgPassword = [guid]::NewGuid().ToString('N')
$pgRun = Join-Path (Get-Location) ".local\consent-pg-run-$pgSuffix"
if (Test-Path -LiteralPath $pgRun) { throw '새 결과 경로가 필요합니다.' }
New-Item -ItemType Directory -Path $pgRun | Out-Null
$pgSavedEnv = @{}
foreach ($pgName in @('POSTGRES_PASSWORD', 'CONSENT_PG_TEST_URL', 'CONSENT_PG_CONFIRM')) {
    $pgSavedEnv[$pgName] = [Environment]::GetEnvironmentVariable($pgName, 'Process')
}
try {
    $env:POSTGRES_PASSWORD = $pgPassword
    docker run --detach --pull=never --name $pgContainer `
        --env POSTGRES_USER=consent_pr96_admin --env POSTGRES_PASSWORD `
        --env "POSTGRES_DB=$pgDatabase" --publish 127.0.0.1:55432:5432 `
        --tmpfs /var/lib/postgresql/data postgres:16 `
        -c cluster_name=swing-consent-pr96-isolated
    if ($LASTEXITCODE -ne 0) { throw '새 격리 컨테이너 시작 실패' }
    $pgReady = $false
    for ($pgAttempt = 0; $pgAttempt -lt 30; $pgAttempt++) {
        docker exec $pgContainer pg_isready -U consent_pr96_admin -d $pgDatabase | Out-Null
        if ($LASTEXITCODE -eq 0) { $pgReady = $true; break }
        Start-Sleep -Seconds 1
    }
    if (-not $pgReady) { throw 'PostgreSQL 준비 실패. 자동 재시도하지 않습니다.' }
    $env:CONSENT_PG_TEST_URL = "postgresql+psycopg://consent_pr96_admin:${pgPassword}@127.0.0.1:55432/$pgDatabase"
    $env:CONSENT_PG_CONFIRM = 'isolated-only'
    & $pgPython -m pytest validation/consent_postgres `
        --confcutdir validation/consent_postgres -q -x `
        "--basetemp=$pgRun\temp" "--junitxml=$pgRun\junit.xml" `
        2>&1 | Tee-Object -FilePath "$pgRun\pytest.txt"
    $pgTestExit = $LASTEXITCODE
    if ($pgTestExit -ne 0) { throw '검증 실패. 실패 지점과 격리 자료를 보존하고 조사하세요.' }
}
finally {
    foreach ($pgName in $pgSavedEnv.Keys) {
        [Environment]::SetEnvironmentVariable($pgName, $pgSavedEnv[$pgName], 'Process')
    }
    $pgPassword = $null
}
```

`--basetemp`는 pytest가 정리할 수 있는 위치이므로 반드시 위처럼 **새로운 결과 경로** 안에 둔다. 기존 `.local` 자료를 지정하지 않는다. 컨테이너는 성공/실패와 관계없이 자동 종료·삭제하지 않는다. tmpfs 데이터는 컨테이너를 멈추면 사라지므로 필요한 합성 검증 결과를 확보한 후 **이번에 출력된 컨테이너 ID/이름을 확인하여 그것만** `docker stop`/`docker rm`한다. `docker prune`, 기존 volume 삭제, 전체 컨테이너 종료는 사용하지 않는다.

URL·마커 검사는 실수 방지 수단이며 관리자가 설정한 로컬 포트 터널까지 증명하지 않는다. 담당자는 새 로컬 컨테이너와 포트 매핑도 확인해야 한다. 테스트는 `PGHOSTADDR`, `PGSERVICE`, `PGOPTIONS` 등 libpq 환경 override를 자식 프로세스 안에서 제거하고 hostaddr를 loopback으로 고정한다.

## 통과 체크리스트

- [ ] PostgreSQL suite가 실제 실행되어 15개 통과, 실패·skip 없음 (`--collect-only` 제외)
- [ ] 0004 seed 이후 0005·0006 각각 기존 두 회원의 기본 컬럼·Swing·pose_3d 전체 행과 합성 파일 SHA-256 불변
- [ ] 기존 회원은 false/null/null, 0005에서 이미 동의한 별도 합성 회원의 값도 0006에서 유지
- [ ] 기존/신규 동의·철회·재동의 시 서버 시각/현재 버전·이력이 일치
- [ ] 비로그인 401, 대상 query 400, 임의 사용자/시각 필드 422, 타인 경로 404
- [ ] 구버전은 renewal_required, 재동의 전 생성 자격 없음, 철회 후 자격 없음
- [ ] 동시 동의→철회와 중복 동의 모두 실제 PostgreSQL blocker PID를 확인
- [ ] anon/authenticated CRUD·TRUNCATE 권한 없음; 자동 부여한 default privileges도 0006에서 회수
- [ ] SELECT/INSERT를 부여한 non-owner probe도 RLS 때문에 0행/42501; owner API 역할은 정상 동작
- [ ] downgrade 0005에서 이력만 소실, 0004에서 현재 동의 필드도 소실; 회원/분석/3D/파일은 보존
- [ ] 실제 서버와 같은 **비운영** DB 역할·schema·PostgreSQL 주 버전에서도 권한 적합성 확인

## RLS와 서버 역할의 배포 조건

`0006_coaching_consent_history.py`는 RLS를 활성화하고 anon/authenticated의 직접 권한을 회수하지만 ALLOW 정책이나 FORCE RLS는 만들지 않는다. PostgreSQL에서는 정책이 없는 일반 역할은 기본 거부되고, 테이블 소유자는 보통 RLS를 우회한다. TRUNCATE는 RLS 대상이 아니므로 별도로 ACL을 확인한다. [PostgreSQL RLS 문서](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)

따라서 테스트는 superuser나 BYPASSRLS가 없는 **일반 테이블 소유자**로 API를 실행한다. 별도 일반 non-owner 역할은 GRANT만으로 동의 이력을 저장할 수 없음을 기대 결과로 검사한다. 운영 연결이 어느 역할인지는 접속하지 않았으므로 미확인이다. 해당 조건이 다르면 배포를 보류하고 서버 전용 권한 설계를 별도로 검토해야 한다. 운영 역할에 BYPASSRLS를 임의로 추가하지 않는다.

이력의 append-only는 현재 API 구현 규약이다. 테이블 소유자의 UPDATE/DELETE까지 DB에서 강제로 금지한 설계는 아니다. 사용자 API는 이력 임의 수정·다른 사용자 대상 지정을 제공하지 않는다. CI의 접근 차단 테스트와 실제 PostgreSQL 역할 검증을 구분한다.

동시성 테스트는 `SELECT ... FOR UPDATE`가 실제 대기 중임을 `pg_stat_activity` 및 `pg_blocking_pids()`로 확인하며 시간 지연만으로 통과시키지 않는다. [PostgreSQL 잠금 문서](https://www.postgresql.org/docs/current/explicit-locking.html)

## 배포 순서와 롤백 재검토

1. **모든 기존 백엔드/worker의 GPT 생성 비활성화와 재시작·작업 정리**를 먼저 한다. 환경 파일 변경만으로 이미 실행 중인 프로세스의 설정이 바뀌지는 않는다.
2. 위 격리 PostgreSQL 검증을 완료하고, 별도 승인된 배포 절차에서 사용자·분석·기존 동의 데이터 백업과 복원 방법을 준비한다. 이번 작업에서는 운영 접속/백업/DDL을 수행하지 않았다.
3. DB `0004 → 0005 → 0006`을 먼저 적용한다. 0005 없이 새 User ORM을 쓰면 로그인부터 실패할 수 있고, 0006 없이 새 동의 가입/변경을 하면 이력 저장이 실패한다.
4. 새 백엔드를 배포하고 본인 동의 API·권한을 검사한 뒤 새 Flutter를 배포한다. 새 Flutter의 가입 필드는 구 백엔드 `extra=forbid`에 의해 422가 날 수 있다. 구 Flutter→새 백엔드는 기존 payload를 false로 처리하지만 동의 UI/신규 사유 안내가 없다.
5. 생성 활성화는 별도 결정이다. 동의만으로 GPT 호출이나 공개가 허용되지 않으며 미승인 응답은 계속 기본 피드백으로 표시한다.

롤백은 **GPT 비활성화를 확인한 뒤 스키마·이력을 유지하고 백엔드/Flutter를 호환되는 이전 릴리스로 함께 되돌리는 방법**을 우선한다. 동의 게이트 없는 구 백엔드에 키·활성화 설정을 남기면 미동의 생성 위험이 있다.

DB downgrade는 현재 새 API를 먼저 중지한 후 별도 백업/승인하에서만 고려한다. `0006→0005`는 이력 테이블을 삭제하고, `0005→0004`는 현재 동의 여부/시각/버전을 삭제한다. 재-upgrade만으로 소실된 동의 정보가 복구되지 않는다. 기존 계정을 자동 동의시키는 복구는 하지 않는다. 이 문서의 검증은 합성 DB의 downgrade까지이며 실제 백업 복원·운영 배포 시험은 아니다.

철회는 이후 생성 직전 재검사를 차단하지만, 검사 직후 이미 전송된 요청을 취소하지는 못한다. 기존 승인 코칭의 저장·표시는 자동 삭제/변경하지 않는다. 안내문 버전 변경 시 서버·Flutter를 함께 배포하고 구버전 동의는 재동의를 요구한다.

## 로컬 준비 단계의 변경 기록

처음 준비한 범위는 `validation/consent_postgres/`, `tests/test_consent_postgres_safety.py`, 이 문서의 8파일이며 당시 미커밋으로 보존했다. 이후 사용자 승인에 따라 workflow를 더해 PR #96 브랜치에 반영한다. 기존 서비스·migration·Flutter·점수 모델·승인 정책·다른 worktree·검증 갤러리는 수정하지 않는다. 실제 비밀번호·키·DB·영상·실행 로그는 Git 대상에서 제외한다. CI의 공개 합성 비밀번호는 해당 일회성 서비스에서만 사용한다.
