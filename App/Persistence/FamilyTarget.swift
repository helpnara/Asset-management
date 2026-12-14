import Core
import Foundation
import CoreData

/// 가족 전체를 가로지르는 목표 — 지역과 자산군 (docs/08-feedback.md 15번).
///
/// 계좌 안 종목 목표(`Holding.targetWeightBP`)와는 **다른 질문**이다.
/// 저쪽은 "이 계좌를 무엇으로 채울까", 이쪽은 "우리 집 돈 전부에서 미국이
/// 몇 %인가 · 부동산이 몇 %인가" 다. 계좌 구조를 가로지르므로 계좌 목표를
/// 아무리 잘 세워도 이 질문에는 답이 안 나온다.
///
/// 목표를 안 적어도 된다. 그러면 화면은 실제 비중만 보여준다.
extension FamilyTarget {
    convenience init(context: NSManagedObjectContext, dimension: Dimension = .assetClass, key: String = "", targetBP: Int = 0) {
        self.init(context: context)
        self.dimensionRaw = dimension.rawValue
        self.key = key
        self.targetBP = targetBP
    }

    enum Dimension: String, CaseIterable, Identifiable {
        case region
        case assetClass

        var id: String { rawValue }

        var label: String {
            switch self {
            case .region: return "지역"
            case .assetClass: return "자산군"
            }
        }

        var footnote: String {
            switch self {
            case .region:
                return "투자자산을 투자 국가로 가릅니다 — TIGER 미국S&P500 처럼 한국에 상장한 미국 지수 ETF 는 미국입니다. 부동산 · 전월세보증금 · 받을 돈은 빼고 잽니다. 자산 진단의 국가 배분과 같은 기준입니다. 예적금처럼 상장되지 않은 것은 한국으로 잡힙니다."
            case .assetClass:
                return "투자자산을 자산군으로 가릅니다 — 지역과 같은 분모입니다. 부동산 · 전월세보증금 · 받을 돈은 맨 아래 한 줄로 따로 적습니다. 같은 자산군이 여러 계좌에 흩어져 있어도 하나로 합칩니다."
            }
        }
    }

    var dimension: Dimension {
        get { Dimension(rawValue: dimensionRaw) ?? .assetClass }
        set { dimensionRaw = newValue.rawValue }
    }
}

// MARK: - 4층 · 계좌 안의 종목 (여기에만 목표가 붙는다)

extension Account {
    /// 이 계좌의 자산 합계. 부채 계좌면 절댓값이다.
    var totalMinor: Int {
        sortedHoldings.reduce(0) { $0 + $1.valueMinor }
    }

    /// 비중을 재는 종목 (값이 0이 아닌 것).
    var weightedHoldings: [Holding] {
        sortedHoldings.filter { $0.valueMinor != 0 }
    }

    private var allocationEntries: [Allocation.Entry] {
        weightedHoldings.map { holding in
            Allocation.Entry(label: holding.weightLabel,
                             amount: holding.value,
                             targetBP: holding.targetWeightBP)
        }
    }

    /// **계좌 안 종목 비중.** 분모는 이 계좌의 합계다.
    ///
    /// 계좌마다 투자 목적과 규모가 다르므로 계좌를 넘어 합치지 않는다 —
    /// 같은 종목이 IRP·연금저축·ISA 에 흩어져 있어도 각 계좌 안에서 따로 잰다.
    /// `overrides` 는 화면이 아직 모델에 안 쓴 초안 — 라벨(종목 이름)별 목표 bp
    /// (169번 후속). 손잡이를 누르는 동안 비중 표기가 초안을 따라 움직이게.
    func holdingSlices(tolerance: Allocation.Tolerance,
                       overrides: [String: Int] = [:]) -> [Allocation.Slice] {
        guard weighsHoldings else { return [] }
        let entries = allocationEntries.map { entry -> Allocation.Entry in
            guard let bp = overrides[entry.label] else { return entry }
            return Allocation.Entry(key: entry.key, label: entry.label, amount: entry.amount, targetBP: bp)
        }
        return Allocation.slices(entries, tolerance: tolerance)
    }

