import CoreData
import Foundation
import Core

/// **이름과 분류가 어긋난 곳** (272번) — 저장된 종목 · 계좌를 `NameClassifier` 에 넘기는 다리.
///
/// 판정은 `Core` 가 한다(낱말 목록 · 시험). 여기서는 관리 객체에서 값만 뽑는다 — 진단은 값 타입만 받는다(ADR-0002).
extension Holding {
    /// `NameClassifier` 에 넘길 값.
    var nameCheckInput: NameClassifier.Input {
        NameClassifier.Input(
            memberName: account?.owner?.name ?? "",
            accountName: account?.name ?? "",
            institution: account?.institution ?? "",
            accountKind: account?.kind ?? .other,
            holdingName: name,
            assetClass: assetClass,
            instrumentType: instrumentType,
            countryCode: listingCountryCode,
            investmentCountryCode: investmentCountry,
            equityShareBP: equityShareBP
        )
    }

    /// 이름이 말하는 것과 다른 칸. 없으면 빈 목록.
    var nameMismatches: [NameClassifier.Mismatch] {
        NameClassifier.mismatches(nameCheckInput)
    }
}

extension Holding {
    /// 분류 네 칸 — 이름이 말하는 값.
    struct NameClass: Equatable {
        var assetClass: AssetClass
        var instrumentType: InstrumentType
        var country: String
        var investmentCountry: String

        /// `ETF · 미국` · `개별주 · 한국` · `채권 · 한국` · `예적금` — 캡처 시트가 새 종목 줄에 적는다.
        /// 주식은 상품 종류로 적고(자산군 이름이 `주식 · ETF` 라 겹친다), 나라가 없는 자산군은 나라를 뺀다.
        var label: String {
            var parts = [assetClass == .equity ? instrumentType.label : assetClass.label]
            if !NameClassifier.nationless(assetClass) { parts.append(NameClassifier.countryLabel(investmentCountry)) }
            return parts.joined(separator: " · ")
        }
    }

    /// **새 종목의 분류를 이름으로 고른다** (272 · 273번의 미리 채우기 규칙 — 편집 폼과 캡처의 새 종목이 함께 쓴다, 285번).
    /// 이름에 단서가 없으면 계좌 이름 · 기관(금 계좌)을, 그것도 없으면 계좌 종류의 기본값을 쓴다.
    /// 그 계좌 종류가 못 담는 자산군은 고르지 않는다.
    static func nameClass(for name: String, in account: Account?, fallbackCountry: String) -> NameClass {
        let kind = account?.kind ?? .other
        let allowed = kind.allowedAssetClasses
        let hint = NameClassifier.hint(forHolding: name)
        var assetClass = kind.defaultAssetClass
        if let suggested = hint?.assetClass {
            if allowed.contains(suggested) { assetClass = suggested }
        } else if kind.countsAsInvestable,
                  case let (suggested, _)? = NameClassifier.assetClass(forAccount: account?.name ?? "",
                                                                       institution: account?.institution ?? ""),
                  allowed.contains(suggested) {
            assetClass = suggested
        }
        var type = assetClass.defaultInstrumentType
        if let suggested = hint?.instrumentType, assetClass.allowedInstrumentTypes.contains(suggested) { type = suggested }
        let country = hint?.countryCode ?? fallbackCountry
        // 투자 국가는 이름의 나라 낱말, 없으면 상장 국가를 따른다 (273번).
        return NameClass(assetClass: assetClass, instrumentType: type, country: country,
                         investmentCountry: hint?.investmentCountryCode ?? country)
    }

    /// 지금 이름으로 분류 네 칸을 채운다 — 사람이 폼을 거치지 않고 생긴 종목(캡처)에 쓴다.
    func applyNameClass() {
        let named = Holding.nameClass(for: name, in: account, fallbackCountry: listingCountryCode)
        assetClass = named.assetClass
        instrumentType = named.instrumentType
        listingCountryCode = named.country
        investmentCountry = named.investmentCountry
    }
}

enum ClassificationCheck {
    /// 어긋난 곳 하나 — 계좌(종류)이거나 종목(자산군 · 상품 종류 · 국가).
    struct Item: Identifiable {
        /// 이 기기의 `유지` 기억에 쓰는 열쇠 — 대상 · 제안 · 이름이 같을 때만 같은 곳이다.
        /// 이름을 바꾸거나 제안이 달라지면 다시 묻는다.
        let id: String
        let account: Account
        let holding: Holding?
        let mismatches: [NameClassifier.Mismatch]
        let line: String

        /// `바꾸기` 로 고칠 수 있는 칸이 있는가 — 혼합형 주식 비중은 숫자를 사람이 적어야 한다.
        var canApply: Bool { mismatches.contains { $0.field != .equityShare } }
    }

