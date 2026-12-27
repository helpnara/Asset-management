# 우리 가족 노후자금 준비 — 개발 안내

가족 자산을 **매주 토요일 직접 입력**하고, 그 숫자가 계획선 위인지 아래인지를
은퇴 시점까지의 궤적으로 확인하는 iOS 앱.

설계가 코드보다 앞서 있습니다. 무엇을 만들지 헷갈리면 `docs/`를 먼저 읽으세요.
특히 `docs/adr/`의 결정은 되돌리기 비싼 것들이라 임의로 뒤집지 마세요.

## 최상단 원칙

- **체크리스트는 코드에서 확인한 뒤 만든다** (2026-10-09 사용자). 사용자에게 확인 체크리스트를 줄 때는
  항목마다 코드에서 ① 그 화면 · 단추 · 문구가 실제로 있는지 ② **화면에 보이는 이름 그대로의 전체 경로**
  (`설정 → 알림 → 주간 점검 → 요일`)와 ③ **언제 보이는지(조건)** 를 확인하고 적는다. 조건부로만
  보이는 것은 조건을 함께 적는다. 확인 못 한 것은 체크리스트에 넣지 않는다. 10-09 에 세 번 틀렸다 —
  "생년 목록"(화면 이름은 `태어난 해`), 연속 기록이 있으면 안 보이는 문구, 앱에 없는 "지난 점검 완료 화면 열기".

**다른 계정 · 새 세션에서 이어받았으면 [docs/26-handover.md](docs/26-handover.md) 를 맨 먼저 읽으세요** (2026-11-25 이관 문서 — 지금 상태 · 다시 걸 예약 알림 · 계정과 비밀값 지도).

**새 앱을 시작하거나 같은 실수를 피하려면 [docs/12-lessons-learned.md](docs/12-lessons-learned.md) 를
먼저 읽으세요.** 이 저장소에서 겪은 시행착오를 다음 앱에 가져갈 규칙과 체크리스트로 추린 문서입니다.
**설정 · 계정 · 복사할 파일 · 바꿀 값**은 [docs/20-new-app-kit.md](docs/20-new-app-kit.md) 에 한 장으로 있습니다 — 새 저장소에는 두 문서를 함께 복사합니다.

## ⚠️ 이 저장소를 원격(Linux) 세션에서 다룰 때

**Claude Code 웹/원격 세션은 Linux 컨테이너라 iOS 앱을 빌드·실행·스크린샷할 수 없습니다.**
Xcode도 Swift 툴체인도 없고, 네트워크 정책상 `download.swift.org`도 막혀 있습니다.
SwiftUI·Core Data는 애초에 Apple 플랫폼 전용이라 Linux Swift로도 컴파일되지 않습니다.

따라서 원격 세션에서는:
- ✅ Swift 소스 작성·수정, 설계 문서 갱신, 계산 로직 검증(파이썬 등으로 기댓값 대조)
- ❌ `swift build` / `swift test` / `xcodebuild` / 시뮬레이터 / 앱 스크린샷

**컴파일할 수 없는 코드에 지어낸 기댓값을 넣지 마세요.** 수치 기댓값은 반드시
독립적으로 계산해서 확인한 뒤 적습니다(실제로 이 규칙 덕에 복리 테스트 오류를 잡았습니다).

**그래서 CI가 컴파일러 역할을 합니다.** `.github/workflows/ios.yml`이 푸시할 때마다
GitHub Actions의 macOS 러너에서 빌드·테스트하고, 시뮬레이터 스크린샷을 `screenshots/`에
되돌려 커밋합니다. 원격 세션에서는 **푸시한 뒤 CI 결과와 그 스크린샷으로 확인**하세요.