    /// 적어 둔 목표의 합. **100%(10,000)여야 한다** — 계좌 안 종목 비중의 합이
    /// 100%가 되는 것이 이 층의 규칙이다. 아니면 화면이 눈에 띄게 적는다.
    var targetSumBP: Int { Allocation.targetSumBP(allocationEntries) }

    /// **계좌 안 비중을 재는 것이 뜻이 있는 계좌인가** (docs/08-feedback.md 19번).
    ///
    /// `받을 돈` 계좌는 종목 자리에 **빌려준 사람들**이 늘어선다. 그 안에서
    /// "누가 몇 %" 를 따지는 것은 뜻이 없고, 목표를 세울 것도 없다 —
    /// 받을 돈은 나눠 담는 것이 아니라 받아 내는 것이다.
    ///
    /// **현금성 계좌도 아니다** (64번). 전월세보증금·주택청약·연금저축보험처럼
    /// 종목 자리에 "납입금"·"보증금" 한 줄만 있는 계좌, 또는 담긴 것이 전부
    /// 현금성인 계좌에는 나눠 담을 것이 없다. 목표를 물으면 `100/100%` 와
    /// `목표 비중` 버튼이 뜻 없이 붙는다. 예금 계좌에 예금 여러 건이 있어도
    /// 마찬가지다 — 비중은 "얼마씩 굴리나" 가 아니라 "무엇에 굴리나" 의 물음이다.
    var weighsHoldings: Bool {
        guard kind != .receivable, !kind.isLiability, kind.returnProfile != .fixed else { return false }
        let weighted = weightedHoldings
        guard !weighted.isEmpty else { return true }
        return !weighted.allSatisfy { $0.assetClass.isCashLike || $0.instrumentType == .cash }
    }

    /// 목표 비중 화면을 열 수 있나. 종목이 하나면 100% 라 세울 것이 없다 (64번).
    var canSetTargets: Bool { weightedHoldings.count > 1 && weighsHoldings }

    /// 목표를 **세워야 하나.**
    ///
    /// 종목이 하나뿐인 계좌는 자동으로 100%라 세울 것이 없다 — 전월세보증금·
    /// 연금보험·IRP 처럼 한 칸짜리 계좌에까지 `목표 미완` 을 달면 영영 지워지지
    /// 않는 빨간 배지가 된다. 나중에 종목을 더 담으면 그때 배지가 뜬다.
    var needsTargets: Bool { weightedHoldings.count > 1 && weighsHoldings && !isArchived }

    /// 목표를 세워야 하는데 합이 100%가 아닌가.
    var hasIncompleteTargets: Bool { needsTargets && targetSumBP != 10_000 }
}

extension Holding {
    /// 비중을 잴 때 쓰는 이름. 빈 이름도 한 칸을 차지해야 합계가 맞는다.
    var weightLabel: String { name.isEmpty ? "이름 없음" : name }

    /// 이 종목이 **자기 계좌 안에서** 어느 상태인가.
    func driftSlice(tolerance: Allocation.Tolerance) -> Allocation.Slice? {
        account?.holdingSlices(tolerance: tolerance).first { $0.label == weightLabel }
    }
}

// MARK: - 3층 · 구성원 안의 계좌 (목표 없음)

extension Member {
    /// 이 사람의 자산 합계 (부채 제외).
    var assetTotalMinor: Int {
        sortedAccounts
            .filter { !$0.isArchived && !$0.kind.isLiability }
            .reduce(0) { $0 + $1.totalMinor }
    }

