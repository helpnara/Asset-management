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

enum ClassificationCheck {
    /// 자산 진단의 `분류 점검` 카드에 들어갈 줄과 살펴본 종목 수. 보관한 계좌는 안 본다.
    static func issues(_ members: [Member]) -> (lines: [String], checked: Int) {
        var lines: [String] = []
        var checked = 0
        for member in members {
            for account in member.sortedAccounts where !account.isArchived {
                // 계좌 이름이 말하는 종류 — 계좌마다 한 번.
                if let mismatch = NameClassifier.accountMismatch(name: account.name, kind: account.kind) {
                    lines.append(NameClassifier.line(member: member.name, account: account.name, holding: nil, [mismatch]))
                }
                for holding in account.sortedHoldings {
                    checked += 1
                    let found = holding.nameMismatches
                    if !found.isEmpty {
                        lines.append(NameClassifier.line(member: member.name, account: account.name,
                                                         holding: holding.name, found))
                    }
                }
            }
        }
        return (lines, checked)
    }
}
