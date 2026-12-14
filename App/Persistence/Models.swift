import Core
import Foundation
import CoreData

// CloudKit 미러링 제약을 처음부터 지킨다 (ADR-0001):
// 유니크 제약 없음 · 모든 속성에 기본값 · 모든 관계 옵셔널.
// 나중에 켜려면 스키마를 다시 만들어야 하므로 지금 지킨다.

extension Member {
    convenience init(context: NSManagedObjectContext, name: String = "", roleNote: String = "", birthYear: Int = 1990,
         birthMonth: Int = 1, taxResidency: TaxResidency = .korea,
         targetRetirementAge: Int = 65, colorIndex: Int = 0, sortIndex: Int = 0) {
        self.init(context: context)
        self.name = name
        self.roleNote = roleNote
        self.birthYear = birthYear
        self.birthMonth = birthMonth
        self.taxResidencyRaw = taxResidency.rawValue
        self.targetRetirementAge = targetRetirementAge
        self.colorIndex = colorIndex
        self.sortIndex = sortIndex
    }
}

extension Account {
    convenience init(context: NSManagedObjectContext, name: String = "", institution: String = "",
         kind: AccountKind = .general, owner: Member? = nil, sortIndex: Int = 0) {
        self.init(context: context)
        self.ownerID = owner?.id
        self.name = name
        self.institution = institution
        self.kindRaw = kind.rawValue
        self.owner = owner
        self.sortIndex = sortIndex
    }
}

extension Holding {
    convenience init(context: NSManagedObjectContext, name: String = "", assetClass: AssetClass = .equity,
         instrumentType: InstrumentType = .stock, listingCountryCode: String = "KR",
         status: HoldingStatus = .accumulating, cadence: EntryCadence = .weekly,
         valueMinor: Int = 0, account: Account? = nil, sortIndex: Int = 0) {
        self.init(context: context)
        self.accountID = account?.id
        self.name = name
        self.assetClassRaw = assetClass.rawValue
        self.instrumentTypeRaw = instrumentType.rawValue
        self.listingCountryCode = listingCountryCode
        self.statusRaw = status.rawValue
        self.cadenceRaw = cadence.rawValue
        self.valueMinor = valueMinor
        self.account = account
        self.sortIndex = sortIndex
    }
}

// MARK: - enum 접근자
//
// 저장은 String rawValue 로 한다 (스키마 안정성 + CloudKit 호환).
// 화면 코드가 rawValue 를 직접 만지지 않도록 확장에서 감싼다.

extension Member {
    var taxResidency: TaxResidency {
        get { TaxResidency(rawValue: taxResidencyRaw) ?? .korea }
        set { taxResidencyRaw = newValue.rawValue }
    }

    var age: Int {
        let now = Calendar.app.dateComponents([.year, .month], from: .now)
        guard let year = now.year, let month = now.month else { return 0 }
        return (year - birthYear) - (month < birthMonth ? 1 : 0)
    }

    /// 이 사람이 은퇴하는 해 (docs/08-feedback.md 38번).
    ///
    /// `targetRetirementAge` 를 입력받아 놓고 **계산에 한 번도 안 썼다.**
    /// 은퇴 시점이 계획의 값 하나뿐이라, 부부의 은퇴 시기가 다른데도 궤적은
    /// 그것을 몰랐다. 구성원 궤적과 1페이지 미니 차트가 이 값을 쓴다.
    ///
    /// 이미 지난 나이를 적어 두었으면 올해로 본다 — 과거로 은퇴시킬 수는 없다.
    var retirementYear: Int {
        let thisYear = Calendar.app.component(.year, from: .now)
        return max(birthYear + targetRetirementAge, thisYear)
    }

    var sortedAccounts: [Account] {
        // Core Data 의 일대다는 `NSSet?` 이다. 여기 한 곳에서만 푼다.
        // **지운 것은 빼고 준다** (178번). `context.delete` 와 저장 사이의 한
        // 박자 동안 관계에는 그 객체가 남아 있고, 값은 이미 비어 있다 —
        // 화면이 그 사이에 그리면 이름도 금액도 없는 줄이 반짝 스쳤다.
        (accounts as? Set<Account> ?? []).filter { !$0.isDeleted }
            .sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
    }
}

