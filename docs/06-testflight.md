# 6. 아이폰에 올리기 — 맥 없이 TestFlight까지

**맥이 없어도 됩니다.** GitHub Actions의 macOS 러너가 빌드·서명·업로드를 대신하고,
사용자는 아이폰의 TestFlight 앱으로 설치합니다.

이 문서는 **Apple Developer Program 승인이 난 뒤**의 절차입니다.
전부 브라우저에서 합니다. 한 번만 하면 그다음부터는 버튼 하나입니다.

## 흐름

```
GitHub에서 workflow 실행
   ↓
macOS 러너: xcodegen → 테스트 → archive → 서명 → .ipa
   ↓
App Store Connect 업로드 (처리 5~15분)
   ↓
아이폰 TestFlight 앱에서 설치
```

## 승인을 기다리는 동안 할 수 있는 것

가입비를 냈어도 **승인 전에는 2~7단계를 할 수 없습니다.** 개발자 포털의
Identifiers·App Store Connect 자체가 열리지 않습니다. 그동안 준비할 것:

| 할 일 | 왜 |
|---|---|
| Apple ID 2단계 인증 확인 | 없으면 승인돼도 포털에 못 들어갑니다 |
| 앱 이름 후보 2~3개 준비 | App Store 전체에서 유일해야 합니다. `느린 부자` 가 이미 쓰이고 있으면 뒤에 말을 붙여야 합니다 |
| 승인 메일 확인 | 보통 24~48시간. 길면 일주일. 서류를 더 요구하는 메일이 올 수도 있으니 스팸함도 보세요 |
| 진행 상황 확인 | <https://developer.apple.com/account> 에 들어가서 `Certificates, Identifiers & Profiles` 가 보이면 승인된 것입니다 |

승인 메일 제목은 보통 *"Welcome to the Apple Developer Program"* 입니다.

## 준비 (최초 1회, 약 40분)

순서대로 하세요. **2·3단계를 건너뛰면 첫 빌드가 서명에서 막힙니다.**

---

### 1단계 · Apple Developer Program 가입 — 연 $99

<https://developer.apple.com/programs/enroll/>

- 개인 자격이면 이름·주소·전화번호와 카드만 있으면 됩니다
- 승인까지 보통 하루이틀, 길면 일주일
- **Apple ID에 2단계 인증이 켜져 있어야 합니다**

> 무료로는 안 되나요? 무료 계정으로는 맥의 Xcode에서 케이블로 연결해 7일짜리
> 빌드만 넣을 수 있습니다. 맥이 없으면 그 경로 자체가 없습니다.

---

### 2단계 · iCloud 컨테이너 먼저 만들기 ⚠️

**App ID 보다 이걸 먼저 만듭니다.** App ID 는 만든 뒤 편집 화면으로 다시 들어가야
컨테이너를 연결할 수 있는데(3단계), 그때 고를 컨테이너가 이미 있어야 합니다.
없으면 거기서 또 나갔다 와야 합니다.

이 앱은 iCloud 자격을 **요구하도록** 설정돼 있습니다
(`App/SlowRich.entitlements`). 컨테이너가 없으면 프로비저닝 프로파일에 그 자격을
넣을 수 없어서 **아카이브 단계에서 실패합니다.**

<https://developer.apple.com/account/resources/identifiers/list/cloudContainer>

오른쪽 위 **+** → **iCloud Containers** → Continue

| 항목 | 값 |
|---|---|
| Description | `SlowRich` |
| Identifier | `iCloud.com.helpnara.slowrich` |

**Continue → Register**

> 식별자는 코드에 박혀 있습니다 (`Persistence.cloudKitContainerID`).
> 오타가 나면 앱은 빌드되지만 **동기화가 조용히 안 됩니다.** 한 글자씩 확인하세요.

---

### 3단계 · App ID 만들기 + 컨테이너 연결

<https://developer.apple.com/account/resources/identifiers/list>

**+** → **App IDs** → **App** → Continue

| 항목 | 값 |
|---|---|
| Description | `SlowRich` |
| Bundle ID | **Explicit** 을 고르고 `com.helpnara.slowrich` |

`Explicit` 과 `Wildcard` 중 **반드시 Explicit** 입니다.
Wildcard 로는 iCloud 와 푸시를 쓸 수 없습니다.

같은 화면 아래 **Capabilities** 목록에서 두 개를 체크합니다.

- ☑ **iCloud**
- ☑ **Push Notifications**

**Continue → Register**

#### ⚠️ 컨테이너 연결은 등록한 **뒤에** 한다

**만드는 화면에서는 iCloud 컨테이너를 고를 수 없습니다.** 체크박스만 있고
`Configure` 버튼이 없는 것이 정상입니다. 등록을 마쳐야 나타납니다.

1. `Identifiers` 목록으로 돌아가 방금 만든 `SlowRich` 를 클릭 (편집 화면)
2. **iCloud** 줄의 **Configure**(또는 **Edit**) 클릭
3. 2단계에서 만든 `iCloud.com.helpnara.slowrich` 체크 → **Continue**
4. **Save** — 기존 프로파일에 영향을 준다는 경고가 뜨면 **Confirm**

편집 화면의 iCloud 줄에 컨테이너가 표시되면 연결된 것입니다.
아무것도 안 보이면 저장이 안 된 것이니 다시 하세요.

> 2단계(컨테이너 생성)를 먼저 해 두는 이유가 여기입니다. 안 해 뒀으면
> Configure 를 눌러도 고를 것이 없어 또 나갔다 와야 합니다.

### 4단계 · App Store Connect에 앱 등록

<https://appstoreconnect.apple.com> → **앱** → **+** → **신규 앱**