    /// 어긋난 곳 전부 — `유지` 한 곳은 빼고, 몇 곳인지 따로 센다. 보관한 계좌는 안 본다.
    static func items(_ members: [Member], kept: Set<String> = KeptClassifications.all())
        -> (items: [Item], kept: Int, checked: Int) {
        var items: [Item] = []
        var keptCount = 0
        var checked = 0
        func add(_ item: Item) {
            if kept.contains(item.id) { keptCount += 1 } else { items.append(item) }
        }
        for member in members {
            for account in member.sortedAccounts where !account.isArchived {
                // 계좌 이름이 말하는 종류 — 계좌마다 한 번.
                if let mismatch = NameClassifier.accountMismatch(name: account.name, kind: account.kind) {
                    add(Item(id: "\(account.id)|\(signature([mismatch]))|\(account.name)", account: account, holding: nil,
                             mismatches: [mismatch],
                             line: NameClassifier.line(member: member.name, account: account.name, holding: nil, [mismatch])))
                }
                for holding in account.sortedHoldings {
                    checked += 1
                    let found = holding.nameMismatches
                    guard !found.isEmpty else { continue }
                    add(Item(id: "\(holding.id)|\(signature(found))|\(holding.name)", account: account, holding: holding,
                             mismatches: found,
                             line: NameClassifier.line(member: member.name, account: account.name,
                                                       holding: holding.name, found)))
                }
            }
        }
        return (items, keptCount, checked)
    }

    private static func signature(_ mismatches: [NameClassifier.Mismatch]) -> String {
        mismatches.map { "\($0.field.rawValue)=\($0.suggested)" }.joined(separator: ",")
    }

    /// 자산 진단의 `분류 점검` 카드에 들어갈 줄 · 살펴본 종목 수 · 유지한 곳 수.
    static func issues(_ members: [Member]) -> (lines: [String], checked: Int, kept: Int) {
        let found = items(members)
        return (found.items.map(\.line), found.checked, found.kept)
    }

    /// **이름대로 바꾼다** (274번 `한 번에 고치기`). 계좌 종류가 먼저다 — 예적금 계좌가 돼야 그 안 종목을 예적금으로
    /// 고를 수 있다. 고를 수 없는 값은 건너뛴다. 바꾼 곳 수를 돌려준다. 저장은 부르는 쪽이 한다.
    @MainActor @discardableResult
    static func apply(_ items: [Item], in context: NSManagedObjectContext) -> Int {
        var changed = 0
        for item in items where !item.account.isGone {
            for m in item.mismatches where m.field == .accountKind {
                if let kind = AccountKind.allCases.first(where: { $0.label == m.suggested }), item.account.kind != kind {
                    item.account.kind = kind
                    if item.holding == nil { changed += 1 }
                    ChangeLogger.structureChanged(subject(item.account, nil), "계좌 종류를 이름대로 \(m.current) 에서 \(m.suggested) 로 바꿨습니다", in: context)
                }
            }
        }
        for item in items {
            guard let holding = item.holding, !holding.isGone else { continue }
            var parts: [String] = []
            let allowed = holding.account?.kind.allowedAssetClasses ?? AssetClass.allCases
            // 투자 국가는 상장 국가보다 먼저 읽어 둔다 — 빈 칸이 "상장 국가와 같음" 이라 순서가 바뀌면 따라 움직인다.
            var investment = holding.investmentCountry
            for m in item.mismatches {
                switch m.field {
                case .assetClass:
                    if let value = AssetClass.allCases.first(where: { $0.label == m.suggested }), allowed.contains(value) {
                        holding.assetClass = value
                        if !value.allowedInstrumentTypes.contains(holding.instrumentType) {
                            holding.instrumentType = value.defaultInstrumentType
                        }
                        if !MixedFund.canMix(value) { holding.equityShareBP = 0 }
                        parts.append("자산군 \(m.suggested)")
                    }
                case .instrumentType:
                    if let value = InstrumentType.allCases.first(where: { $0.label == m.suggested }),
                       holding.assetClass.allowedInstrumentTypes.contains(value) {
                        holding.instrumentType = value
                        parts.append("상품 종류 \(m.suggested)")
                    }
                case .country:
                    if let code = countryCode(m.suggested) {
                        holding.listingCountryCode = code
                        parts.append("상장 국가 \(m.suggested)")
                    }
                case .investmentCountry:
                    if let code = countryCode(m.suggested) {
                        investment = code
                        parts.append("투자 국가 \(m.suggested)")
                    }
                case .accountKind, .equityShare:
                    break
                }
            }
            holding.investmentCountry = investment
            if !parts.isEmpty {
                changed += 1
                ChangeLogger.structureChanged(subject(item.account, holding), "분류를 이름대로 바꿨습니다 — \(parts.joined(separator: " · "))", in: context)
            }
        }
        return changed
    }

    private static func countryCode(_ label: String) -> String? {
        ["한국": "KR", "미국": "US", "기타": "XX"][label]
    }

    private static func subject(_ account: Account, _ holding: Holding?) -> String {
        let owner = account.owner?.name ?? ""
        let name = account.name.isEmpty ? account.kind.label : account.name
        var parts = [owner, name]
        if let holding { parts.append(holding.name.isEmpty ? "이름 없음" : holding.name) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// **`유지` 를 이 기기에서 기억한다** (274번). 모델에 칸을 더하지 않으려고 기기 설정에 둔다 —
/// 분류 점검은 보통 관리자 한 사람이 하니, 다른 기기에 다시 보여도 문제가 작다.
enum KeptClassifications {
    static let key = "classificationKept"

    static func all(_ defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    static func keep(_ ids: some Sequence<String>, _ defaults: UserDefaults = .standard) {
        defaults.set(Array(all(defaults).union(ids)).sorted(), forKey: key)
    }

    /// 다시 다 묻게 한다.
    static func reset(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}