extension Account {
    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .general }
        set { kindRaw = newValue.rawValue }
    }

    /// `annualContributionYear` 가 0 인 값(모델 2판 전에 적은 것)이 속한 해 (199번 B2). 2판이 나간 해다.
    static let legacyContributionYear = 2026

    /// 납입액이 속한 해.
    var contributionYear: Int {
        annualContributionYear == 0 ? Self.legacyContributionYear : annualContributionYear
    }

    /// **그해의 납입액** (199번 B2). 해가 바뀌면 지난해 납입은 0 으로 센다 — 값을 지우지 않는다.
    /// 예전에는 안내에 "해가 바뀌면 0 으로 되돌립니다" 라고 적어 놓고 아무도 안 되돌려, 1월에 자산
    /// 진단이 지난해 납입으로 "한도를 다 채웠다" 고 말할 참이었다.
    func contributedMinor(in year: Int) -> Int {
        contributionYear == year ? annualContributionMinor : 0
    }

    /// **올해 한도를 채웠나** (265 · 266 · 267번). `진단 기준 → 세제혜택 계좌` 에 적은 `올해 넣은 돈` 이 한도에 닿았으면 —
    /// 그 줄의 `다 채움` 과 자산 탭의 `한도 채움` 띠지가 같은 판정을 읽는다. 두 곳이 서로 다른 말을 하지 않게.
    /// 해가 바뀌면 그해 납입액이 0 으로 세어져 저절로 풀린다.
    var isFilledThisYear: Bool {
        annualLimitMinor > 0 && contributedMinor(in: Calendar.app.component(.year, from: .now)) >= annualLimitMinor
    }

    var sortedHoldings: [Holding] {
        // 지운 것은 빼고 준다 (178번). 위 `sortedAccounts` 와 같은 이유다.
        (holdings as? Set<Holding> ?? []).filter { !$0.isDeleted }
            .sorted { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
    }
}

extension Holding {
    var assetClass: AssetClass {
        get { AssetClass(rawValue: assetClassRaw) ?? .equity }
        set { assetClassRaw = newValue.rawValue }
    }

    var instrumentType: InstrumentType {
        get { InstrumentType(rawValue: instrumentTypeRaw) ?? .stock }
        set { instrumentTypeRaw = newValue.rawValue }
    }

    var status: HoldingStatus {
        get { HoldingStatus(rawValue: statusRaw) ?? .accumulating }
        set { statusRaw = newValue.rawValue }
    }

    var cadence: EntryCadence {
        get { EntryCadence(rawValue: cadenceRaw) ?? .weekly }
        set { cadenceRaw = newValue.rawValue }
    }

    /// **이번 주 점검에서 물어볼 종목인가** (docs/08-feedback.md 92번, B7).
    /// 매주는 늘, 고정은 안, 월 1회는 **그 달에 아직 안 적었으면**. 예전에는
    /// 고정만 건너뛰고 월 1회를 매주 세어 "내 몫 N건" 이 실제보다 컸다.
    func isDue(asOf now: Date = .now, calendar: Calendar = .app) -> Bool {
        switch cadence {
        case .weekly: return true
        case .fixed: return false
        case .monthly:
            // **그 달에 값을 실제로 적었을 때만** 빠진다 (108번). "변동 없음" 으로
            // 지나간 것은 적은 것이 아니다 — 안 그러면 하나를 적고 끝낸 뒤 다시
            // 열면 나머지 월 1회 종목이 전부 사라진다. 실제로 적었는지는 기준값과
            // 현재값이 다른지로 본다 (기준값은 이번 주 처음 손댈 때 옮겨진다).
            guard let last = lastEnteredAt,
                  calendar.isDate(last, equalTo: now, toGranularity: .month) else { return true }
            return lastEnteredValueMinor == valueMinor
        }
    }

    /// 이번 주에 (누군가) 적었나.
    func wasEntered(thisWeekOf now: Date = .now, calendar: Calendar = .app) -> Bool {
        (lastEnteredAt ?? .distantPast) >= ReviewWeek.anchor(for: now, calendar: calendar)
    }