| 항목 | 값 |
|---|---|
| 플랫폼 | iOS |
| 이름 | `느린 부자` |
| 기본 언어 | 한국어 |
| 번들 ID | 목록에서 `com.helpnara.slowrich` 선택 |
| SKU | `slowrich` (아무 값이나, 내부 식별용) |
| 사용자 액세스 | 전체 액세스 |

> 이름은 App Store 전체에서 유일해야 합니다. 이미 쓰이고 있으면
> `느린 부자 - 가계 자산` 처럼 뒤를 붙이세요. 앱 아이콘 아래 표시되는
> 이름은 `CFBundleDisplayName`(= `느린 부자`)이라 여기 이름과 달라도 됩니다.

---

### 5단계 · App Store Connect API 키 만들기

이 키로 GitHub이 애플 대신 서명하고 업로드합니다.
**인증서(.p12)나 프로비저닝 프로파일을 직접 만들 필요가 없습니다.**

<https://appstoreconnect.apple.com/access/integrations/api> → **팀 키** 탭 → **+**

| 항목 | 값 |
|---|---|
| 이름 | `GitHub Actions` |
| 액세스 | **Admin** ⚠️ |

> ⚠️ **App Manager 로는 안 됩니다.** 이 키로 애플 서버에서 배포용 인증서와
> 프로비저닝 프로파일을 만들어야 하는데, 그건 `Certificates, Identifiers &
> Profiles` 접근 권한이 있어야 합니다. **App Manager 에는 그 권한이 없습니다** —
> 앱은 관리할 수 있어도 서명 자산은 못 만듭니다. 그 상태로 배포하면
> `Cloud signing permission error` 로 막힙니다.
>
> 이미 App Manager 로 만들었다면 **키를 새로 만드세요.** 키의 액세스 권한은
> 나중에 바꿀 수 없습니다. 새 키를 만들면 `키 ID` 와 `.p8` 이 바뀌므로
> 7단계의 시크릿 두 개(`APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_KEY_P8`)를
> 새 값으로 고칩니다. 발급자 ID 는 그대로입니다. 옛 키는 **해지(Revoke)** 해 둡니다.

**생성**을 누르면 `AuthKey_XXXXXXXXXX.p8` 파일을 **딱 한 번** 받을 수 있습니다.
다시 못 받으니 잘 보관하세요.

같은 화면에서 두 값을 적어 둡니다:

- **키 ID** — 키 목록의 `Key ID` 열 (10자리, 예: `A1B2C3D4E5`)
- **발급자 ID** — 화면 위쪽 `Issuer ID` (UUID 형식)

---

### 6단계 · 팀 ID 확인

<https://developer.apple.com/account> → 오른쪽 위 **Membership details**

`Team ID` — 10자리 문자열입니다.

---

### 7단계 · GitHub 저장소 시크릿 4개 등록

<https://github.com/helpnara/Asset-management/settings/secrets/actions>

**New repository secret** 을 네 번 누릅니다. **이름 철자가 정확해야 합니다.**

| 시크릿 이름 | 값 |
|---|---|
| `APP_STORE_CONNECT_KEY_P8` | `.p8` 파일을 **텍스트 편집기로 열어** 내용 전체를 붙여넣기 (`-----BEGIN PRIVATE KEY-----` 줄부터 `-----END PRIVATE KEY-----` 줄까지) |
| `APP_STORE_CONNECT_KEY_ID` | 5단계의 키 ID |
| `APP_STORE_CONNECT_ISSUER_ID` | 5단계의 발급자 ID |
| `APPLE_TEAM_ID` | 6단계의 팀 ID |

> `.p8` 은 줄바꿈까지 그대로 넣어야 합니다. 한 줄로 붙으면 서명이 실패합니다.

---

### 8단계 · 첫 배포

<https://github.com/helpnara/Asset-management/actions/workflows/testflight.yml>

**Run workflow** → 브랜치 `claude/iphone-asset-management-design-7aafjc` 선택 →
`테스터에게 보여줄 변경 사항` 에 아무거나 적고 → **Run workflow**

10~15분 걸립니다. 초록불이 뜨면 업로드까지 끝난 것입니다.

---

### 9단계 · 수출 규정 · 테스터 등록

App Store Connect → 앱 → **TestFlight** 탭

1. 빌드가 `처리 중` 에서 `테스트 준비 완료` 로 바뀔 때까지 5~15분 기다립니다
2. 수출 규정 질문은 **이미 답해 뒀습니다** (`ITSAppUsesNonExemptEncryption: false`).
   그래도 물어보면 "아니오"입니다 — 이 앱은 암호화를 직접 쓰지 않습니다
3. **내부 테스팅** → **+** → 본인 Apple ID 추가

#### 가족을 테스터로 넣을 때 — 외부 그룹이 아니라 내부 그룹에 (2026-09-09)

TestFlight 의 **외부 그룹**(Connect 앱에서 `외부 그룹 · N명의 테스터` 로 보이는
것)에 넣으면 빌드마다 **베타 앱 심사**를 거쳐야 테스터가 설치할 수 있다.
첫 심사는 하루 이틀 걸리고, 그동안 테스터 칸에는 `사용 가능한 빌드 없음` 만
보인다. 실제로 이렇게 하루를 잃었다 — 아내분 폰에서 초대 링크를 눌렀더니
`'cloudkit.zoneshare' 을(를) 열 수 없음 · 필요한 앱이 이 기기에 설치되어 있지
않으며` 가 떴다. 앱이 안 깔려 있으니 당연한 메시지다.

**내부 그룹**은 심사가 없고 빌드가 올라오는 즉시 설치할 수 있다. 대신 팀
구성원이어야 하므로 먼저 사용자로 초대한다:

