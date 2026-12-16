import Core
import CoreData
import XCTest
@testable import SlowRich

/// **캡처의 짝 없는 줄을 새 종목으로 · 새 종목의 분류를 이름으로** (285번 · 2.0 ⑤).
///
/// 분류의 기댓값은 지어내지 않는다 — `NameClassifier` 가 이름에서 읽은 것(Core 시험이 따로 본다)과
/// **같은 값이 종목에 들어갔는지**, 그리고 계좌 종류가 못 담는 자산군은 고르지 않는지를 본다.
@MainActor
final class CaptureNewHoldingTests: XCTestCase {

    private func makeAccount(_ kind: AccountKind = .general, name: String = "종합계좌",
                             in context: NSManagedObjectContext) -> Account {
        let member = Member(context: context, name: "나")
        return Account(context: context, name: name, institution: "증권사 A", kind: kind, owner: member)
    }

    // MARK: - 이름으로 고르는 분류

    /// 이름에 단서가 있으면 `NameClassifier` 가 읽은 그대로 들어간다.
    func testNameClassFollowsTheHint() throws {
        let context = Persistence.makeEmptyContainer().viewContext
        let account = makeAccount(in: context)
        let name = "TIGER 미국S&P500"
        let hint = try XCTUnwrap(NameClassifier.hint(forHolding: name))
        let named = Holding.nameClass(for: name, in: account, fallbackCountry: "KR")

        // 이 이름은 자산군을 말하지 않는다(상품 종류와 나라만) — 자산군은 계좌 종류의 기본값이다.
        XCTAssertEqual(named.assetClass, hint.assetClass ?? AccountKind.general.defaultAssetClass)
        XCTAssertEqual(named.instrumentType, hint.instrumentType)
        XCTAssertEqual(named.country, hint.countryCode ?? "KR")
        XCTAssertEqual(named.investmentCountry, hint.investmentCountryCode ?? named.country)
        // Core 시험(`NameClassifierTests`)이 보는 값 — 국내 상장 ETF, 투자 국가는 미국.
        XCTAssertEqual(named.investmentCountry, "US")
        if named.assetClass == .equity { XCTAssertEqual(named.label, "\(InstrumentType.etf.label) · 미국") }
    }

    /// 이름이 말하지 않는 칸은 계좌 종류의 기본값 · 넘겨받은 나라로 채운다.
    func testNameClassFallsBackToAccountDefaults() {
        let context = Persistence.makeEmptyContainer().viewContext
        let account = makeAccount(in: context)
        let name = "가나다라"
        let hint = NameClassifier.hint(forHolding: name)
        let named = Holding.nameClass(for: name, in: account, fallbackCountry: "US")
        let assetClass = hint?.assetClass ?? AccountKind.general.defaultAssetClass
        XCTAssertEqual(named.assetClass, assetClass)
        XCTAssertEqual(named.country, hint?.countryCode ?? "US")
        XCTAssertEqual(named.investmentCountry, hint?.investmentCountryCode ?? named.country)
        XCTAssertTrue(assetClass.allowedInstrumentTypes.contains(named.instrumentType))
    }

    /// 계좌 종류가 못 담는 자산군은 이름이 말해도 고르지 않는다.
    func testNameClassStaysInsideWhatTheAccountAllows() {
        let context = Persistence.makeEmptyContainer().viewContext
        for kind in AccountKind.allCases {
            let account = makeAccount(kind, in: context)
            for name in ["TIGER 미국S&P500", "KRX 금현물", "가나다라"] {
                let named = Holding.nameClass(for: name, in: account, fallbackCountry: "KR")
                let hinted = NameClassifier.hint(forHolding: name)?.assetClass
                if let hinted, kind.allowedAssetClasses.contains(hinted) {
                    XCTAssertEqual(named.assetClass, hinted, "\(kind.label) · \(name)")
                } else if hinted != nil {
                    XCTAssertEqual(named.assetClass, kind.defaultAssetClass, "\(kind.label) · \(name)")
                }
                XCTAssertTrue(named.assetClass.allowedInstrumentTypes.contains(named.instrumentType),
                              "\(kind.label) · \(name)")
            }
        }
    }

    /// `applyNameClass` 는 고른 값을 종목에 그대로 적는다 — 편집 폼의 미리 채우기와 같은 결과.
    func testApplyNameClassWritesTheSameValues() {
        let context = Persistence.makeEmptyContainer().viewContext
        let account = makeAccount(in: context)
        let holding = Holding.makeNew(in: account, context: context)
        holding.name = "KODEX 미국나스닥100"
        let expected = Holding.nameClass(for: holding.name, in: account, fallbackCountry: holding.listingCountryCode)
        holding.applyNameClass()
        XCTAssertEqual(holding.assetClass, expected.assetClass)
        XCTAssertEqual(holding.instrumentType, expected.instrumentType)
        XCTAssertEqual(holding.listingCountryCode, expected.country)
        XCTAssertEqual(holding.investmentCountry, expected.investmentCountry)
        XCTAssertEqual(holding.investmentCountry, "US")
    }

    // MARK: - 시트의 "새 종목으로 만들 줄"

    private func group(_ account: Account, items: [CaptureParser.Item]) -> CaptureFillGroup {
        CaptureFillGroup(pages: [0],
                         result: .init(accountLine: nil, totalMinor: nil, items: items),
                         accountID: account.id)
    }

    /// 사람이 고른 줄만, 짝이 없고 이름을 읽은 줄만 만든다.
    func testCreatingIndicesKeepOnlyUnpairedNamedRows() {
        let context = Persistence.makeEmptyContainer().viewContext
        let account = makeAccount(in: context)
        let existing = Holding(context: context, name: "국내 ETF A", valueMinor: 1_000_000, account: account)
        var fill = group(account, items: [
            .init(name: "국내 ETF A", valueMinor: 1_100_000),   // 0 — 짝이 있다
            .init(name: "미국 배당 ETF", valueMinor: 2_000_000), // 1 — 짝 없음
            .init(name: "  ", valueMinor: 300_000),            // 2 — 이름을 못 읽음
            .init(name: "새로 산 채권", valueMinor: nil),          // 3 — 금액을 못 읽음(종목은 만든다)
        ])
        XCTAssertEqual(fill.pairs(in: account)[0], existing.id)
        XCTAssertEqual(fill.creatingIndices(in: account), [], "고르지 않으면 아무것도 안 만든다")

        fill.creating = [0, 1, 2, 3, 9]
        XCTAssertEqual(fill.creatingIndices(in: account), [1, 3])
        XCTAssertEqual(fill.creatingIndices(in: nil), [], "계좌를 안 골랐으면 만들 곳이 없다")
    }

    /// 짝 있는 줄을 `짝 없음` 으로 돌린 뒤 새 종목으로 고르면 만든다 — 같은 이름의 종목을 하나 더 두려는 때.
    func testManuallyUnpairedRowCanBeCreated() {
        let context = Persistence.makeEmptyContainer().viewContext
        let account = makeAccount(in: context)
        _ = Holding(context: context, name: "국내 ETF A", valueMinor: 1_000_000, account: account)
        var fill = group(account, items: [.init(name: "국내 ETF A", valueMinor: 1_100_000)])
        fill.manual[0] = .some(nil)
        fill.creating = [0]
        XCTAssertEqual(fill.creatingIndices(in: account), [0])
    }
}
