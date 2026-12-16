# 시뮬레이터 스크린샷

이 디렉터리의 PNG는 **사람이 넣지 않습니다.** GitHub Actions의 macOS 러너가
푸시할 때마다 앱을 빌드하고 시뮬레이터에서 찍어 되돌려 커밋합니다
(`.github/workflows/ios.yml`).

원격 Linux 세션에서는 iOS 앱을 빌드할 수 없기 때문에, 이 파일들이
"지금 앱이 실제로 어떻게 보이는가"를 확인하는 유일한 창구입니다.

파일명은 `NN-화면이름.png` 규칙을 씁니다. 번호는 앱을 처음 켠 순서를 따릅니다
(`00-welcome` → `01-empty` → 탭 순서). 화면이 하나 끼어들면 번호는 다시 매깁니다.

**2.0 에서 탭이 바뀌었지만 옛 파일 이름 둘은 그대로 둡니다** (281번) — `Tools/promo` 의 홍보 영상 틀이 이 이름으로 읽습니다.

| 파일 | 지금 찍히는 화면 |
|---|---|
| `07-simulation.png` | `계획` 탭의 `만약에` (예전의 시뮬레이션 탭) |
| `08-more.png` | `설정` 탭 (예전의 더보기) |
| `43-lookback.png` · `44-lookback-diary.png` | `돌아보기` 탭 첫 화면 · 그 안의 `목 · 실 · 감` |
| `45-whats-new.png` | 업데이트 뒤 첫 실행에 뜨는 `새로워진 것` |
| `46-lookback-large-text.png` · `47-plan-large-text.png` | 큰 글씨에서 돌아보기 카드 · 계획 맨 위 단추 |
| `02-dashboard.png` · `05-review-done.png` | 현황판의 `지금 할 일` 한 장 · 점검 완료의 `다음에 볼 것` (282번 — 따로 인자 없이 그대로 찍힌다) |
| `48-now-maturity.png` | `지금 할 일` 에 계좌 만기 줄이 선 모습 (`-sampleMaturitySoon` — 체험 자료의 만기를 12일 뒤로) |
| `49-review-done-month-end.png` | 그 달의 마지막 점검일 때 서는 `n월 회고` 줄 (`-showMonthEndRow`) |
| `50-review-add.png` | 주간 점검 목록 끝의 `종목 추가` 를 펼친 모습 (`-showReviewAdd`) |
| `51-assets-drift-filter.png` | 자산 탭을 `비중 어긋남` 으로 좁혔을 때 맨 위의 `…만 보는 중 · 전부 보기` 줄 |
| `52-contribution.png` | `이번 달 적립` 시트 — 받는 사람이 둘 이상이면 맨 위에 사람 고르는 칸 (`-startContribution`) |
| `53-whats-new-tabs-first.png` | `새로워진 것` — 탭 안내를 아직 못 본 기기(1.0 에서 바로 올라온 사람)에게 보이는 차례 |
| `54-now-contribution-seen.png` | 이번 달 적립을 이 달에 열어 본 뒤의 현황판 — `이번 달 적립` 줄이 없다 |

## `dark/`

같은 화면을 **다크 모드**로 찍은 것입니다. 라이트로만 찍다가 화면마다 톤이
제각각인 것을 놓친 적이 있어 추가했습니다 (docs/08-feedback.md 1번).

라이트와 다크를 나란히 놓고 **글자가 읽히는지, 바탕이 화면마다 튀지 않는지**를
봅니다. 톤이 갈리던 화면만 찍습니다 — 전부 찍으면 커밋이 두 배로 무거워집니다.

## `ipad/`

같은 `ios.yml` 이 아이패드 시뮬레이터로 찍은 몇 화면입니다 (현황판 · 자산 · 계획 · 만약에 · 돌아보기 · 설정 · 진단 …).

## `appstore/`

**푸시마다 찍지 않습니다.** `Actions → App Store 스크린샷`(`.github/workflows/appstore-screenshots.yml`)을
손으로 돌릴 때만 바뀝니다. `iphone/` · `ipad/` 가 원본이고, `store/` 아래가 문장을 얹은 제출용입니다 —
`store/iphone-6.5/`(1284×2778) · `store/iphone-6.3/`(1206×2622, 15.5 · 15.9cm 칸) · `store/ipad/`(2064×2752).
규격은 [docs/07 4단계](../docs/07-app-store.md#4단계--스크린샷).