1. [appstoreconnect.apple.com](https://appstoreconnect.apple.com) → **사용자 및 액세스**
   → **+** → 이름과 Apple ID 메일 → 역할은 **고객 지원** (가장 낮은 권한) → 초대
2. 가족이 메일의 초대를 수락한다 (본인 Apple ID 로 로그인)
3. 앱 → **TestFlight** → **내부 테스팅** 의 그룹 → **테스터 +** → 방금 초대한 사람
   선택. 그룹에 `모든 빌드 자동 배포` 를 켜 두면 새 빌드가 알아서 들어간다
4. 가족 폰에서 TestFlight 앱을 받고, 초대 메일 또는 TestFlight 안에서 설치
5. 그 다음에 메시지의 초대 링크를 **다시** 누른다. 링크는 그대로 살아 있다

초대 링크를 받아들이려면 **폰의 iCloud 계정이 링크를 받은 번호·메일과 같은
사람**이어야 한다 (공유는 초대받은 참가자만 열 수 있게 만든다). TestFlight 에
쓰는 Apple ID 와 iCloud 계정이 달라도 상관없다 — 앱만 깔리면 된다.

---

### 빌드 번호 — 폰에 보이는 번호가 실행 번호와 같다 (37부터)

**36번째 실행까지는 폰에 1~24 로 보였다.** 워크플로는 실행 번호를
`CURRENT_PROJECT_VERSION` 으로 넘겼지만, XcodeGen 이 Info.plist 에
`CFBundleVersion` 을 글자 그대로 `1` 로 박아 넣어 그 값이 앱에 닿지 않았다.
그 위에 Xcode 의 내보내기 기본값(`manageAppVersionAndBuildNumber`)이 번호를
App Store Connect 의 마지막 + 1 로 다시 매겼다. 그래서 올라간 순서대로 1, 2,
…, 24 가 됐고, 대화에서 "빌드 36" 이라 부른 것이 폰에는 `1.0 (24)` 로 보였다.
같은 이유로 버전도 `1.0.0` 이 아니라 `1.0` 으로 올라갔다.

고친 것: Info.plist 가 `$(CURRENT_PROJECT_VERSION)` · `$(MARKETING_VERSION)` 을
참조하고, 내보내기에서 자동 번호 매김을 끄고, 올리기 전에 IPA 의 번호가
실행 번호와 같은지 검사한다. **실행 37 = 빌드 37** 부터 그대로 맞는다.
24 → 37 로 건너뛰는 것은 문제없다 — 올라가기만 하면 된다.

---

### 10단계 · 아이폰에서 설치

1. App Store에서 **TestFlight** 앱을 받습니다
2. 초대 메일의 링크를 아이폰에서 엽니다
3. TestFlight 안에서 `느린 부자` → **설치**

---

## 기기 등록 — 첫 배포 전에 한 번 필요하다

TestFlight 설치 자체에는 기기 등록이 필요 없습니다. 그런데 **아카이브 단계**에서
필요합니다. 자동 서명은 아카이브를 일단 **개발용** 프로파일로 굽고(배포용 서명은
내보내기 단계에서 다시 입힙니다), 개발용 프로파일에는 "이 앱을 어느 기기에
설치할지" 목록이 들어가서 **등록된 기기가 최소 하나** 있어야 발급됩니다.

없으면 이렇게 막힙니다.

```
Your team has no devices from which to generate a provisioning profile
```

한 번 등록해 두면 그다음부터는 신경 쓸 일이 없습니다.

### 아이폰 UDID 찾기 (맥 없이)

| 환경 | 방법 |
|---|---|
| 윈도우 | **Apple Devices** 앱(또는 iTunes)에 아이폰을 연결 → 기기 요약 화면에서 **일련번호를 클릭**하면 UDID 로 바뀝니다. 우클릭 → 복사 |
| 윈도우 (Apple 앱에서 안 보일 때) | 장치 관리자 → `Apple iPhone` → 속성 → **자세히** → `장치 인스턴스 경로`. 끝의 긴 문자열이 UDID 입니다. 24자리면 앞에서 8자 뒤에 `-` 를 넣습니다 (`00008110001A2C3D4E5F6789` → `00008110-001A2C3D4E5F6789`) |
| 맥이 있다면 | Finder 에 연결 → 기기 이름 아래 정보 줄을 **클릭**하면 UDID 가 나옵니다 |

> UDID 를 알려주는 웹사이트들이 있지만 **구성 프로파일을 설치하게 하는 방식**이라
> 권하지 않습니다. 기기 관리 권한을 넘기는 일입니다.

### 등록

<https://developer.apple.com/account/resources/devices/list> → **+**

| 항목 | 값 |
|---|---|
| Platform | iOS |
| Device Name | `내 아이폰` (아무 이름) |
| Device ID (UDID) | 위에서 찾은 값 |

등록한 뒤 워크플로를 다시 실행하면 됩니다. **한 번만 하면 됩니다.**

## 처음 켤 때 확인할 것

| 확인 | 왜 |
|---|---|
| 첫 화면에서 **[토요일 알림 받기]** 를 눌렀는가 | 알림이 이 앱의 유일한 시작 계기다 ([ADR-0005](adr/0005-manual-entry.md)). 여기서 거절하면 토요일에 아무 일도 일어나지 않는다 |
| **`설정` 탭 → `동기화` 구역**이 `iCloud 동기화` · `연결됨` 인가 (2.0 전 판은 `더보기` 탭) | ⚠️ 여기가 `이 기기에만 저장` 이면 백업이 안 되고 있다. 앱을 지우면 기록이 사라진다 |
| `설정 → 알림 → 주간 점검` 에서 요일·시각이 맞는가 (2.0 전 판은 `더보기 → 알림`) | 기본은 토요일 오전 9시 |
| 구성원 → 계좌 → 종목을 실제 값으로 넣었는가 | 시세를 가져오지 않으므로 직접 넣어야 한다 |
| 전월세보증금 같은 항목을 `고정`으로 뒀는가 | 매주 물어보는 항목이 줄어든다 |
| 해외 종목을 **원화로 환산해서** 적었는가 | 이 앱의 모든 금액은 원화다. 달러로 적으면 합계가 1,400배 틀린다 |
| 계획 탭에 은퇴 후 월 생활비를 넣었는가 | 넣어야 인출 구간과 자산 고갈 시점이 그려진다 |

## CloudKit 스키마 — ✅ **맥 없이 올렸습니다 (2026-09-07)**

> 예전에 이 문서는 "맥이 한 번 필요하다" 고 단정했습니다. **틀렸습니다.**
> `CKTool JS` 로 맥 없이 올렸고, 앱에서 **마지막 내보내기: 성공**을 확인했습니다.
> 기록이 실제로 iCloud 에 저장되고 있습니다.

**한 일:**

1. CloudKit Console 에서 관리 토큰 발급 → 저장소 시크릿 `CKTOOL_MGMT_TOKEN`
2. `Actions → CloudKit 스키마 → read` — 두 환경이 비어 있는 것을 확인
3. 같은 워크플로 `apply` (`allow_real` 켜고) — 레코드 타입 15개가 Development 에
4. CloudKit Console → **Deploy Schema Changes** → Production
5. 빌드 16 에서 `더보기 → 동기화 → 마지막 내보내기: 성공`

**시험용 컨테이너는 안 거쳤습니다.** 원래 그러려고 했는데 `read` 결과를 보고
바꿨습니다 — CloudKit 에 데이터가 하나도 없어서, 최악의 경우(타입을 틀려서
컨테이너를 못 쓰게 됨) 비용이 "새 컨테이너 + 엔타이틀먼트 한 줄 + 재빌드"
뿐이었습니다. 시험용을 거치면 **항상** 빌드가 두 번인데, 바로 가면 잘 되면
한 번입니다. 최악이 같고 최선이 다르면 바로 가는 쪽이 낫습니다.

### 실제로 올린 기록 — 처음 두 번 (그 뒤로는 일상)

| 언제 | 무엇 | 확인 |
|---|---|---|
| 2026-09-07 | 레코드 타입 15개 (최초) | 앱에서 `마지막 내보내기: 성공` |
| 2026-09-07 | `Plan.updatedAt` 추가분 | `read` 로 Production 에 `CD_updatedAt TIMESTAMP` 확인 |

**두 번째는 절차가 그대로 돌았습니다.** 모델을 고치고 → CI 가 어긋남을 잡고 →
스키마를 다시 만들어 커밋 → `apply` → Deploy. 이제 이 길은 일상입니다.

*(2026-09-27 현재: 그 뒤로 스키마 파일을 스무 번 가까이 고쳐 올렸다 — `Household` 루트(2a),
`cloudkit.share` 시스템 타입(09-09), 마지막 묶음(09-10), 편집 권한, 종목별 지난 값
(`HoldingRecord`), 그리고 마지막이 **`HoldingNote`(187번, 빌드 111 전)** 다. 매번 CI 통과 →
`validate` → `apply` → 사람이 Deploy → TestFlight 순서. `apply` 가 초록이어도 로그를 읽는다
— [08 · 187번](08-feedback.md).)*

*(2026-11-05 현재: 마지막 Production Deploy 는 **10-15**(1.0.6 전, 계좌 `올해 납입액의 해`). 그 뒤 1.0.8 ~ 1.0.13 은 스키마를 바꾸지 않았다(`Tools/coredata/migration-baselines.txt` 의 "모델 그대로"). 모델은 `SlowRich 2` 판.)*

### ⚠️ 관리 토큰은 만료된다 — ~~첫 토큰은 2026-10-06 까지~~ 2026-09-29 갱신

CloudKit Console → Tokens 의 관리 토큰 `github-actions-slowrich` 에 **만료일**이 있다
(2026-09-28 사용자가 콘솔에서 확인: `Expires: 2026. 10. 06.`). 이 토큰은 저장소 시크릿
`CKTOOL_MGMT_TOKEN` 에 들어 있고 **`CloudKit 스키마` 워크플로 하나만** 쓴다.

| 만료되면 | 영향 |
|---|---|
| 앱 · 가족의 iCloud 동기화 · 공유 | **없다.** 앱은 사용자 각자의 iCloud 로 돈다. 이 토큰을 쓰지 않는다 |
| CI · TestFlight 빌드 | **없다.** 둘은 App Store Connect API 키(`APP_STORE_CONNECT_KEY_*`)를 쓴다 |
| `CloudKit 스키마` 워크플로 (`read` · `validate` · `apply`) | **인증에서 막힌다** — 모델에 칸을 더해 스키마를 다시 올려야 할 때만 문제가 된다 |

**새로 만드는 법 (5분)** — 스키마를 올려야 할 일이 생겼을 때, 또는 미리.

1. CloudKit Console → 오른쪽 위 계정 메뉴 → **Tokens** → `+ Create Management Token`
2. 이름은 같은 식으로(`github-actions-slowrich-2`), 만료는 **고를 수 있는 가장 긴 기간**
3. 만든 값을 복사 → GitHub 저장소 `Settings → Secrets and variables → Actions` →
   `CKTOOL_MGMT_TOKEN` 을 **Update** 로 덮어쓴다 (이름은 그대로)
4. `Actions → CloudKit 스키마 → read` 를 돌려 초록이면 끝
5. 옛 토큰은 휴지통으로 지운다

**2026-09-29 첫 갱신.** 위 순서대로 했고 `read` 가 초록, 로그에 스키마 본문이 찍혔다.
초록만 보지 않고 로그를 읽은 이유는 187번에서 배운 것 — 단계가 2초면 의심한다.
옛 토큰을 지운 뒤 `read` 를 한 번 더 돌려 **새 토큰만으로** 스키마 본문(`CD_Plan` ·
`CD_TodoItem` · `cloudkit.share` …)이 찍히는 것까지 확인했다.

> 곁가지: 이 워크플로 로그에 `Node.js 20 is deprecated … forced to run on Node.js 24`
> 경고가 있다(`actions/checkout@v4` · `actions/setup-node@v4`). 지금은 그대로 돈다.
> 워크플로를 고칠 일이 생기면 그때 `@v5` 로 올린다 — 워크플로 파일을 고치면 CI 가 돌므로
> 동결 중에는 따로 건드리지 않는다.

**User Token 은 건드리지 않는다.** 콘솔 맨 위의 User Token 은 개인 데이터베이스용이고 이
저장소는 쓰지 않는다. 화면 안내대로 저장소에 넣지도, 남에게 주지도 않는다.

### ⚠️ 모델을 고칠 때마다 다시 올려야 합니다

모델(`App/SlowRich.xcdatamodeld`)에 칸을 더하면 **Production 이 그 필드를 모릅니다.** 밀어 넣기가
실패하는데 앱은 로컬에 잘 저장하니 화면에서는 티가 안 납니다.

CI 가 막아 줍니다 — 모델과 `Tools/cloudkit/slowrich.ckdb` 가 어긋나면 빌드가
실패합니다. 그때는 이렇게 합니다.

```bash
python3 Tools/cloudkit/generate-ckdb.py > Tools/cloudkit/slowrich.ckdb
```

커밋 → `Actions → CloudKit 스키마 → apply` (allow_real 켜기) → Console 에서 Deploy.

**Production 스키마는 더하기만 됩니다.** 필드를 지우거나 타입을 바꿀 수 없으니,
모델에서 속성을 없애도 CloudKit 쪽에는 남습니다. 안 쓰는 필드는 무해합니다.

---

### 아래는 어떻게 됐는지의 기록입니다

> 이 아래는 **SwiftData 시절(2026-09-07 이전)** 에 쓴 기록이다. 지금 저장 계층은 Core Data 지만
> "Development 에서만 자동 생성, Production 은 사람이 Deploy" 라는 CloudKit 규칙은 같다.

### 왜 막히나

CloudKit 환경은 두 개고, 빌드 종류가 어느 쪽을 쓸지 정합니다.

| 빌드 | CloudKit 환경 |
|---|---|
| Xcode 에서 맥으로 직접 실행 (개발용 서명) | **Development** |
| TestFlight · App Store | **Production** |

SwiftData 는 **Development 환경에서만** 레코드 타입을 자동으로 만듭니다.
Production 에서는 앱이 타입을 만들 수 없고, 시도하면 이 오류가 납니다.

```
"Invalid Arguments" (12/2006)
server message = "Cannot create new type ... in production schema"
```

**엔타이틀먼트로 TestFlight 빌드를 Development 로 돌릴 수 없습니다.**
`com.apple.developer.icloud-container-environment` 를 `Development` 로 적어도
TestFlight·App Store 배포는 **항상** Production 을 씁니다. 애플이 그렇게
막아 둔 것이라 우회할 방법이 없습니다.
([Apple Developer Forums](https://developer.apple.com/forums/thread/707098))

그래서 맥으로 개발용 빌드를 한 번도 안 돌렸다면 Development 가 비어 있고,
콘솔의 **Deploy** 버튼은 "no changes are detected" 로 비활성입니다 —
**올릴 것이 없기 때문**입니다.

### 먼저 확인

<https://icloud.developer.apple.com> → 컨테이너 `iCloud.com.helpnara.slowrich`
→ **Schema** → **Record Types**

> ⚠️ **컨테이너를 반드시 확인하세요.** 이름이 비슷한 컨테이너가 여럿이면
> 엉뚱한 쪽을 보고 있기 쉽습니다. 실제로 이것이 원인이었던 사례가 있습니다
> ([forums/819507](https://developer.apple.com/forums/thread/819507)).

`CD_` 로 시작하는 타입 15개가 보여야 합니다. `CD_` 는 Core Data 가 자기가
관리하는 것을 구분하려고 붙이는 접두사이고, SwiftData 도 내부적으로 Core Data
를 쓰므로 같습니다. 필드도 `CD_속성이름` 이 됩니다.

**Development 에 있다면** — 배포만 하면 끝입니다.
**Schema** → **Deploy Schema Changes** → Development → Production → **Deploy**

### Development 도 비어 있다면 — 길 넷

| 방법 | 맥 | 품 | 위험 |
|---|---|---|---|
| **A. 맥을 한 번 빌린다** | 필요 | Xcode 설치까지 반나절 | **없음** |
| **B. CKTool JS 로 스키마를 밀어 넣는다** | **불필요** | 반나절 | 중간 (아래) |
| **C. 웹 콘솔에서 손으로 만든다** | **불필요** | 하루 | B 와 같고 노동만 많다 |
| **D. 미룬다** | — | 0 | 없음 |

#### A. 맥을 한 번 빌린다 — 가장 확실

`xcodegen generate` 후 Xcode 에서 ⌘R 한 번이면 Development 스키마가 **정확히**
생깁니다. 그다음 콘솔에서 Production 으로 배포합니다.
Xcode 내려받기(10GB 넘음)까지 치면 30분이 아니라 반나절로 잡는 편이 맞습니다.

#### B. CKTool JS — 맥 없이 가는 길 **(만들어 뒀습니다)**

애플이 스키마를 **텍스트 파일(`.ckdb`)** 로 다루는 도구를 둘 냅니다.

| 도구 | 어디서 도나 |
|---|---|
| `xcrun cktool` | **macOS + Xcode 전용** |
| **CKTool JS** | **Node.js** — 리눅스에서도 돈다 |

`cktool` 은 맥 전용이지만 **우리 GitHub Actions 러너가 맥**이라 그것도 쓸 수
있고, CKTool JS 는 아예 아무 데서나 돕니다
([Apple 샘플](https://github.com/apple/sample-cloudkit-tooling/blob/main/CKTool-JS/travis-ci/README.md)).

순서는 이렇습니다.

1. 웹 콘솔에서 **관리 토큰**을 발급합니다 (Settings → Tokens).
   저장소 시크릿 `CKTOOL_MGMT_TOKEN` 에 넣습니다 — TestFlight 키 넷과 같은 방식입니다
2. 모델에서 `.ckdb` 를 씁니다 (제가 씁니다)
3. CI 가 그 파일을 **Development 에** 적용합니다
4. 사용자가 웹 콘솔에서 **Deploy** 를 누릅니다

**두 도구 모두 Development 에만 쓸 수 있습니다.** Production 으로 올리는 것은
웹 콘솔의 Deploy 버튼뿐이라 4번은 사람이 해야 합니다 — 브라우저면 됩니다.

**위험이 어디 있나.** `.ckdb` 를 모델에서 손으로 옮겨 적어야 하는데, 필드 타입을
틀리면 (UUID 를 STRING 으로 적는 식) 동기화가 조용히 안 붙습니다. 그리고
**Production 스키마는 더하기만 되고 지우기가 안 됩니다.**

- 필드를 **빠뜨렸다** → 나중에 더하면 됩니다. 회복 가능
- 필드 **타입을 틀렸다** → 영구히 고칠 수 없습니다. 컨테이너를 새로 파야 합니다

**그래서 진짜 컨테이너에 바로 하지 않습니다.** 시험용 컨테이너
(`iCloud.com.helpnara.slowrich.schematest`) 를 웹에서 만들어 거기에 먼저
적용하고, 그 컨테이너를 보는 TestFlight 빌드를 한 번 올려 **동기화가 실제로
붙는지 확인**한 뒤 같은 파일을 진짜 컨테이너에 적용합니다. 왕복이 한 번 더
늘지만 되돌릴 수 없는 실수를 막습니다.

##### 만들어 둔 것

| 무엇 | 어디 |
|---|---|
| 스키마 파일 | `Tools/cloudkit/slowrich.ckdb` |
| **모델에서 그 파일을 만드는 스크립트** | `Tools/cloudkit/generate-ckdb.py` |
| CKTool JS 감싼 것 | `Tools/cloudkit/ck.mjs` |
| 워크플로 | `.github/workflows/cloudkit-schema.yml` (리눅스 러너) |

스키마 파일은 **손으로 쓰지 않고 모델에서 만들어 냅니다.** 필드가 백 개가
넘어서 손으로 옮기면 빠뜨리고, 나중에 `@Model` 을 고칠 때 또 어긋납니다.

```bash
python3 Tools/cloudkit/generate-ckdb.py > Tools/cloudkit/slowrich.ckdb
```

워크플로가 돌 때마다 커밋된 파일이 모델과 맞는지 대조해서, 어긋나면 경고를
남깁니다.

##### 사용자가 할 일은 둘뿐입니다

**하나 — 관리 토큰을 만들어 저장소에 넣습니다.** 한 번만 하면 됩니다.

1. <https://icloud.developer.apple.com> → 오른쪽 위 **Settings** → **Tokens**
2. **Management Token** 을 만들고 값을 복사합니다
3. GitHub 저장소 → Settings → Secrets and variables → Actions →
   **New repository secret** → 이름 `CKTOOL_MGMT_TOKEN`

팀 ID 는 이미 있는 `APPLE_TEAM_ID` 를 씁니다. 새로 넣을 것은 이 하나입니다.

**둘 — 마지막에 Deploy 버튼을 누릅니다.** 아래 순서의 4번입니다.

##### 순서

워크플로를 **Actions → CloudKit 스키마 → Run workflow** 로 돌립니다.
`container` 는 기본값이 시험용이라 그대로 두면 됩니다.

| | `action` | 무엇이 일어나나 | 위험 |
|---|---|---|---|
| 1 | `read` | 팀·컨테이너 목록과 **두 환경에 지금 무엇이 있는지** 읽습니다 | 없음 (읽기만) |
| 2 | `validate` | 스키마 파일 문법을 애플 서버로 검사합니다 | 없음 (쓰지 않음) |
| 3 | `apply` | 시험용 컨테이너의 **Development** 에 적용합니다 | 낮음 (Development 는 몇 번이든 다시) |
| 4 | — | 웹 콘솔에서 **Deploy Schema Changes** | 시험용 컨테이너라 괜찮음 |
| 5 | — | 시험용 컨테이너를 보는 TestFlight 빌드로 **동기화가 붙는지 확인** | — |
| 6 | `apply` + Deploy | 붙었으면 **진짜 컨테이너**에 같은 파일로 반복 | 5번에서 확인했으므로 낮음 |

**1번부터 하세요.** 쓰기 전에 지금 무엇이 있는지 봐야 합니다. 혹시 Development
에 이미 스키마가 있다면 4번(Deploy)만 누르면 끝입니다.

##### 무엇을 확신하지 못하나

스키마 파일을 애플 문서(WWDC19 *Using Core Data With CloudKit*)의 규칙대로
만들었지만, 두 가지는 확증하지 못했습니다. `generate-ckdb.py` 에 `UNCERTAIN`
으로 표시해 뒀습니다.

1. **UUID 속성**을 `STRING` 으로 봅니다. `BYTES` 일 가능성을 못 지웠습니다
2. **다대일 관계**를 `STRING`(상대의 UUID)으로 봅니다. 애플 설명이 "상대의
   UUID 를 그대로 들고 있는다" 이므로 `REFERENCE` 는 아닐 것입니다

`validate` 는 **문법만** 봅니다. Core Data 가 기대하는 모양인지는 알려 주지
않습니다. 그래서 5번(시험용 컨테이너 + 실제 빌드)이 진짜 검증입니다.
틀렸으면 시험용 컨테이너를 하나 더 만들어 다시 하면 됩니다 — 진짜 컨테이너는
멀쩡합니다.

#### C. 웹 콘솔에서 손으로

B 와 결과는 같고 레코드 타입 15개·필드 백여 개를 손으로 찍는 차이입니다.
**인덱스는 만들 필요가 없습니다** — 애플 엔지니어가 "private database 에서는
쿼리를 쓰지 않는다" 고 답했습니다
([forums/655392](https://developer.apple.com/forums/thread/655392)).
그래도 B 가 낫습니다. 파일은 다시 적용할 수 있지만 손으로 찍은 것은 못 되돌립니다.

#### D. 미룬다 — 기록은 잃지 않습니다

앱은 로컬에 정상 저장하고, 나중에 스키마가 Production 에 올라가면 그 시점부터
동기화가 시작됩니다. 다만 그 전에 앱을 지우면 그 기기의 기록은 사라지므로
**`설정 → 내보내기`(2.0 전 판은 `더보기 → 내보내기`) 로 JSON 백업을 받아 두세요.**

가족 공유(4차)는 동기화가 붙어야 시작할 수 있으니, 거기까지 갈 생각이면
A 나 B 중 하나는 해야 합니다.

모델을 바꿀 때마다(필드 추가 등) 다시 배포해야 합니다.

## 그 뒤로는

코드가 바뀔 때마다 **Run workflow** 버튼 하나면 새 빌드가 올라갑니다.
빌드 번호는 GitHub 실행 번호를 쓰므로 자동으로 증가합니다.

TestFlight 빌드는 **90일** 뒤 만료됩니다. 그 전에 새로 올리면 됩니다.

## 막힐 만한 곳

| 증상 | 원인과 해결 |
|---|---|
| `APP_STORE_CONNECT_KEY_P8 이 비어 있습니다` | 7단계 시크릿 누락. 이름 철자를 확인하세요 |
| `No profiles for 'com.helpnara.slowrich' were found` | 3단계 App ID 등록이 안 됐거나 번들 ID가 다릅니다 |
| `exportArchive The request timed out` 뒤에 `No profiles for 'com.helpnara.slowrich' were found` (`IPA 내보내기` 단계 · 아카이브는 통과) | 애플 서명 서버가 응답하지 않은 것입니다 — 설정 문제도 인증서 한도도 아닙니다. **같은 실행을 다시 돌리면 됩니다**(`rerun-failed-jobs` — 실행 번호가 같아 빌드 번호도 그대로). 12-16 빌드 202 에서 처음 만났고 두 번째 시도에 올라갔습니다 |
| `doesn't include the com.apple.developer.icloud-container-identifiers entitlement` | **2단계**를 안 했거나, 3단계에서 App ID 를 **등록한 뒤 편집 화면으로 다시 들어가 Configure 로 연결**하지 않았습니다 |
| App ID 만드는 화면에 `Configure` 버튼이 없다 | 정상입니다. 등록을 마치고 목록에서 그 App ID 를 다시 열면 나타납니다 |
| `Provisioning profile doesn't include the aps-environment entitlement` | 3단계에서 **Push Notifications** 를 체크하지 않았습니다 |
| `Your team has no devices from which to generate a provisioning profile` | 팀에 등록된 기기가 하나도 없습니다. 아래 **기기 등록** 절대로 아이폰을 등록하세요. 한 번만 하면 됩니다 |
| `conflicting provisioning settings ... Apple Distribution has been manually specified` | 자동 서명일 때는 인증서를 직접 지정할 수 없습니다. `project.yml` 에서 `CODE_SIGN_IDENTITY` 를 지우세요 |
| `entitlement 누락: ...` (워크플로가 스스로 낸 오류) | 서명은 됐는데 자격이 안 붙었습니다. **업로드 전에 막아 둔 것이니 이 상태로는 올라가지 않습니다.** `아카이브 entitlement 확인` 단계는 통과했는데 여기서 걸렸다면 내보내기 문제, 아카이브 단계에서 이미 걸렸다면 `CODE_SIGN_ENTITLEMENTS` 문제입니다 |
| `아카이브 단계에서 이미 iCloud 자격이 빠졌습니다` | 아카이브가 entitlements 를 안 박은 것입니다. 서명을 완전히 끄면(`CODE_SIGNING_ALLOWED=NO`) Xcode 의 `ProcessProductPackaging` 이 건너뛰어져 이렇게 됩니다 |
| `Ad Hoc code signing is not allowed with SDK 'iOS 18.5'` | 애드혹(`CODE_SIGN_IDENTITY=-`)은 iOS 기기 빌드에 쓸 수 없습니다. 자동 서명을 쓰세요 |
| `ITMS-90725: SDK version issue … built with the iOS 26.5 SDK. Starting April 2027 … iOS 27 SDK` (메일 · 업로드는 성공) | 2027-04 부터는 iOS 27 SDK(Xcode 27+) 빌드만 받는다는 예고. 러너를 `macos-26` 에서 **`xcode-27`** 이미지로 옮겼다(2026-11-19, [24](24-ios27-sdk.md)) — 워크플로 앞쪽 `Xcode 27 이상 선택` 이 27 미만을 업로드 전에 막는다 |
| `SDK version issue. This app was built with the iOS 18.5 SDK` (업로드 409) | 애플이 **iOS 26 SDK(Xcode 26+)** 빌드만 받습니다. 서명 문제가 아니라 러너 이미지 문제입니다 — 워크플로의 `runs-on` 이 `macos-26` 인지 보세요. 워크플로 앞쪽 `Xcode 26 이상 선택` 단계가 이걸 업로드 전에 잡습니다 |
| `Authentication credentials are missing or invalid` | 시크릿 세 개(`KEY_P8` · `KEY_ID` · `ISSUER_ID`)가 서로 맞는 짝인지 확인. 키를 새로 만들었으면 셋 중 둘이 바뀝니다 |
| `Cloud signing permission error` | **API 키 액세스가 `Admin` 이 아닙니다.** App Manager 로는 서명 자산을 만들 수 없습니다. 5단계를 다시 보고 키를 새로 만드세요 |
| `Cloud signing permission error` (키가 Admin 인데도) | App Store Connect → **비즈니스**(또는 계약·세금·거래) 에서 동의하지 않은 계약이 있는지 확인하세요. 미동의 계약이 있으면 클라우드 서명이 막힙니다 |
| `Missing required icon file` | 앱 아이콘 누락. `App/Assets.xcassets/AppIcon.appiconset` 에 1024×1024 PNG(알파 없음)가 있어야 합니다 |
| 업로드는 됐는데 TestFlight에 안 보임 | 애플 처리에 15분까지 걸립니다 |
| 빌드 번호 중복 오류 | 이미 올린 번호입니다. 다시 실행하면 새 번호가 붙습니다 |
| 앱은 켜지는데 `설정` 탭(2.0 전 판은 `더보기`) `동기화` 구역에 `이 기기에만 저장` | iCloud 자격이 빠진 빌드입니다. 앱이 죽지 않고 로컬로 열린 것이므로 기록은 남아 있습니다. 2·3단계를 마치고 새 빌드를 올리면 그대로 이어집니다 |
| 동기화가 `연결됨` 인데 다른 기기에 안 옴 | CloudKit 스키마가 Production 에 없습니다. 위 **CloudKit 스키마** 절에서 Record Types 부터 확인하세요 |
| 첫 TestFlight 빌드인데 동기화가 안 붙는다 | 정상입니다. 맥으로 개발용 빌드를 한 번도 안 돌렸다면 스키마가 아예 만들어진 적이 없습니다 (위 절) |

## 다음 단계

가족끼리 쓰는 동안은 TestFlight로 충분합니다.
누구나 다운로드할 수 있게 하려면 → [7. App Store 출시](07-app-store.md)

---

## 인증서가 꽉 찼습니다 (2026-09-07, 빌드 20에서 처음 만남)

> **11-21 다시 (빌드 156).** 하루에 TestFlight 를 여러 번(148~155) 돌린 뒤 한도에 닿았다. 사용자가 오래된 Apple Development 를 Revoke → 157 성공.
>
> **11-24 다시 (빌드 166).** 11-21 ~ 11-23 에 157 ~ 165 를 돌린 뒤 한도. 같은 방법으로 Revoke 를 사용자에게 부탁했다.
>
> **12-05 다시 (빌드 174).** 12-04 ~ 05 에 172 · 173 을 돌린 뒤 한도. 같은 방법으로 Revoke 를 사용자에게 부탁했다.
>
> **12-15 다시 (빌드 197).** 12-13 ~ 15 에 189 ~ 196 을 돌린 뒤 한도. 사용자가 Revoke → 198 성공. **열흘에 여덟 빌드쯤이 한도** 로 보인다.
>
> **12-16 미리 (빌드 204 앞).** 12-15 정리 뒤 이틀 사이 198 ~ 203 과 실패 한 번으로 일곱 번을 돌렸다. 여덟 번째인 204 를 올리기 전에 정리를 부탁했고(사용자: *"인증서 정리 완료"*) 204 는 한 번에 올라갔다. **닿기 전에 부탁하면 실패 한 번과 재실행을 아낀다 — 빌드 줄마다 "정리 뒤 몇 번째" 를 센다.**

아카이브 단계에서 이렇게 멈춥니다.

```
error: Choose a certificate to revoke. Your account has reached the maximum
       number of certificates. To create a new one, you must choose a
       certificate to revoke.
error: No profiles for 'com.helpnara.slowrich' were found
```

**코드 문제가 아닙니다.** GitHub 러너는 빌드마다 새 기계라 키체인이 비어 있고,
자동 서명이 그때마다 **Apple Development 인증서를 새로 발급**받습니다.
애플은 계정당 개발용 인증서 개수를 제한하므로 몇 번 돌리면 한도에 닿습니다.

### 고치는 법 — 오래된 인증서를 폐기합니다

1. [developer.apple.com/account/resources/certificates](https://developer.apple.com/account/resources/certificates)
2. **Apple Development** 로 걸러 목록을 봅니다 — `Created by Xcode` 가 여럿 보입니다
3. 최근 것 하나만 남기고 나머지를 골라 **Revoke**
4. `Actions → TestFlight 배포` 를 다시 실행합니다

**배포용(Apple Distribution) 인증서는 건드리지 마세요.** 폐기해도 앱이 죽지는
않지만(이미 서명된 빌드는 그대로 동작합니다) 다시 만들어야 합니다.

### 왜 자동으로 해결하지 않나

셋 다 막다른 길이었습니다.

| 시도 | 결과 |
|---|---|
| `CODE_SIGNING_ALLOWED=NO` 로 서명 없이 아카이브 | entitlements 가 앱에 안 박힌다 (iCloud 가 통째로 빠졌다) |
| `CODE_SIGN_IDENTITY` 를 배포용으로 강제 | 자동 서명과 충돌로 거부 |
| 애드혹 서명 | SDK 가 허용하지 않는다 |

인증서를 저장소 시크릿에 담아 재사용하는 길(`fastlane match` 같은)이 있지만,
서명 키를 저장소에 두는 값이 지금 얻는 것보다 큽니다. **몇 달에 한 번 폐기**
하는 쪽이 싸다고 봅니다.
