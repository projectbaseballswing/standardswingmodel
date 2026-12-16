<p align="center">
  <img src="frontend/assets/icon/app_icon.png" alt="SwingLab 로고" width="180">
</p>

# SwingLab · standardswingmodel

> 스마트폰으로 찍은 타격 영상 하나로, 프로 타자 약 800개 스윙에서 만든 기준 모델과 내 스윙을 비교해
> 관절별·구간별 점수와 교정 피드백을 돌려주는 야구 스윙 분석 서비스입니다.

Flutter 앱(영상 촬영·결과 화면), FastAPI 서버(업로드·작업 큐·저장), Python 분석 모듈
(타자 검출 → 포즈 추정 → LSTM 이벤트 검출 → 기준 모델 비교 → 점수·코칭)이 한 레포에 들어 있습니다.

**졸업 책자**: [SWINGLAB 프로젝트 책자 보기](https://projectbaseballswing.github.io/booklet/)

## 목차

1. [무엇을 하나요](#무엇을-하나요)
2. [앱 화면 설명](#앱-화면-설명)
3. [시스템 구조](#시스템-구조)
4. [기술 스택](#기술-스택)
5. [분석 파이프라인 (model 0.2)](#분석-파이프라인-model-02)
6. [점수 계산](#점수-계산)
7. [검증 결과](#검증-결과)
8. [v1.0 → v2.0: 왜 바꿨나](#v10--v20-왜-바꿨나)
9. [디렉터리 구조](#디렉터리-구조)
10. [실행 방법](#실행-방법)
11. [API 요약](#api-요약)
12. [테스트와 CI](#테스트와-ci)
13. [한계와 다음 과제](#한계와-다음-과제)
14. [팀원 소개](#팀원-소개)

---

## 무엇을 하나요

| 단계 | 사용자가 하는 일 | 서비스가 돌려주는 것 |
|---|---|---|
| **Record** | 앱에서 스윙을 촬영하거나 갤러리에서 고르고, 좌타/우타를 선택 | 스윙 기록을 달력·목록으로 보관 |
| **Compare** | 업로드 후 결과 대기 | 프로 기준 대비 종합 점수, 관절별 비교, 구간별(스트라이드 → 팔로우스루) 비교, 속도 지표 |
| **Improve** | 결과 확인 | AI 코치 문장(문제 → 원인 → 교정 → 추천 훈련), 종합 피드백 화면 안의 3D 스윙 보기, 스윙 점수 추이 |

## 앱 화면 설명

앱은 하단 탭 3개(기록 · 추이 · 프로필)로 나뉘고, 스윙 하나를 열면 종합 피드백 → 관절별 분석 / 구간별 피드백 순서로 내려가며 볼 수 있어요. 아래 순서는 최종 발표의 기능 시연(F1–F5)을 따랐고, 화면은 현재 앱(PR #104 기준)이에요.

### F1. 스윙 촬영 · 스윙 기록

스윙을 찍거나 영상을 올리면, 분석 결과가 날짜별로 쌓여요.

1. 영상을 촬영하거나 불러온 뒤 좌타 / 우타를 골라 분석을 요청해요. 분석은 서버에서 백그라운드로 돌아가요.
2. 지난 스윙은 달력에서 날짜별로 보고, 목록 보기로도 바꿀 수 있어요.
3. 각 기록의 상태가 `분석 중` → `분석 완료 · 점수`로 바뀌어요.

<table>
  <tr>
    <td align="center"><img src="docs/images/app/01-swing-list.png" alt="스윙 기록 (달력)" width="220"><br><sub>스윙 기록 (달력)</sub></td>
  </tr>
</table>

### F2. 종합 피드백

프로 기준 모델과 비교한 점수 하나와, 지난번 스윙보다 무엇이 달라졌는지를 보여줘요.

1. 100점 만점의 전체 스윙 점수와 신뢰도. 자세 점수(70%)와 속도 점수(30%)를 따로 보여줘요.
2. 지난 스윙 대비 개선된 부분 / 개선이 필요한 부분 / 유지된 부분.
3. 속도와 타이밍: 손 속도, 골반 회전 속도, 어깨 회전 속도를 기준과 비교해요.
4. 내 스윙 영상과 3D 스윙을 나란히 놓고, 바를 움직이면 두 화면이 같은 시점으로 함께 움직여요.

**AI 코치의 한마디**: 주요 강점 · 우선 개선점 · 다음에 볼 곳(세부 분석 정보)을 짧게 정리해 줘요.

<table>
  <tr>
    <td align="center"><img src="docs/images/app/02-overall-feedback.png" alt="종합 피드백 · 3D 스윙" width="220"><br><sub>종합 피드백 · 3D 스윙</sub></td>
    <td align="center"><img src="docs/images/app/03-ai-coach.png" alt="AI 코치의 한마디" width="220"><br><sub>AI 코치의 한마디</sub></td>
  </tr>
</table>

### F3. 관절별 분석

부위를 골라 들어가면, 어느 각도가 기준과 다른지 정확히 볼 수 있어요.

1. 오른팔 · 왼팔 · 몸통 · 오른다리 · 왼다리마다 점수와 상태(잘함 / 개선 필요 / 측정 확인 필요).
2. 앞팔 팔꿈치 각도처럼 부위 안의 세부 항목을 기준과 비교하고, 점수를 깎은 비중을 막대로 보여줘요.
3. 세부 항목을 누르면 스윙 단계별 각도 변화를 기준 평균(±편차 밴드)과 내 측정값으로 겹쳐 보여주고, 그래프의 세로선을 움직이면 영상도 그 시점으로 이동해요.

**AI 코치의 한마디**: 관절 그래프가 보여주는 내용을 무엇이 아쉬운지 · 왜 그럴까요 · 이렇게 고쳐봐요 · 추천 훈련 4단으로 풀어 줘요.

<table>
  <tr>
    <td align="center"><img src="docs/images/app/04-joint-analysis.png" alt="관절별 분석" width="220"><br><sub>관절별 분석</sub></td>
    <td align="center"><img src="docs/images/app/05-joint-graph.png" alt="단계별 각도 그래프" width="220"><br><sub>단계별 각도 그래프</sub></td>
    <td align="center"><img src="docs/images/app/06-joint-coaching.png" alt="관절별 코칭" width="220"><br><sub>관절별 코칭</sub></td>
  </tr>
</table>

### F4. 구간별 피드백

스트라이드 · 착지 후 준비 · 스윙 · 팔로우스루 4구간마다 점수를 보여줘요.

1. 구간별 점수와 한 줄 요약.
2. 구간을 고르면 그 구간에서 기준과 가장 많이 다른 관절(주요 관절 차이)을 보여줘요.
3. 착지 · 스윙 시작 · 팔로우 끝 같은 주요 동작 시점을 임팩트 기준(ms)으로 보여줘요.

**AI 코치의 한마디**: 구간마다 눈에 띄는 점과 이렇게 해보세요를 알려줘요.

<table>
  <tr>
    <td align="center"><img src="docs/images/app/07-phase-feedback.png" alt="구간별 피드백" width="220"><br><sub>구간별 피드백</sub></td>
  </tr>
</table>

### F5. 스윙 추이

시간이 지나며 점수가 어떻게 바뀌는지 볼 수 있어요.

1. 최근 1주 · 최근 1개월 · 전체 기간으로 종합 점수 추이와 분석 기록 수, 평균 점수, 첫 기록 대비 변화를 보여줘요.
2. 그래프의 점(하루 평균 점수)을 누르면 그날의 기록이 아래에 나오고, 거기서 해당 분석을 열 수 있어요.

<table>
  <tr>
    <td align="center"><img src="docs/images/app/08-swing-trend.png" alt="스윙 추이" width="220"><br><sub>스윙 추이</sub></td>
  </tr>
</table>

## 시스템 구조

![시스템 구조: 모바일 앱, 백엔드 서버, AI 분석 모델](docs/images/system-architecture.png)

- 분석은 오래 걸리므로 `POST /api/analyses`는 작업만 등록하고 `202`를 돌려줍니다.
  앱은 `GET /api/analyses/{id}`를 polling 해서 결과를 받습니다.
- YOLO 추적기(`model.track(persist=True)`)가 모델 객체에 상태를 저장하기 때문에 워커는 1개로 고정합니다(`api/jobs.py`).
- 업로드 소유자는 서버가 검증한 로그인 토큰(`Authorization: Bearer`)으로 결정합니다.

## 기술 스택

| 영역 | 사용 기술 |
|---|---|
| 모바일 앱 | Flutter(Dart SDK ^3.12, CI는 Flutter 3.44.9), go_router, camera, image_picker, video_player, three_js(3D 뷰어), flutter_secure_storage(로그인 세션 유지), Pretendard 폰트 |
| 백엔드 | Python 3.12, FastAPI, Uvicorn, SQLAlchemy 2, Alembic, psycopg 3, bcrypt |
| 저장소 | PostgreSQL(Supabase), Supabase Storage(private bucket, signed URL) |
| 영상·포즈 | OpenCV, Ultralytics YOLO(자체 라벨로 학습한 `weights/custom_yolo_model5.pt`), MediaPipe Pose Landmarker |
| 모델 | 양방향 LSTM 이벤트 검출(학습: PyTorch → 서버 추론: NumPy `.npz`), 프로 분포 기반 기준 모델(NumPy) |
| 코칭(선택) | OpenAI API, JSON 스키마로 출력 강제, 사용자 동의 + 검토 후 노출 |
| 테스트·CI | pytest, Flutter Test, GitHub Actions(백엔드 · Flutter web · 격리 PostgreSQL 3개 job) |

## 분석 파이프라인 (model 0.2)

```
영상 → ① 타자 검출 → ② 포즈 추정 → ③ 정규화 → ④ 이벤트 검출(LSTM) → ⑤ 구간 시간 정규화 → ⑥ 기준 모델 비교 → ⑦ 점수 → ⑧ AI 코칭
```

### ① 타자 검출 — OpenCV + YOLO

- OpenCV로 영상을 프레임으로 나누고, 자체 라벨(타자 · 타자가 아닌 사람 · 배트)로 학습한 YOLO로 타자를 찾습니다.
- 타자 후보가 여럿이면 다음 점수로 한 명을 고릅니다.

  ```
  score = 0.5 × 박스 면적 − 2.0 × 배트까지 거리 − 1.0 × 화면 중심에서 거리
  ```

- 타자 박스가 30프레임 이상 연속으로 비면 분석하지 않습니다(`feedback/pipeline.py`의 `MAX_MISSING_GAP`).

### ② 포즈 추정 — MediaPipe

- 타자 영역만 MediaPipe Pose Landmarker(`models/pose_landmarker.task`)에 넣습니다.
- 33개 랜드마크 중 분석에 쓰는 **12개 관절**(양쪽 어깨·팔꿈치·손목·골반·무릎·발목)만 남깁니다.
- **좌타자 영상은 좌우 반전**해서 우타자 방향으로 맞춥니다. 그래서 기준 모델은 하나만 씁니다(아래 ⑥ 참고).

### ③ 정규화

- 골반 중심을 원점으로, 몸통 길이를 1로 맞춰 체격 차이를 지웁니다.
- 관절 좌표에서 **16개 자세 피처**를 계산합니다(`feedback/swing_features.py`).

  | 부위 | 피처 |
  |---|---|
  | 앞팔 | `lead_elbow_angle`, `hand_x_from_shoulder`, `hand_y_from_shoulder` |
  | 뒷팔 | `rear_elbow_angle` |
  | 앞다리 | `lead_knee_angle`, `lead_ankle_x_from_hip`, `lead_ankle_y_from_hip` |
  | 뒷다리 | `rear_knee_angle` |
  | 몸통 | `torso_lean`, `shoulder_tilt`, `hip_tilt`, `shoulder_x_from_hip`, `shoulder_y_from_hip`, `shoulder_turn`, `hip_turn`, `hip_shoulder_separation` |

  앞(lead)은 투수 쪽, 뒤(rear)는 포수 쪽입니다.

### ④ 이벤트 검출 — 양방향 LSTM

스윙을 5개 이벤트로 나누고, 이벤트 사이를 4개 구간으로 봅니다.

![스윙 이벤트 5개와 구간 4개](docs/images/swing-events-phases.png)

그림의 '착지 후 준비'는 코드와 아래 점수 표에서 '트랜지션'으로 부릅니다.

| 단계 | 내용 |
|---|---|
| 입력 | 영상 전체 프레임의 12관절 좌표(자르지 않음) |
| 피처 | 골반 중심 원점, 몸통 길이 1 정규화 + 프레임 간 속도 |
| 모델 | 양방향 LSTM: 관절 시퀀스를 앞뒤로 모두 읽음 |
| 출력 | 프레임마다 5개 이벤트 각각일 확률 |
| 디코딩 | 순서 `앞발 들기 < 착지 ≤ 스윙 시작 < 임팩트 < 팔로우 끝`를 지키는 프레임 선택 |

- **학습**: 라벨 없는 영상 463개에 규칙 감지기 결과를 임시 정답으로 써서 사전 학습하고,
  사람이 찍은 라벨 111개로 미세 조정합니다(`scripts/train_event_lstm.py`).
- **서버 추론**: API 서버에는 PyTorch가 없습니다. 학습한 가중치를 `feedback/event_lstm.npz`로 내보내
  NumPy로 계산합니다(영상 1개 116프레임 기준 약 12ms). 가중치 파일이 없으면 규칙 감지기만 씁니다.
- **규칙과 합치기**: LSTM을 먼저 돌리고, LSTM이 정한 이벤트를 기준점으로 나머지 규칙 이벤트를 찾습니다.
  교차 검증 결과에 따라 앞발 들기는 규칙(LSTM 착지에서 거꾸로 탐색), 나머지는 LSTM 값을 씁니다.

### ⑤ 구간 시간 정규화

각 구간을 0~100%로 시간 정규화해 **구간마다 20개 지점**으로 다시 샘플링합니다(4구간 × 20지점).
영상에 담기지 않은 구간은 `available=false`로 내려가고, 있는 구간만 비교합니다.
구간 길이(템포)는 실제 ms로 따로 비교합니다.

### ⑥ 기준 모델 — 프로 분포

- 프로 스윙에서 구간 × 지점 × 피처마다 평균과 표준편차를 구한 분포 모델입니다(`data/reference_model.npz`, `scripts/build_reference_model.py`).
- 현재 모델: **`model_version 0.2.3`**, 프로 영상 890개 중 **805개 사용**(관절 결측 80개, 이벤트 순서 어긋남 5개 제외).
- 좌타·우타·통합 모델을 따로 만들어 비교한 결과 거의 겹쳤고 교차 평가 점수도 일관돼서, 좌타를 반전한 **통합 모델 하나**를 씁니다.
  유일하게 차이가 난 스트라이드 때 앞무릎 각도는 타석 방향이 아니라 원래 개인차가 큰 항목이었습니다.

## 점수 계산

### 1. 피처마다 프로 편차로 나누기

```
z = (사용자 값 − 프로 평균) / 프로 표준편차
```

같은 10° 차이도 프로들이 원래 넓게 퍼진 항목(예: 스트라이드 때 앞무릎 각도)에서는 작은 z가 됩니다.
개인차가 큰 항목은 자동으로 덜 감점됩니다.

### 2. 구간마다 가중치

| 구간 | 스트라이드 | 트랜지션 | 스윙 | 팔로우 |
|---|---|---|---|---|
| 가중치 | 0.3 | 0.6 | **1.0** | 0.3 |

```
distance = sqrt( Σ_p w_p · Σ(z_p²) / Σ_p w_p · N_p )     # N_p = 그 구간의 유효 z 개수
```

타격이 일어나는 스윙 구간을 기준으로, 준비 동작과 임팩트 이후 동작은 낮췄습니다.
스트라이드는 프로 영상에서도 검출 성공률이 가장 낮아(77%) 추가로 낮게 둡니다.
근거: [docs/scoring-phase-weights.md](docs/scoring-phase-weights.md)

### 3. 거리 → 점수

```
자세 점수 = 100 × 0.8 ^ ((distance / typical_distance) ^ 2)
```

`typical_distance`는 프로 스윙이 평균 곡선에서 떨어진 거리의 중앙값이고, 이 거리가 **80점**입니다.
프로 보통 거리의 1.5배는 약 60점, 2배는 약 41점입니다.

### 4. 종합 점수

```
종합 점수 = 0.7 × 자세 점수 + 0.3 × 속도 점수
```

속도 점수는 최대 손 속도(몸통 길이/초)로 계산하며, 프로 중앙값이 80점, 프로 상위 10%가 100점입니다.
자세 곡선은 시간 정규화돼 있어서 속도를 빼면 느리거나 거의 안 움직인 스윙도 높은 점수를 받기 때문에 넣었습니다.
착지 → 임팩트 사이에 골반과 어깨가 모두 열리지 않으면(팔로만 친 동작) 자세 점수 상한을 40점으로 둡니다.

### 5. AI 코칭 (선택 기능)

- 분석 결과(종합·부위·구간 점수와 근거)를 LLM에 넣고, `문제 → 원인 → 교정 → 추천 훈련` 4단 JSON만 돌려받도록 스키마로 강제합니다(`feedback/llm_coach.py`).
- 기본 범위(`OPENAI_COACHING_SCOPE=full`)에서는 종합·부위 코칭에 더해 관절별 해설과 구간별 한 줄·팁까지 생성합니다. `overall`로 낮추면 종합·부위만 만듭니다.
- **기준 흐름 해설**: "꼬임이 좋아요" 같은 막연한 말을 막으려고, 관절마다 스윙에서 하는 역할과 값이 커지고 작아질 때 몸이 어떻게 되는지를 사람이 쓴 고정 문장(`feedback/reference_guide.py`)으로 넣습니다. 구간마다 기준이 실제로 어떻게 변하는지는 기준 모델 숫자에서 계산합니다(`feedback/coaching_evidence.py`).
- 추론 강도는 기본 `low`(`OPENAI_REASONING_EFFORT`)입니다. 모델 기본값에서는 관절·구간 생성이 30초 안팎 걸렸고, `low`에서는 약 12~13초입니다.
- 기본값은 꺼짐(`OPENAI_COACHING_ENABLED=0`)입니다. 켜도 **사용자 동의**(`/api/me/coaching-consent`)와 **검토 저장소**가 준비돼야 생성하고, 검토 전 후보는 화면에 내보내지 않습니다. `OPENAI_COACHING_AUTO_APPROVE=1`이면 사람 검토 없이 생성 즉시 승인합니다(기본 꺼짐).
- 생성 실패나 비활성 상태에서는 기존 규칙 기반 문장을 씁니다.

## 검증 결과

**이벤트 검출 정확도** (±2프레임 이내 비율, 학습에 쓰지 않은 선수 30명 · 스윙 42개 고정 시험지)

| 이벤트 | 규칙 감지기 | LSTM |
|---|---|---|
| 앞발 들기 | 69% | 67% |
| 착지 | 67% | **83%** |
| 스윙 시작 | 55% | **86%** |
| 임팩트 | 74% | **100%** |
| 팔로우 끝 | 45% | 58% |

- 같은 선수의 다른 스윙이 학습에 섞이면 정확도가 부풀려지므로 시험지는 **선수 단위**로 떼어 고정했습니다(`data/event_test_split.json`).
- LSTM 도입 후 기준 모델에 쓸 수 있는 프로 스윙이 719개 → 801개로 늘었습니다(같은 890개 영상 기준, 이후 0.2.3 빌드에서 805개).
- 자세한 실험·교차 검증: [docs/lstm-event-model.md](docs/lstm-event-model.md)

## v1.0 → v2.0: 왜 바꿨나

| | v1.0 (1학기 · model 0.1) | v2.0 (2학기 최종 · model 0.2) |
|---|---|---|
| 정렬 | 임팩트 기준 80프레임 자르기 → DTW | **5개 이벤트로 4구간 분할**, 구간마다 20지점 |
| 기준 | LSTM 오토인코더로 대표 스윙 1개 선택 | 프로 분포(평균·표준편차) |
| 피처 | 프레임당 64개 | 지점당 16개 자세 피처 + 속도 지표 |
| 설명력 | 거리 하나 | 관절별 · 구간별 · 템포 · 속도 |

v1.0은 임팩트 한 점만 맞춰져서(DTW 보정이 80프레임 중 평균 1.4프레임) 구간이 다른 스윙끼리 섞이며 기준 스윙이 무너졌습니다.
v2.0은 동작 사건으로 구간을 나눠 같은 동작끼리 비교합니다. 응답 구조는 같고, 앱은 `model_version`으로 둘을 구분합니다.

## 디렉터리 구조

```
standardswingmodel/
├── api/                  FastAPI 앱 (진입점 api/main.py, 모든 경로 /api)
│   ├── analyses.py       업로드·결과·피드백 라우터
│   ├── jobs.py           분석 작업 저장소와 워커
│   ├── swings.py         회원별 스윙 목록·직전 스윙 비교
│   ├── pose3d.py         3D 표시 좌표
│   └── register.py · login.py · me.py · coaching_consent_routes.py
├── feedback/             분석 로직
│   ├── pipeline.py       영상 → 관절 좌표
│   ├── events.py · event_lstm.py   이벤트 검출(규칙 + LSTM)
│   ├── swing_features.py 16개 자세 피처
│   ├── reference_model.py · compare_v2.py   기준 모델 로딩 · 비교 · 점수
│   ├── llm_coach.py · coaching_*.py         LLM 코칭 · 정책 · 검토
│   └── pose3d*.py        3D 표시용 좌표 (점수에는 쓰지 않음)
├── modules/              v1.0 영상 처리·YOLO·LSTM 오토인코더 원본
├── scripts/              학습·기준 모델 빌드·라벨링·검증 스크립트
├── data/                 기준 모델(.npz), 이벤트 라벨, 시험 분할
├── weights/ · models/    YOLO 가중치, MediaPipe 모델
├── migrations/           Alembic DB 마이그레이션
├── frontend/             Flutter 앱 (lib/screens, lib/api, test)
├── tests/                pytest
├── validation/           격리 PostgreSQL 동의·권한 검증
└── docs/                 설계·검증 문서
```

## 실행 방법

> 처음 실행하는 팀원은 [DB·Storage 설정 안내](docs/backend-setup.md)를 먼저 확인하세요.
> 운영 DB 마이그레이션은 [영향·백업·롤백 계획](docs/swing-3d-migration.md)을 검토하고 승인받은 뒤 실행해야 합니다.
> 아래 개발 명령을 운영 DB에 바로 실행하지 마세요.

### 백엔드

```bash
python3.12 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt        # 실제 영상 분석까지 (mock만 쓸 때는 requirements-api.txt)
cp .env.example .env                   # 실제 DB/Storage 값은 .env에만 입력
alembic upgrade head                   # 서버 실행만으로 테이블을 만들지 않습니다
uvicorn api.main:app --port 8000       # 문서: http://127.0.0.1:8000/docs
```

Mock 모드(`SWING_MOCK=1`)는 모델 추론만 건너뛰고 DB와 Storage는 실제로 씁니다. 이때 분석 값은 실제 AI 결과가 아닙니다.

Windows PowerShell에서는 `.\.venv\Scripts\Activate.ps1`, `Copy-Item .env.example .env`, `$env:SWING_MOCK="1"`처럼 바꿔 실행합니다.

### 주요 환경 변수 (`.env.example`)

| 변수 | 설명 |
|---|---|
| `DATABASE_URL` | `postgresql+psycopg://...?sslmode=require` (Supabase) |
| `SWING_DATABASE_SCHEMA` | 기본 `public` |
| `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_STORAGE_BUCKET` | 원본 영상 private bucket |
| `SUPABASE_SIGNED_URL_SECONDS` | 영상 signed URL 만료(기본 900초) |
| `SWING_MOCK` | `1`이면 모델 추론 생략 |
| `SWING_MAX_UPLOAD_MB` | 업로드 상한(기본 200MB). 허용 확장자 mp4/mov/avi/mkv/m4v |
| `SWING_CORS_ORIGINS` | 배포 시 프론트 origin을 정확히 지정 |
| `OPENAI_API_KEY`, `OPENAI_COACHING_ENABLED`, `OPENAI_MODEL` | LLM 코칭(기본 꺼짐, 모델 기본 `gpt-6-luna`) |
| `OPENAI_COACHING_SCOPE` | `full`(기본, 관절·구간 해설 포함) 또는 `overall` |
| `OPENAI_REASONING_EFFORT` | 추론 강도 `none`/`low`/`medium`/`high` (기본 `low`) |
| `OPENAI_COACHING_AUTO_APPROVE` | `1`이면 검토 없이 자동 승인(기본 `0`) |

### Flutter 앱

```bash
cd frontend
flutter pub get --enforce-lockfile
flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000
flutter test --no-pub
flutter build web --no-pub
```

앱 쪽 응답 매핑과 표시 규칙은 [frontend/README.md](frontend/README.md)에 있습니다.

## API 요약

모든 경로는 `/api`로 시작하고, 보호 API는 `Authorization: Bearer <access_token>`이 필요합니다.

| 메서드 | 경로 | 설명 |
|---|---|---|
| POST | `/api/register` · `/api/login` · `/api/logout` | 회원가입 · 로그인 · 로그아웃 |
| POST | `/api/me` | 내 정보 |
| GET/PUT | `/api/me/coaching-consent` | LLM 코칭 동의 조회·변경 |
| POST | `/api/analyses` | 영상 업로드(`video`, `handedness`) → 작업 등록 (202) |
| GET | `/api/analyses/{id}` | 상태 + 전체 결과 |
| GET | `/api/analyses/{id}/overall` · `/joints` · `/phases` · `/speed` | 종합 · 관절별 · 구간별 · 속도 피드백 |
| GET | `/api/analyses/{id}/coaching` | AI 코칭 |
| GET | `/api/analyses/{id}/reference-motion` | 프로 대표 스켈레톤과 사용자 스켈레톤(시각화용) |
| GET | `/api/analyses/{id}/pose-3d` | 3D 표시 좌표 또는 생성 상태 |
| GET/DELETE | `/api/analyses/{id}/video` | 원본 영상 signed URL 발급 · 삭제 |
| GET | `/api/users/{user_id}/swings` | 스윙 기록 목록(달력·추이) |
| GET | `/api/users/{user_id}/analyses/{id}/comparison` | 직전 스윙과 비교 |

전체 스키마는 서버 실행 후 `/docs`(OpenAPI)에서 확인할 수 있습니다. 상세: [docs/api-guide.md](docs/api-guide.md)

## 테스트와 CI

```bash
python -m pytest tests -q        # 실제 Supabase 테스트는 기본으로 건너뜀
cd frontend && flutter test --no-pub
```

`main` 대상 PR과 push마다 GitHub Actions(`.github/workflows/swing-integration.yml`)가 세 job을 돌립니다.

| Job | 내용 |
|---|---|
| `backend` | API · 인증 · 마이그레이션 · 합성 포즈 기하 테스트 (원격 자격 증명·모델 추론 없음) |
| `flutter-web` | `flutter analyze`, `flutter test`, Chrome 전용 Blob 수명 테스트, web 빌드 |
| `postgres-consent` | 일회용 PostgreSQL 16 컨테이너에서 마이그레이션 · 동의 API · row lock · RLS 검증 |

## 한계와 다음 과제

- 속도는 몸통 길이/초 기준 상대속도이고 km/h가 아닙니다.
- 스트라이드는 가장 불안정한 구간입니다(프로 검출 성공률 77%).
- 팔로우 끝 검출 정확도가 아직 낮습니다(45~58%).
- 배트 각도와 궤적은 분석에 넣지 않았습니다.
- 앞발 들기 검출은 LSTM으로 나아지지 않았습니다(69% → 67%).
- 30fps에서 스윙 구간은 중앙값 4프레임이라, 짧은 구간의 템포는 수치만 보여주고 판정은 보류합니다.

## 팀원 소개

팀 **도재정** · 컴퓨터공학과 졸업프로젝트 (AIML Application Project 2)
· 기간 2026.03.02 – 2026.11.25 · 지도교수 박준철 교수님

<table align="center">
<tr>
<td align="center" width="220">
<a href="https://github.com/3405000"><img src="https://github.com/3405000.png" alt="오재은" width="100" /></a><br />
<b>오재은</b> (팀장)<br />
<a href="https://github.com/3405000">@3405000</a><br /><br />
<sub>V2 기준 모델 설계<br />YOLO 객체 감지<br />백엔드 API<br />UI 디자인</sub>
</td>
<td align="center" width="220">
<a href="https://github.com/Dorami-world"><img src="https://github.com/Dorami-world.png" alt="김도현" width="100" /></a><br />
<b>김도현</b><br />
<a href="https://github.com/Dorami-world">@Dorami-world</a><br /><br />
<sub>MediaPipe 스켈레톤<br />DTW 기준 템플릿<br />백엔드<br />3D 스윙</sub>
</td>
<td align="center" width="220">
<a href="https://github.com/yuzomi2"><img src="https://github.com/yuzomi2.png" alt="이유정" width="100" /></a><br />
<b>이유정</b><br />
<a href="https://github.com/yuzomi2">@yuzomi2</a><br /><br />
<sub>V1 기준 모델 설계<br />데이터 전처리<br />프론트엔드<br />LLM 코칭</sub>
</td>
</tr>
</table>