- 실패 로그: `gh api` REST — `gh api repos/helpnara/Asset-management/actions/runs?per_page=5` · `.../actions/runs/<id>/jobs` · `.../actions/jobs/<job>/logs`.
  실행은 `gh api -X POST repos/helpnara/Asset-management/actions/workflows/testflight.yml/dispatches -f ref=<브랜치>`.
  (12-02 부터 내장 GitHub MCP 도구가 없어졌다 — `gh pr` · `gh run` 같은 GraphQL 명령도 막혀 있어 `gh api` 만 쓴다)
- 화면 확인: `git pull` 후 `screenshots/*.png` 를 Read
- 문서·마크다운만 고친 푸시는 CI를 돌리지 않습니다 (`paths-ignore`)

macOS에서 작업하면 아래 명령이 전부 동작합니다.

## 처음 시작 (macOS)

```bash
git clone https://github.com/helpnara/Asset-management.git
cd Asset-management
git checkout claude/iphone-asset-management-design-7aafjc

brew install xcodegen        # 최초 1회
xcodegen generate            # SlowRich.xcodeproj 생성
cd Packages/Core && swift test && cd -   # 계산 로직 테스트 (수 초)
open SlowRich.xcodeproj       # ⌘R 로 실행
```

`claude` 를 이 디렉터리에서 실행하면 `CLAUDE.md` 를 읽고 이어서 작업합니다.

## 빌드 · 테스트 (macOS)

```bash
# 1) Xcode 프로젝트 생성 — project.yml이 원본, .xcodeproj는 생성물이라 커밋하지 않는다
brew install xcodegen
xcodegen generate

# 2) 계산 로직만 빠르게 (시뮬레이터 불필요, 수 초)
cd Packages/Core && swift test

# 3) 앱 빌드
xcodebuild -scheme SlowRich -destination 'platform=iOS Simulator,name=iPhone 17' build

# 4) 시뮬레이터에서 실행하고 스크린샷
xcrun simctl boot 'iPhone 17'
xcrun simctl install booted <경로>/SlowRich.app
xcrun simctl launch booted com.helpnara.slowrich
xcrun simctl io booted screenshot shot.png
```

## 구조

```
docs/            설계 문서. 코드보다 이게 먼저다
Tools/           일회성 생성 스크립트 (앱 아이콘 등). 결과물은 커밋하되 만드는 법도 남긴다
App/             앱 타깃 (SwiftUI). macOS에서만 빌드된다
Packages/Core/   순수 Swift. Foundation 외 의존 없음 → 어디서나 테스트된다 (ADR-0002)
project.yml      XcodeGen 명세. .xcodeproj는 여기서 생성한다
```

## 규칙

- **금액에 `Double`을 쓰지 않는다.** `Money`(통화 최소 단위 정수), `Quantity`(스케일 10⁸),
  `Ratio`(basis point)만 쓴다. 이유는 [ADR-0003](docs/adr/0003-money-representation.md).
  예외는 몬테카를로 하나뿐이고, 거기서도 정확한 숫자는 `Projection.run`(결정론)에서 가져온다.
- **반올림은 `Decimals` 한 곳에서만** 일어난다. 기본은 은행가 반올림.
- **숫자는 전부 고정폭 tabular, 우측 정렬.** `Font.figure(_:weight:)` 사용.
- **관리 객체(`NSManagedObject`)를 `async` 경계 너머로 넘기지 않는다.** 참조 타입이라
  `Sendable` 이 아니어서 Swift 6 가 "sending ... risks causing data races" 로 막는다.
  화면 쪽에서 필요한 값(Int·Date·Money 등)만 뽑아 `Sendable` 구조체로 건넨다.
  `@preconcurrency` 로 검사를 끄지 않는다 — 세 번 밟고 세 번 다 값으로 풀었다.
- **`Core`는 SwiftUI·Core Data를 import하지 않는다.** 이 경계가 깨지면 테스트가 느려지고
  원격 세션에서 검증할 수 있는 범위가 사라진다.