    /// 이 사람의 순자산 (자산 − 부채). `Rollup.netWorth` 를 사람 단위로 잘라
    /// 낸 것이다 — 가족 순자산에서 이 사람의 비중을 낼 때 분자와 분모가 같은
    /// 셈법이어야 한다 (docs/08-feedback.md 51번).
    var netTotalMinor: Int {
        sortedAccounts
            .filter { !$0.isArchived }
            .reduce(0) { $0 + ($1.kind.isLiability ? -$1.totalMinor : $1.totalMinor) }
    }

    /// **계좌 비중.** 분모는 이 사람의 자산 합계다.
    ///
    /// **목표를 두지 않는다.** 계좌 잔고는 급여와 납입 한도가 정하는 것이라
    /// 사람이 비율로 고를 수 있는 값이 아니다. 지금 어떻게 나뉘어 있는지를
    /// 보여 주기만 한다.
    var accountSlices: [Allocation.Slice] {
        let entries = sortedAccounts
            .filter { !$0.isArchived && !$0.kind.isLiability && $0.totalMinor != 0 }
            .map { account in
                // **열쇠는 계좌 자신이다.** 이름이 같아도 다른 계좌이므로
                // 합쳐지면 안 된다 (docs/08-feedback.md 30번).
                Allocation.Entry(key: account.id.uuidString,
                                 label: account.weightLabel,
                                 amount: Money(minorUnits: account.totalMinor, currency: .krw),
                                 targetBP: nil)
            }
        return Allocation.slices(entries)
    }

    /// 비중을 재는 대상 종목 (부채 계좌 제외, 값이 있는 것).
    var investableHoldings: [Holding] {
        sortedAccounts
            .filter { !$0.isArchived && !$0.kind.isLiability }
            .flatMap(\.weightedHoldings)
    }

    var investableHoldingCount: Int { investableHoldings.count }

    /// 목표를 아직 안 정한 종목 수. **이것도 알림거리다.**
    ///
    /// 종목이 하나뿐인 계좌는 세지 않는다 — 자동으로 100%라 정할 것이 없다.
    var untargetedHoldingCount: Int {
        sortedAccounts
            .filter(\.needsTargets)
            .flatMap(\.weightedHoldings)
            .filter { $0.targetWeightBP == nil }
            .count
    }

    /// 목표에서 벗어난 종목 수. 계좌마다 따로 세어 더한다.
    func driftingHoldingCount(tolerance: Allocation.Tolerance) -> Int {
        sortedAccounts
            .filter { !$0.isArchived && $0.weighsHoldings }
            .reduce(0) { count, account in
                count + account.holdingSlices(tolerance: tolerance)
                    .filter(\.status.isDrifting).count
            }
    }

    /// 종목 목표 합이 100%가 아닌 계좌들. 그 자체로 "아직 안 세운 계좌" 다.
    var accountsWithIncompleteTargets: [Account] {
        sortedAccounts.filter(\.hasIncompleteTargets)
    }
}

extension Account {
    /// 목록과 비중에서 쓰는 이름.
    var weightLabel: String { name.isEmpty ? kind.label : name }

    /// 같은 계좌인지 사람이 판정하는 열쇠 — **이름 + 기관**
    /// (docs/08-feedback.md 30번, 정책 B).
    ///
    /// 화면에 `일반적립 증권사 A` 로 보이는 그 쌍이다. 앞뒤 공백과 대소문자는
    /// 무시한다. 기관을 안 적었으면 빈 값 그대로 쌍의 한쪽이 된다 — 기관 없는
    /// 같은 이름 둘은 화면에서 구별되지 않으므로 막는 것이 맞다.
    ///
    /// **비중을 합치는 열쇠가 아니다.** 그쪽은 계좌의 UUID 다 — 이름이 같아도
    /// 다른 계좌이기 때문이고, 그것이 30번의 뿌리 고침이다.
    var duplicateKey: String {
        let name = self.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let institution = self.institution.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // 이름에 없는 글자로 잇는다. `A`+`B가` 와 `A B`+`가` 가 같아지지 않게.
        return name + "\u{1F}" + institution
    }

