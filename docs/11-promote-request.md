# 11. 에디터 추천 신청서 초안 — App Store 프로모션 요청

> **12-25 확인 — 신청하는 길이 바뀌었다.** 아래의 웹 양식 주소(`developer.apple.com/contact/app-store/promote/`)는 이제 양식이 아니라
> 안내 페이지(`Getting featured on the App Store`)를 보여 준다. 신청은 **App Store Connect 의 `Featuring Nominations`** 에서 한다
> (역할: Account Holder · Admin · App Manager · Marketing). 종류는 `App Launch` · `App Enhancements`(업데이트) · `New Content` 셋 —
> 낸 뒤에는 못 바꾼다. 칸: 이름 · 설명 · 공개일 · 관련 앱 · 나라 · (선택) 앱 내 이벤트 · 참고 자료 URL 다섯까지 · 도움이 될 말.
> **미리 내는 기간:** 안내 페이지는 "최소 2주 전, 넓게 실리려면 석 달 전까지", 도움말은 3주라고 적는다(둘이 다르다 — 넉넉히 3주로 본다).
> 조건 목록은 없다("there's no checklist of requirements") — 편집자가 보는 것은 사용 경험 · UI 디자인 · 혁신 · 고유함 · 손쉬운 사용 ·
> 현지화 · 제품 페이지(스크린샷 · 미리 보기 · 설명 · 평점). 답장 · 보장은 없다.
> **그래서 2.0(12-25 공개)은 이미 나가 미리 내는 기간을 못 맞춘다** — 다음 큰 업데이트(2.1) 공개 3주 전에 `App Enhancements` 로 내는 것이 맞는 길이다.
> 아래 영어 본문은 그때 설명 칸에 맞게 줄여 쓴다. (도움말 쪽 사실은 페이지가 길어 요약으로 읽었다 — 낼 때 화면에서 다시 본다.)

## ★ 2.1 신청 — `App Enhancements` (2026-12-27 사용자: *"에디터 추천을 2.1에 신청하자."*) — ✅ **12-27 신청 끝**

**순서(한국 시간).** ① 신청을 먼저 낸다(App Store Connect → `Featuring Nominations` → `App Enhancements`) ② 그동안 2.1(TestFlight 211)을 쓰며 고친다
③ ~~01-11 주에~~ **01-02(토) 첫 주간 점검까지 써 본 뒤** 심사 제출 — **수동 출시**(12-27 사용자 — 그날 18:00 알림) ④ 공개일에 `이 버전 출시`. 신청은 공개 3주 전이 안전하다 — **12-30 까지 내면 공개일은 2027-01-20(수)** 로 잡는다
(권하는 날 — 사용자가 바꾸면 여기와 [05](05-roadmap.md) 출시 일정을 함께 고친다). 칸 이름은 낼 때 화면에서 다시 본다(12-25 에 요약으로만 읽었다).

| 칸 | 넣을 것 |
|---|---|
| 종류 | `App Enhancements` (낸 뒤에는 못 바꾼다) |
| 이름 | `Slow Rich 2.1 — Stay on plan` |
| 공개일 | 2027-01-20 |
| 관련 앱 · 나라 | 느린 부자 · 대한민국 |
| 참고 URL (다섯까지) | <https://apps.apple.com/kr/app/id6809116693> · <https://helpnara.github.io/Asset-management/> · <https://helpnara.github.io/Asset-management/privacy-policy/> · (선택) 유튜브 1분 사용법 영상 주소 |

**설명 (English)**

```
Slow Rich turns retirement planning into a weekly family habit. Every Saturday
the family writes down their balances by hand — by design the app does not link
to banks or fetch quotes — and sees one line against the plan, all the way to
retirement.

Version 2.1 is about staying on plan. A plan is an anchor: it should not move
every time life does. When a family saves less (or more) than planned, they note
the actual amount separately instead of editing the plan. The plan line stays
where it was, and the app says the gap in plain words — "saving ₩500,000 less
than planned each month, 4 months now" — and shows how much of the gap is missed
saving and how much is the market. Only after six months off plan does it ask
once: return to the plan, or revise it.

Also new this winter (2.0, Dec 25): a year-end review that ends with next
year's plan, and clearer charts.

Free. No ads, no purchases, no server, no analytics — "Data Not Collected".
Data stays on the device and in the user's own iCloud; family members share one
plan through CloudKit sharing.
```