- **외부 네트워크 요청을 추가하지 않는다.** 시세·환율을 가져오지 않는 것은 의도된 설계다
  ([ADR-0005](docs/adr/0005-manual-entry.md)).
- **계획은 닻이다 — 자주 바뀌지 않고, 앱은 그 계획을 따라가는지를 알려 준다** (2026-12-27 사용자: *"계획이 자주 바뀌면 안되고,
  수립된 계획을 잘 따라가는지를 점검할 수 있는 앱이 되어야 … 못 따라가고 있다면 그때 계획을 수정하는 것이고, 그 동안은 앱
  피드백을 통해서 계속 따라 갈 수 있게"*). 새 기능 · 고침이 ① 실제를 적는다고 계획(계획선)을 움직이지 않는지 ② 계획을 쉽게
  고치게 만들지 않는지 ③ 벗어났을 때 따라가게 하는 피드백이 있는지를 본다. 검토와 열린 곳은 [08](docs/08-feedback.md) 292번.
- **입력을 대신해 주는 기능은 조심해서 더한다** (2026-12-27 사용자: *"수기로 입력하는 것이 개발 컨셉인데 너무 자동화를
  많이 시키는 것 같아서 우려가 돼 … 나중에는 모두 연동하게 되면 앱의 근본적인 컨셉이 무너질 수도"*). 캡처로 **계좌까지**
  만들기(K8 나머지)는 이 까닭으로 보류했다. 이미 있는 `캡처로 채우기` · `새 종목으로 만들기` 는 그대로 두되, 캡처 · 가져오기 ·
  연동처럼 손으로 적는 일을 줄이는 후보는 먼저 이 기준에 비춰 보고, 올릴 때는 그 점을 밝혀 묻는다.
- **모든 금액은 원화다.** 통화별 입력과 환율 환산은 만들었다가 걷어냈다 — 사용자가
  해외 종목도 원화로 환산해서 적기 때문이다. `Money` 는 통화를 들고 다니지만
  이 앱은 `.krw` 하나만 쓴다.
- **기능을 더하기 전에 같은 역할을 하는 것이 이미 있는지 먼저 찾는다** (2026-09-19,
  168번에서 정한 정책). 새 칸·새 화면·새 규칙을 만들기 전에 `grep` 으로 비슷한
  이름·문구·계산을 훑고, 있으면 **그것에 이름을 붙이거나 표시를 더하는 쪽**으로
  간다. "가족 대표" 가 그 예다 — 새 저장 칸 대신 이미 있던 `구성원 순서` 의 맨 위
  사람에 띠지를 붙였다. 정하는 자리가 둘이 되면 서로 어긋나고, 스키마가 늘면
  3중 대조와 CloudKit 재배포가 따라온다. 검토한 결과는 `docs/08-feedback.md` 의
  해당 항목에 "있던 것 / 한 것" 표로 남긴다.
- **진행 상황 표시는 띠 하나다** (169번). 화면에 `ProgressView` 를 끼우거나 제 띠를
  붙이지 않는다. 일을 시작하면 `.reportsProgress("반영 중", when:)` 로 `Progress`
  목록에 올리고, 띠는 `RootView` 의 `StatusBand` 한 장이 그린다. 끼어드는
  아이콘과 붙었다 떨어지는 띠가 본문을 밀어 화면이 들썩였던 것이 이유다.
- **`Stepper` 를 모델에 직접 묶지 않는다** (166 · 169번). `DeferredStepper`(퍼센트는
  `PercentStepper`)를 쓴다 — 누르는 즉시 화면 값만 바꾸고 250ms 뒤 한 번 쓴다.
  직접 묶으면 한 칸마다 저장소가 바뀌어 살아 있는 탭 전부가 다시 그려지고 그
  자리에서 멈칫거린다. 세 번 같은 버그를 고쳤다.
- **스스로 지우는 편집 화면은 지운 객체를 다시 그리지 않는다** (189번). 본문 맨 위에서
  `obj.isGone` 이면 빈 화면을 그리고, `Date` · `UUID` 처럼 nil 을 못 받는 칸은
  `$obj.칸` 대신 `isGone` 을 보는 `Binding(get:set:)` 으로 묶는다 — 날짜 칸은 본문과
  따로 연결을 다시 읽어 본문 가드를 비켜 간다. 빌드 112 · 113 에서 두 번 죽었다.
- **바로 저장은 `Autosave.shared.save(context)` 로** (192번). `try? context.save()` 를
  새로 쓰지 않는다 — 실패가 삼켜지면 앱을 껐다 켤 때 고친 것이 사라지는데 아무도 모른다.
  이 문을 지나면 실패가 모든 탭 위의 띠로 뜬다.
- **화면은 늘 고급스럽게 — [23 디자인 방향](docs/23-design-direction.md) 의 원칙 아홉으로** (2026-11-12 사용자: *"항상 고급스럽게"*, 217번). 주인공 숫자 하나 · 모양 하나(둥근 카드, 각진 상자는 종이에만) · 색 아끼기 · 11pt 아래 글씨 안 씀 · 띠지 · 배지는 한 줄. 새 화면도 고치는 화면도 이 표로 본다.
- **화면의 날짜는 `DateText`** 로 (192번) — `2026.09.29` · `09.29` · `(화)`. 화면마다
  `DateFormatter` 를 만들다 같은 날짜가 세 모양이 됐다.
- **실제 금액·기관명·계좌 정보를 커밋하지 않는다.** 테스트 픽스처와 문서의 숫자는 예시다.
  **사용자가 보낸 화면 사진의 숫자도 실제 금액이다** — 문서에 옮길 때 예시로 바꾼다.
  저장소가 public 이라 커밋하면 이력에 남는다 (194번 P3, 10-09 에 다섯 자리를 예시로 바꿨다).
- **저장 계층은 Core Data다** (4차에서 SwiftData에서 옮겼다 — [09-family-sharing](docs/09-family-sharing.md)).
  SwiftData는 `CKShare` 공유를 못 해서, 가족 공유를 하려면 옮길 수밖에 없었다.
  화면에서 쓰는 것은 `@Fetched`(속은 `@FetchRequest`, 겉은 `[T]`)와
  `@ObservedObject`다. `@Query`·`@Model`·`@Bindable`은 이제 없다.
- **모델의 원본은 `App/SlowRich.xcdatamodeld` 다.** `@NSManaged` 선언
  (`App/Persistence/Generated/`)과 CloudKit 스키마(`Tools/cloudkit/slowrich.ckdb`)가
  거기서 파생된다. **칸을 더하면 셋을 함께 고친다** — CI가 서로 대조해서
  하나만 고치면 막는다. 빠진 `@NSManaged` 선언은 컴파일을 통과하고
  화면에서 값 하나가 조용히 비는 것으로만 드러나므로, 이 대조가 유일한 심판이다.
- **칸을 바꾸는 판부터는 모델 판을 쌓는다** ([docs/18](docs/18-stage5-foundation.md)). `.xcdatamodeld`
  안의 지금 판을 복사해 새 판(`SlowRich 2.xcdatamodel`)을 만들고 **새 판만** 고친 뒤
  `.xccurrentversion` 을 새 판으로 돌린다. **옛 판은 지우지 않는다** — 마이그레이션의 원본이다.
  대조 스크립트 셋은 `.xccurrentversion` 이 가리키는 판을 읽는다. App Store 에 낸 판의 커밋은
  `Tools/coredata/migration-baselines.txt` 맨 위에 더한다 — CI 가 그 판의 저장소를 지금 모델로
  옮겨 보는 시험을 한다. 옛 SwiftData 시절 생성기는 판 폴더를 덮어써서 지웠다(10-09).
- 스키마를 건드릴 때는 CloudKit 제약을 지킨다
  (유니크 제약 없음, 모든 속성 기본값, 모든 관계 옵셔널 — [ADR-0001](docs/adr/0001-swiftdata-cloudkit.md)).

## 아이폰에 올리기

사용자는 맥이 없다. `.github/workflows/testflight.yml` 을 수동 실행하면 macOS 러너가
빌드·서명·업로드까지 하고 TestFlight로 설치한다. 최초 1회 준비 절차는
[docs/06-testflight.md](docs/06-testflight.md) 에 있고, 저장소 시크릿 4개가 필요하다.

**iCloud 컨테이너(`iCloud.com.helpnara.slowrich`)를 먼저 만들어야 한다.**
앱이 iCloud 자격을 요구하도록 설정돼 있어서, 없으면 아카이브가 서명에서 막힌다.
**팀에 기기가 하나는 등록돼 있어야 한다** — 자동 서명이 아카이브를 개발용
프로파일로 굽는데, 개발용은 기기 없이 발급되지 않는다.

**CloudKit 스키마는 저절로 생기지 않는다.** 저장 계층은 Development 환경에서만
레코드 타입을 자동 생성하고, TestFlight 빌드는 Production 을 쓴다 —
엔타이틀먼트로 이걸 바꿀 수 없다. 맥으로 개발용 빌드를 한 번도 안 돌렸다면
Development 가 비어 있어 배포할 것이 없다. 앱은 로컬로 정상 동작하지만
동기화만 조용히 안 붙는다.

**맥 없이 올렸다 (2026-09-07).** 애플의 `CKTool JS` 는 Node 에서 돌아서
리눅스 러너로 충분하다. `Actions → CloudKit 스키마` 워크플로가 스키마 파일을
Development 에 밀어 넣고, Production 승격만 웹 콘솔의 Deploy 버튼을 사람이
누른다. 앱에서 `더보기 → 동기화 → 마지막 내보내기: 성공` 으로 확인했다(2.0 부터는 `설정` 탭 → `동기화` 구역).

**시스템 레코드 타입도 같은 규칙이다 (2026-09-09).** `CKShare` 는
`cloudkit.share` 라는 시스템 타입으로 저장되는데, CloudKit 은 그것도
**Development 에서 앱이 처음 공유를 시도할 때** 자동으로 만든다. 맥 없이
TestFlight 만 쓰는 이 저장소에서는 그 일이 영영 안 일어나서, 공유가
`Cannot create new type cloudkit.share in production schema` 로 막혔다.
그래서 `generate-ckdb.py` 가 `cloudkit.share` 를 함께 뽑는다. 이름에 점이
있어 **따옴표로 감싸야** 서버 파서가 받는다.

**모델을 고치면 스키마를 다시 올려야 한다.** 안 그러면 새 필드가 iCloud 에
안 올라가는데 화면에서는 티가 안 난다. CI 가 `.xcdatamodeld` 와
`Tools/cloudkit/slowrich.ckdb` 를 대조해 어긋나면 빌드를 막는다. 절차는
[docs/06-testflight.md](docs/06-testflight.md) 에 있다.
App Store 출시 절차는 [docs/07-app-store.md](docs/07-app-store.md) 에 있다.

## 기억해 둘 것

- **출시 일정은 묻지 않고 계속 고친다** (2026-09-22 사용자 요청).
  [로드맵의 "출시 일정"](docs/05-roadmap.md#출시-일정--claude-가-묻지-않고-계속-고친다-2026-09-22-사용자-요청)
  블록이 사실과 어긋나면 **그 자리에서** 고쳐 적고 커밋한다 — 안정화 기준의
  날짜가 바뀌거나, 시계가 다시 돌아가거나, 준비 목록 항목이 끝났을 때다.
  사용자가 말해 주기를 기다리지 않는다.
- **1.0 은 우리 가족, 2.0 은 모두에게** — **2026-10-03 합쳐졌다.** 아이들 계정이
  TestFlight 에 못 들어와서, 지금 판(1.0)을 App Store 에 내고 내면서 고치기로 했다
  (기준 8). 가족은 TestFlight 로 새 빌드를 먼저 받고 아이들은 App Store 판을 쓴다 —
  `AppUpdate` 는 TestFlight 판의 빌드 번호를 가구에 안 적는다. 원래 결정은:
  1.0 은 가족 넷이 TestFlight 로 쓰고,
  안정화되면 2.0 으로 App Store 에 무료 공개하는 것이 사용자의 결정이다.
  ~~세션을 시작할 때 "1.0 안정화 판단 기준" 표를 보고 여덟 개가 다 차면 2.0 착수를
  상기시킨다~~ — 10-03 에 그 표는 할 일을 다 했다(기준 8 로 제출, 3 · 4 는 상시 지표).
  **이제 세션을 시작할 때는 [08 피드백의 "지금 상태"](docs/08-feedback.md) 와 로드맵
  "출시 일정" 블록을 보고 App Store 상태(심사 중 · 출시 대기 · 공개)부터 확인한다.**
  Claude 는 세션을 넘어 기억하지 못하므로 그 두 곳이 기억이다.
- **기능 동결 (2026-09-10 빌드 60 부터).** 쓰면서 나오는 이슈는
  [로드맵의 "동결 중 누적 이슈"](docs/05-roadmap.md#동결-중-누적-이슈-2026-09-10-빌드-60-부터)
  표에 쌓는다. **빌드(CI·TestFlight)는 사용자가 "착수하자" 라고 할 때만** 돌린다 —
  하루에 빌드 열두 개를 찍은 뒤 정한 규칙이다. 표에 5~10개가 모이면 착수 여부를
  묻는다. 자료가 사라지거나 어긋나는 문제만 예외로 바로 고친다.
- **한 브랜치에는 한 세션만 · 모델을 바꾸는 일은 곁가지 브랜치로** (2026-12-06, 258번). 계정을 오가며 이어받으면 올리기 직전마다 `git fetch` 로
  상대의 새 커밋이 없는지 본다. 심사 중 · 제출 대기 판이 있을 때 모델(칸)을 바꾸면 `claude/…` 곁가지 브랜치에서 하고 앞 판이 공개된 뒤 합친다 —
  급한 수정 빌드에 새 모델 · CloudKit Deploy 가 딸려 가지 않게. 상태 문서(26 §1 · 08 "지금 상태")는 본 브랜치에 두고 곁가지를 가리킨다.
- **매일 점검 루틴 (2026-09-29 부터, 11-02 돌아봄).** [docs/14-daily-test-routine.md](docs/14-daily-test-routine.md)
  의 요일표는 일정이 아니라 "한동안 안 누른 곳" 목록이다 — 사용자는 **매일 쓰면서 이것저것 눌러 보다가**
  찾은 것을 가져온다(11-02 사용자). 가져오면 08 피드백 · 동결 표에 적는다. 달 · 해가 바뀌는 날(날짜 경계)은
  그날 맞춰 보고 14번 `날짜 경계 확인` 표에 문제가 없어도 한 줄 남긴다.
- **유튜브 쇼츠** ([Tools/promo](Tools/promo/README.md)). 사용자가 "홍보 영상 하나" 를 청하면 앞 편들과
  **다른 각도**로 만들고 제목 · 설명 · 태그 · 고정 댓글을 [youtube-shorts.md](Tools/promo/youtube-shorts.md) 에
  적는다. 숫자 · 화면은 CI 스크린샷(체험 자료)과 코드에서 확인한 문구만. **설명 · 제목 · 태그에 꺾쇠(`<` `>`)를
  쓰지 않는다**(11-01 사용자). **설명과 고정 댓글 모두에 App Store 링크를 넣는다**(11-16 사용자 — 채널이 링크 조건을 채움). 고정 댓글의 링크는 세 앱 모두 정해진 주소로(12-19 사용자 — 부자 `https://apps.apple.com/kr/app/id6809116693` · 여백 `https://apps.apple.com/app/id6811515067` · 인연 `https://apps.apple.com/kr/app/id6824067748`). **새 쇼츠의 `관련 동영상` 은 1분 사용법 영상**으로 잇는다(12-09 사용자 — 5분 판은 그대로 둔다) — 문안의 `올릴 때` 에 적는다. **새 쇼츠는 2.0 경로로**(12-25 · 탭 `현황판 · 자산 · 계획 · 돌아보기 · 설정` · `만약에` 는 계획 탭 위) — **이미 올린 편의 옛 경로는 고치지 않는다**(12-25 사용자).
- **"마감하자" = 그날 작업을 문서에 다 남기고 끝낸다** (2026-12-05 사용자). 사용자가 "마감하자" 라고 하면 그날까지 한 개발의 상세를 빠짐없이 기록 · 갱신하고
  `[skip ci]` 로 푸시한다: ① [08](docs/08-feedback.md) "지금 상태" 표와 그날 항목(있던 것 / 한 것 · 빌드 · 체크리스트 · 사용자 말) · 머리표(🟡/🟢) ② [05](docs/05-roadmap.md) 출시 일정
  · 동결 표 · TestFlight 만료 ③ [15](docs/15-app-store-submission-sheet.md) 맨 위 시트 ④ [26](docs/26-handover.md) §1 지금 상태 · §4 예약 알림(알림 문구가 낡았으면 함께 고친다)
  ⑤ `Tools/coredata/migration-baselines.txt`(낸 판) ⑥ [12](docs/12-lessons-learned.md) 그날 배운 것 ⑦ 규칙이 생겼으면 이 파일. 끝나면 무엇을 고쳤고 다음에 할 일이 무엇인지 짧게 보고한다.
- **시각은 한국 시간(KST)으로 안내한다** (2026-11-08 사용자). 예약 · CI · 빌드 시각을 말할 때 UTC 를 그대로 옮기지 말고 `17:26` 처럼 한국 시각으로, 헷갈리면 `(한국 시간)` 을 붙인다.
- **iPad 확장**: iPhone 버전이 어느 정도 완성되면 iPad로 넓히는 것이 사용자의 계획이다.
  착수 조건과 준비 사항은 [로드맵 M7](docs/05-roadmap.md#m7--ipad-확장-iphone-버전이-안정된-뒤).
  M1~M5 화면을 만들 때 고정 폭 레이아웃에 못 박지 않는다.
- **앱 이름은 `느린 부자`** 다 (2026-09-24, `느린 부자의 기록` 에서 줄임).
  빌드용 식별자 `SlowRich` 와 번들 ID `com.helpnara.slowrich` 는 **그대로 둔다** —
  번들 ID를 바꾸면 iCloud 컨테이너와 TestFlight 설치본이 남남이 된다.
  화면 상단의 `우리 가족 노후자금 준비` 는 앱 이름이 아니라 **계획 제목**이며
  사용자가 바꿀 수 있는 값이다 (`Plan.title`). 둘을 섞지 않는다.
- **`느린` 시리즈** (2026-09-24 사용자 결정). 앞으로 만드는 앱은 `느린` 으로
  묶는다 — `느린 부자` 가 첫째고, `느린 여백` · `느린 나이테` 가 뒤따른다.
  그래서 이름에 **앱마다 다른 말은 한 단어만** 붙인다. `~의 기록` 처럼 공통이
  될 법한 꼬리는 붙이지 않는다 — 셋 다 `~의 기록` 이 되면 시리즈가 아니라
  같은 이름 셋이 된다. 새 앱을 시작하면 [docs/12-lessons-learned.md](docs/12-lessons-learned.md)
  를 먼저 읽는다.