    /// 같은 주인 밑에 **이름·기관이 같은 계좌**가 이미 있나.
    ///
    /// 이름이 비어 있으면 보지 않는다. 계좌를 새로 만들면 빈 이름으로 시작하는데,
    /// 열자마자 빨간 글씨가 뜨면 아직 아무것도 안 한 사람을 나무라는 꼴이 된다.
    ///
    /// 보관한 계좌는 세지 않는다 — 닫은 계좌의 이름을 다시 쓰는 것은 자연스럽다.
    /// (보관을 푸는 화면은 아직 없다. 생기면 그 자리에서 같은 검사를 건다.)
    var hasDuplicateSibling: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard !isArchived, let owner else { return false }
        let key = duplicateKey
        return owner.sortedAccounts.contains {
            $0.id != id && !$0.isArchived && $0.duplicateKey == key
        }
    }
}

// MARK: - 1·2층과 가로지르는 축 · 가족 전체

/// 가족 전체를 재는 것들. 구성원 비중과, 계좌 구조를 가로지르는 지역·자산군 비중.
enum FamilyAllocation {

    /// 자산으로 세는 계좌만 (부채·보관 종료 제외).
    private static func assetAccounts(_ members: [Member]) -> [Account] {
        members.flatMap(\.sortedAccounts).filter { !$0.isArchived && !$0.kind.isLiability }
    }

    /// 축마다 재는 계좌 — **두 축 모두 투자자산만**. 지역은 243번, 자산군은 257번에서 맞췄다.
    /// 자산 진단의 국가 배분 · 주식 비중(`Valuation` 의 `countsAsInvestable`)과 같은 분모다. 예전에는 가족 자산
    /// 전체(부동산 · 보증금 포함)로 재서, 보증금이 큰 집은 주식 비중이 실제 굴리는 돈에서보다 훨씬 작게 보였고,
    /// 같은 화면의 지역 막대와 분모가 달랐다. `dimension` 은 남겨 둔다 — 축이 다른 분모를 쓸 일이 다시 생기면 여기서 가른다.
    private static func accounts(_ members: [Member], for dimension: FamilyTarget.Dimension) -> [Account] {
        assetAccounts(members).filter { $0.kind.countsAsInvestable }
    }

    /// **막대 밖에 둔 것** — 부동산 · 전월세보증금 · 받을 돈 계좌의 합 (257번). 가족 자산 배분이 자산군 아래 한 줄로 적는다.
    static func outsideInvestableMinor(_ members: [Member]) -> Int {
        assetAccounts(members).filter { !$0.kind.countsAsInvestable }.reduce(0) { $0 + $1.totalMinor }
    }

    /// 막대 밖으로 빠진 계좌의 이름 (272번) — `투자자산 밖` 줄이 "부동산 · 보증금 · 받을 돈" 이라는 종류 대신 실제 계좌를 적는다.
    /// 이름이 없으면 계좌 종류. 같은 이름은 한 번만.
    static func outsideInvestableNames(_ members: [Member]) -> [String] {
        var seen = Set<String>()
        return assetAccounts(members).filter { !$0.kind.countsAsInvestable && $0.totalMinor != 0 }
            .map { $0.name.isEmpty ? $0.kind.label : $0.name }
            .filter { seen.insert($0).inserted }
    }

    /// 투자자산으로 바꾸면서 막대에서 빠지는 자산군 (257번).
    static let outsideInvestableKeys: Set<String> = Set([AssetClass.realEstate, .leaseDeposit, .receivable].map(\.rawValue))