**도움이 될 말 (English)**

```
• Timing: January is when Korean households set the year's saving plan and file
  the year-end tax settlement. 2.1 ships on Jan 20 for that moment.
• Different by design: no bank linking. Writing the number yourself is the
  habit; the app makes that three-minute ritual pleasant.
• Family-first: CloudKit sharing with per-member edit permissions — parents and
  grown children see one plan.
• Privacy as architecture: zero outbound network calls.
• Native throughout: SwiftUI, Swift Charts, Core Data + CloudKit, Dynamic Type,
  light and dark, iPhone and iPad.
• (optional) Made by one family for its own retirement plan, without a Mac —
  built, tested and shipped entirely through CI.
```

**한국어(뜻 맞추기용).** 느린 부자는 노후 준비를 매주의 가족 습관으로 만듭니다. 2.1 은 "계획을 따라가기" 입니다 — 계획은 닻이라 자주 움직이면 안 됩니다.
계획보다 덜(더) 넣게 되면 계획을 고치지 않고 실제 금액을 따로 적습니다. 계획선은 그대로 있고, 앱이 차이를 말로 알려 주며("계획보다 매달 50만원 덜 넣는 중 ·
4달째") 그 차이가 덜 넣은 몫인지 시장인지 나눠 보입니다. 여섯 달 넘게 어긋났을 때만 한 번 묻습니다 — 다시 계획대로, 아니면 계획 수정. 예시 금액이다.

**낸 뒤 할 일.** 제출 때 스토어 스크린샷 한 장을 2.1 의 `실제 넣는 금액` · `지금 할 일` 줄로 바꿀지 정한다(편집자는 제품 페이지를 본다) · 새로운 기능 글 · 프로모션 텍스트를 같은 말로.

---

~~출시 2주 전에~~ **1.0 은 10-07 공개됐다 — 다음 큰 업데이트 · 연초 시즌 2주 전에** <https://developer.apple.com/contact/app-store/promote/> 에서 낸다
(docs/10 §5). **12-21 에 상기한다** — 신년 프로모션 텍스트와 함께 연초 시즌 전에 낸다. 양식은 영어가 안전하다. 아래 영어를 붙여 넣고, 한국어는 뜻을
맞추기 위한 것이다. 실제 금액 · 가족 이름은 어디에도 없다.

## 기본 정보

| 항목 | 값 |
|---|---|
| App name | 느린 부자 (Slow Rich) |
| Bundle ID | com.helpnara.slowrich |
| Platform | iPhone · iPad |
| Price | Free, no ads, no in-app purchases |
| Category | Finance (secondary: Productivity) |
| Release date | ~~2026년 10월 셋째 주~~ ~~10월 하순 이후~~ ~~10월 둘째 주 이후~~ **10월 첫째 주 제출 · 수동 출시** — 10-03 사용자 결정 (App Store 로 내면서 고친다) (심사 통과 뒤 수동 출시, [로드맵](05-roadmap.md) 최신) → **10-07 공개**. 지금 공개된 판 1.0.13(11-01) |
| App Store | <https://apps.apple.com/kr/app/id6809116693> |
| Storefront | Korea (한국어) |
| Contact | kyunglagkwon@gmail.com |

## 한 문단 소개 (English)

```
Slow Rich turns retirement planning into a weekly habit. Every Saturday,
the family writes down their asset balances by hand — the app deliberately does
not fetch quotes or connect to banks — and those numbers are drawn as a single
trajectory against the plan line, all the way past retirement to age 100.
Family members share one plan through CloudKit sharing: each sees
their own line and the household total on the same screen. There is no server,
no analytics, no advertising; data lives only on the device and in the user's
own iCloud. Built-in diagnostics (the 4% rule, real-estate share, country
allocation, tax-advantaged account order) watch the plan and say plainly when
something needs action — with the reasoning behind each rule one tap away.
```

## 왜 추천할 만한가 (English, 항목별)

```
• A different answer to "finance app": no bank linking by design. Writing the
  number yourself is the habit; the app makes that three-minute ritual pleasant
  and shows what it adds up to over 23 years.
• Family-first: CloudKit sharing with per-member edit permissions, so a spouse
  or grown child edits only their own accounts. Streaks are counted per person.
• Privacy as architecture, not a policy: zero outbound network calls. The App
  Privacy label is "Data Not Collected" — and it is literally true.
• Native throughout: SwiftUI, Swift Charts, Core Data + NSPersistentCloudKitContainer,
  Dynamic Type (up to xxxLarge), light and dark, iPhone and iPad, local
  notifications only.
• Honest math: deterministic projection plus a 1,000-path Monte Carlo band,
  computed in integer minor units (no floating-point money), with tests.
• A printable one-page plan (PDF) — the family's retirement plan on the fridge.
```

## 한국어 (뜻 맞추기용)

느린 부자는 노후 준비를 매주의 습관으로 만드는 앱입니다. 매주 토요일
가족이 자산을 직접 적습니다 — 시세도 은행 연동도 일부러 하지 않습니다 — 그
숫자가 계획선과 함께 은퇴를 지나 100세까지 하나의 궤적으로 그려집니다.
가족 넷이 CloudKit 공유로 한 계획을 봅니다. 서버 · 분석 · 광고가 없고 자료는
기기와 본인 iCloud 에만 있습니다. 4% 규칙 · 부동산 비중 · 국가 배분 ·
세제혜택 계좌 순서를 앱이 지켜보고, 할 일이 있으면 이유와 함께 말합니다.

## 첨부

- 스크린샷 5장 (`screenshots/appstore/store/iphone/`, `…/ipad/`) —
  `Actions → App Store 스크린샷` 워크플로가 만든다 (docs/07 4단계).
- 앱 아이콘 1024 (`App/Assets.xcassets/AppIcon.appiconset/icon-1024.png` — `Tools/make-icon.py` 산출물).
- ~~미리보기 영상 15초는 선택 — 있으면 좋다.~~ **있다** — 아이폰 886×1920 · 아이패드 1200×1600 (10-12 올림, 1.0.6 과 함께 공개 · [Tools/preview](../Tools/preview/README.md)).

## 출시한 뒤에도 낼 수 있나 (2026-09-29 사용자 질문)

**낼 수 있다.** 이 양식은 곧 나올 앱만이 아니라 **이미 나온 앱과 그 업데이트**도 받는다.
다만 편집자가 보는 것은 "지금 무엇이 새로운가" 라서, 출시한 뒤에는 **의미 있는 업데이트
(예: 1.1)나 계기(연초 · 연말정산 시즌)** 에 맞춰 내는 편이 받아들여질 여지가 크다.
애플의 권장은 출시 · 업데이트 몇 주~몇 달 전이다. 그래서 길은 둘이다.

| 길 | 언제 | 무엇을 적나 |
|---|---|---|
| 출시 전에 낸다 | 출시 예정일을 정한 직후 | 이 초안 그대로 + 예정일 |
| 출시 뒤에 낸다 | 다음 큰 업데이트 2주~ 전, 또는 1월 "올해는 노후 준비" 시즌 전 | 초안 + 그 업데이트에서 새로 된 것 |

양식의 칸 · 정책은 바뀔 수 있으니 낼 때 <https://developer.apple.com/contact/app-store/promote/>
에서 다시 본다.

## 낼 때 주의

- "featured" 를 부탁하는 글이 아니라 **무엇이 다른가** 를 적는 글이다. 위
  항목별 글이 그것이다.
- 출시일이 정해진 뒤에 낸다. 심사 통과 → 출시일 확정 → 신청.
- 답이 없는 것이 보통이다. 실리면 그날 다운로드가 열 배 뛴다 — 그 날
  문의 메일에 답할 시간을 비워 둔다.
