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
| `55-year-end-numbers.png` ~ `59-year-end-note.png` | **한 해 결산** 다섯 장 (283번) — 한 해의 숫자 · 열두 달 · 우리가 한 일 · 새해에 다시 볼 것 · 올해의 한 줄 (`-startYearEnd` · `-yearEndPage …`). 체험 자료는 석 달치라 `첫 기록 …부터` 가 함께 찍힌다 |
| `60-year-end-past-months.png` | 지난 해의 결산을 다시 연 것(네 장) — 5년치 자료의 작년, 열두 달이 다 찬 `열두 달` (`-seedLargeSample -yearEndPast`) |
| `61-now-year-end.png` | 현황판 `지금 할 일` 의 `…년 결산 · 새해 계획` 줄 (`-showYearEndRow`) |
| `62-review-done-year-end.png` | 그해의 마지막 점검일 때 `다음에 볼 것` 에 서는 `…년 결산` 줄 (`-showYearEndRow`) |
| `63-retrospective-year.png` | 회고를 `연간` 으로 뒀을 때 — `…년 결산 넘겨 보기` 줄과 쓰기 시작한 해의 증감 (`-retrospectiveScope year`) |
| `64-year-end-new-year-large-text.png` | 큰 글씨에서 `새해에 다시 볼 것` |
| `65-whatif-preset-drop.png` | `만약에` 의 **한 번 눌러 보기** (284번) — `시장이 30% 빠지면` 을 켠 모습 (`-whatIfPreset drop`). 꺼진 모습은 `07` |
| `66-review-done-plain-share.png` | 점검 완료의 **금액 빼고 공유** 그림 — 화면 맨 위에 같은 그림을 그려 찍는다 (`-previewPlainShare`) |
| `67-retrospective-plain-share.png` | 회고(연간)의 **금액 빼고 공유** 그림 (`-previewPlainShare`) |
| `68-export-restore-points.png` | `설정 → 내보내기` 의 **저절로 남긴 되돌리기 지점** (`-seedRestorePoints -exportScrollTo restorePoints`) |
| `69-start-member.png` · `70-start-holding.png` · `71-start-ready.png` | **시작하기 — 세 걸음** (285번): 구성원만 · 종목까지 · 계획까지(`첫 점검 남기기`) — `-seedStarter member|holding|plan` |
| `72-capture-new-holding.png` · `73-capture-new-filled.png` | 캡처의 짝 없는 줄을 **새 종목으로 만들기** — 시트 · 채운 뒤 점검 목록 (`-captureFillDemo -captureFillNew` (+ `-captureFillApply`)) |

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