    /// **자산군 목표를 투자자산 기준으로 옮긴다 — 한 번만** (257번, 12-06 사용자: "다시 적으라고 하면 불편하다").
    ///
    /// 예전 목표는 가족 자산 전체를 100% 로 두고 적은 값이다. 빠지는 칸(부동산 · 보증금 · 받을 돈)의 목표를 지우고
    /// 남는 칸을 그만큼 늘린다(`Allocation.rebasedTargets`). 옮겼으면 계획에 표지를 남겨 다시 안 돈다 — 표지가 없는
    /// 옛 백업을 되돌리면 한 번 더 돈다. 바꾼 것이 있으면 `true` (표지만 찍었으면 `false`). 저장은 부르는 쪽이 한다.
    @discardableResult
    static func rebaseAssetClassTargetsIfNeeded(in context: NSManagedObjectContext) -> Bool {
        guard let plan = Plan.primary(context.all(Plan.self)),
              !plan.assetClassTargetsAreInvestableBased else { return false }
        let targets = canonical(context.all(FamilyTarget.self)).filter { $0.dimension == .assetClass }
        var values: [String: Int] = [:]
        for target in targets { values[target.key] = target.targetBP }
        let rebased = Allocation.rebasedTargets(values, dropping: outsideInvestableKeys)
        var changed = false
        for target in targets {
            if let value = rebased[target.key] {
                if target.targetBP != value { target.targetBP = value; changed = true }
            } else {
                context.delete(target)
                changed = true
            }
        }
        plan.mixToleranceBP = Plan.investableBasisMarker
        return changed
    }

    /// **1층 — 구성원 비중.** 분모는 가족 자산 합계다. 목표는 두지 않는다.
    static func memberSlices(_ members: [Member]) -> [Allocation.Slice] {
        let entries = members
            .filter { $0.assetTotalMinor != 0 }
            .map { member in
                // 계좌와 같은 이유로 열쇠는 구성원 자신이다.
                Allocation.Entry(key: member.id.uuidString,
                                 label: member.name.isEmpty ? "이름 없음" : member.name,
                                 amount: Money(minorUnits: member.assetTotalMinor, currency: .krw),
                                 targetBP: nil)
            }
        return Allocation.slices(entries)
    }

    /// **축 · 이름마다 하나만** (194번 2단계). 관리자의 아이폰과 아이패드가 같은 목표를
    /// 각각 처음 적으면 둘이 생긴다 — CloudKit 은 유니크 제약이 없다. 그러면 합이 100%
    /// 를 넘고 화면은 둘 중 아무거나 읽었다. **id 가 가장 작은 것**을 남긴다 — 두 기기가
    /// 따로 골라도 같은 것을 고른다.
    static func canonical(_ targets: [FamilyTarget]) -> [FamilyTarget] {
        var kept: [String: FamilyTarget] = [:]
        for target in targets where !target.isDeleted {
            let slot = "\(target.dimension.rawValue)|\(target.key)"
            if let current = kept[slot], current.id.uuidString <= target.id.uuidString { continue }
            kept[slot] = target
        }
        return Array(kept.values)
    }