    /// **기준값은 이번 주에 처음 손대기 직전의 값이다** (90 · 91번).
    ///
    /// 예전에는 점검을 끝낼 때 기준값을 새 값으로 덮어써서, 같은 주에 다시 열면
    /// 전부 "변동 없음" 이었고 자산 탭도 증감을 보일 수 없었다. 이제 값이 이번 주
    /// 처음 바뀌는 순간 그 직전 값을 기준값으로 옮기고, 그 주 안에서는 다시
    /// 안 옮긴다. 점검을 끝낼 때는 시각만 찍는다. 스키마는 그대로다.
    func rollBaselineIfNewWeek(asOf now: Date = .now) {
        if !wasEntered(thisWeekOf: now) {
            lastEnteredValueMinor = valueMinor
            lastEnteredAt = now
        }
    }

    /// 자산 탭 행에 보이는 이번 주 증감. 이번 주에 적힌 것만 — 안 적혔으면 nil.
    var deltaThisWeekMinor: Int? {
        guard wasEntered(thisWeekOf: .now), lastEnteredValueMinor != 0 else { return nil }
        let delta = valueMinor - lastEnteredValueMinor
        return delta == 0 ? nil : delta
    }

    /// 사용자가 적어 넣은 그대로. **언제나 원화다** — 해외 종목도 원화로 환산해서
    /// 적는다. 환율을 앱이 다루지 않는 이유는 ADR-0005 에 적혀 있다.
    var value: Money { Money(minorUnits: valueMinor, currency: .krw) }

    /// 미국 세적자가 한국 상장 ETF를 들고 있는가 (PFIC).
    /// 저장은 막지 않고 경고만 한다 — 예외는 항상 있고 사용자가 자기 돈의 주인이다.
    var violatesPFIC: Bool {
        guard let residency = account?.owner?.taxResidency else { return false }
        return residency.isSubjectToPFIC
            && instrumentType == .etf
            && listingCountryCode == "KR"
    }

    /// **투자 국가** (273번) — 돈이 실제로 걸린 나라. 빈 칸이면 상장 국가와 같다.
    /// `TIGER 미국S&P500` 은 상장 한국 · 투자 미국. 지역 비중 · 국가 배분이 이것을 읽고, PFIC 는 상장 국가를 읽는다.
    var investmentCountry: String {
        get { investmentCountryCode.isEmpty ? listingCountryCode : investmentCountryCode }
        // 상장 국가와 같으면 비워 둔다 — 상장 국가를 나중에 고쳐도 따라가게.
        set { investmentCountryCode = newValue == listingCountryCode ? "" : newValue }
    }

    /// 계산 계층으로 넘길 납작한 값 타입 (ADR-0002).
    func position() -> Position? {
        guard let account, let owner = account.owner else { return nil }
        return Position(
            memberID: owner.id,
            accountID: account.id,
            assetClass: assetClass,
            // 국가 비중 · 국가 배분은 투자 국가로 (273번).
            countryCode: investmentCountry,
            value: value,
            isLiability: account.kind.isLiability,
            countsAsInvestable: account.kind.countsAsInvestable,
            // 부동산 비중 진단이 세는 몫 (257번) — 받을 돈은 투자자산이 아니어도 여기 안 든다.
            isIlliquid: account.kind == .realEstate || account.kind == .leaseDeposit,
            equityShareBP: equityShareBP
        )
    }

    /// **혼합형 펀드인가** (258번) — 주식 · 채권 종목에 주식 비중을 적었다.
    var isMixedFund: Bool { MixedFund.isMixed(assetClass, equityShareBP: equityShareBP) }

    /// 자산군 조각 — 혼합형이면 주식 · 채권 둘, 아니면 하나 (258번).
    var assetClassParts: [(assetClass: AssetClass, value: Int)] {
        MixedFund.parts(value: valueMinor, assetClass: assetClass, equityShareBP: equityShareBP)
    }
}

extension Array where Element == Member {
    /// **가족 대표** — 구성원 순서의 첫 사람 (docs/08-feedback.md 168번).
    ///
    /// 따로 저장하는 칸이 아니다. `자산 → 구성원 순서 바꾸기` 로 맨 위에 둔
    /// 사람이 대표다 — 1페이지 로드맵의 나이(27번)가 처음부터 이 규칙이었고,
    /// 계획 탭의 은퇴 목표 나이도 같은 규칙을 쓴다. 칸을 하나 더 두면 스키마
    /// (3중 대조 + CloudKit 재배포)가 늘고, 정하는 자리가 둘이 된다.
    var familyHead: Member? {
        self.min { ($0.sortIndex, $0.createdAt) < ($1.sortIndex, $1.createdAt) }
    }
}