    /// 지역·자산군 한 축을 잰다. 목표는 `targets` 에서 가져온다.
    /// `overrides` 는 화면이 아직 모델에 안 쓴 초안 — 키별 목표 bp (169번 후속).
    /// `members` 에 한 사람만 넘기면 그 사람의 계좌만 잰다 (262번 — 구성원별 보기).
    /// `equityOnly` 는 지역 축을 **주식 · ETF 만**으로 잰다 (262번) — 혼합형 펀드는 주식 몫만(258번).
    static func slices(_ members: [Member],
                       dimension: FamilyTarget.Dimension,
                       targets: [FamilyTarget],
                       tolerance: Allocation.Tolerance,
                       overrides: [String: Int] = [:],
                       equityOnly: Bool = false,
                       includeTargetOnly: Bool = false) -> [Allocation.Slice] {
        var targetByKey: [String: Int] = [:]
        for target in canonical(targets) where target.dimension == dimension {
            targetByKey[target.key] = target.targetBP
        }
        for (key, bp) in overrides { targetByKey[key] = bp }

        // 목표는 한 축에 한 번만 붙인다. 종목마다 붙이면 합쳐지면서 몇 배가 된다.
        var attached = Set<String>()
        var entries: [Allocation.Entry] = []
        for account in accounts(members, for: dimension) {
            for holding in account.weightedHoldings {
                for (key, minor) in pieces(of: holding, dimension: dimension, equityOnly: equityOnly) where minor != 0 {
                    let bp = attached.insert(key).inserted ? targetByKey[key] : nil
                    entries.append(Allocation.Entry(key: key,
                                                    label: label(forKey: key, dimension: dimension),
                                                    amount: Money(minorUnits: minor, currency: .krw),
                                                    targetBP: bp))
                }
            }
        }
        // **목표만 있고 가진 종목이 없는 줄** (271번, 12-14 사용자: "자산군 합계가 100이 안되는 이유가 있어?").
        // 줄은 가진 것만 그리고 머리글 `목표 합` 은 적은 목표를 다 더해, 보이는 줄의 목표가 96% 인데 100% 라고 했다 —
        // 숨은 4% 는 보이지도 고쳐지지도 않았다. 가족 자산 배분 화면에서는 `0/4%` 로 그려 `−` 로 내릴 수 있게 한다.
        // 0 으로 내리면(손을 뗀 뒤 저장되면) 줄이 사라진다. 1페이지 막대는 가진 것만 그대로.
        if includeTargetOnly {
            for (key, bp) in targetByKey.sorted(by: { $0.key < $1.key })
            where !attached.contains(key) && (bp > 0 || overrides[key] != nil) {
                entries.append(Allocation.Entry(key: key,
                                                label: label(forKey: key, dimension: dimension),
                                                amount: Money(minorUnits: 0, currency: .krw),
                                                targetBP: bp))
            }
        }
        return Allocation.slices(entries, tolerance: tolerance)
    }

    /// 적어 둔 목표의 합. 화면이 100%인지 적는다.
    static func targetSumBP(_ targets: [FamilyTarget],
                            dimension: FamilyTarget.Dimension) -> Int {
        canonical(targets).filter { $0.dimension == dimension }.reduce(0) { $0 + $1.targetBP }
    }

    /// 실제로 갖고 있는 축의 값들. 목표를 세울 때 이 목록을 보여준다.
    static func usedKeys(_ members: [Member],
                         dimension: FamilyTarget.Dimension) -> [String] {
        var seen: [String] = []
        for account in accounts(members, for: dimension) {
            for holding in account.weightedHoldings {
                for (key, _) in pieces(of: holding, dimension: dimension) where !seen.contains(key) {
                    seen.append(key)
                }
            }
        }
        return seen
    }

    /// 종목 하나가 축에 놓이는 조각 (258번) — 자산군 축에서 혼합형 펀드는 주식 · 채권 둘로, 그 밖에는 종목 그대로 하나.
    /// `equityOnly` 면 지역 축에 주식 몫만 놓는다 (262번).
    static func pieces(of holding: Holding, dimension: FamilyTarget.Dimension,
                       equityOnly: Bool = false) -> [(key: String, minor: Int)] {
        if dimension == .region, equityOnly {
            let equity = holding.assetClassParts.filter { $0.assetClass == .equity }.reduce(0) { $0 + $1.value }
            return [(key(of: holding, dimension: dimension), equity)]
        }
        guard dimension == .assetClass else { return [(key(of: holding, dimension: dimension), holding.valueMinor)] }
        return holding.assetClassParts.map { ($0.assetClass.rawValue, $0.value) }
    }

    static func key(of holding: Holding, dimension: FamilyTarget.Dimension) -> String {
        switch dimension {
        case .region: return Region.of(countryCode: holding.investmentCountry).rawValue   // 투자 국가 (273번)
        case .assetClass: return holding.assetClass.rawValue
        }
    }

    static func label(forKey key: String, dimension: FamilyTarget.Dimension) -> String {
        switch dimension {
        case .region: return (Region(rawValue: key) ?? .other).label
        case .assetClass: return (AssetClass(rawValue: key) ?? .other).label
        }
    }
}
