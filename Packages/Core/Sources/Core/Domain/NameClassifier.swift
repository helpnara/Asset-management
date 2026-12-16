import Foundation

/// **이름으로 분류를 짐작한다** (272번, 12-14 사용자: *"이름을 보고 검토할 수 있는 기능을 만들 수 있을까"*).
///
/// 엄마의 금 계좌가 계좌 종류 `기타` 의 기본 자산군(그때는 `현금`)으로 들어가 금 · 원자재 줄이 안 생겼고,
/// 주택청약이 `투자자산 제외` 로 빠져 있었다. 시세 · 종목 자료를 가져오지 않으므로(ADR-0005) **앱 안의
/// 낱말 목록**으로만 본다 — 이름에 뚜렷한 단서가 있을 때만 말하고, 단서가 없으면(`삼성전자`) 아무 말도 않는다.
///
/// **`금` 한 글자는 따로 쓰일 때만 센다.** 예금 · 적금 · 연금 · 현금 · 금융에도 `금` 이 들어 있다 — 그걸 금으로
/// 읽으면 틀린 경고가 쏟아지고, 틀린 경고가 잦으면 아무도 안 본다. 그래서 목록은 확실한 말만 담는다.
public enum NameClassifier {

    /// 이름이 말해 주는 분류. 모르는 칸은 nil.
    public struct Hint: Sendable, Hashable {
        public var assetClass: AssetClass?
        public var instrumentType: InstrumentType?
        public var countryCode: String?
        /// **투자 국가** (273번) — 돈이 걸린 나라. `TIGER 미국S&P500` 은 상장 KR · 투자 US.
        public var investmentCountryCode: String?
        /// 이름에서 찾은 낱말 — 화면에 "이름의 '골드'" 처럼 근거로 보인다.
        public var clue: String

        public init(assetClass: AssetClass? = nil, instrumentType: InstrumentType? = nil,
                    countryCode: String? = nil, investmentCountryCode: String? = nil, clue: String) {
            self.assetClass = assetClass
            self.instrumentType = instrumentType
            self.countryCode = countryCode
            self.investmentCountryCode = investmentCountryCode
            self.clue = clue
        }

        var isEmpty: Bool { assetClass == nil && instrumentType == nil && countryCode == nil && investmentCountryCode == nil }
    }

    // MARK: - 낱말 목록

    /// 국내 운용사 ETF 상표 — **이름의 첫 낱말**일 때만 본다(`ACE` · `SOL` · `PLUS` 는 흔한 말이기도 하다).
    static let koreanETFBrands: Set<String> = [
        "kodex", "tiger", "ace", "sol", "rise", "kbstar", "hanaro", "kosef", "arirang",
        "plus", "timefolio", "kiwoom", "koact", "1q"
    ]

    /// 미국 상장 ETF 티커 — 낱말 하나가 통째로 같을 때만. 티커마다 자산군이 다르다.
    static let usETFTickers: [String: AssetClass] = {
        var map: [String: AssetClass] = [:]
        for t in ["spy", "voo", "ivv", "splg", "vti", "vt", "vxus", "vea", "vwo", "qqq", "qqqm", "schd", "jepi",
                  "jepq", "dia", "iwm", "soxx", "smh", "vig", "vym", "dgro", "tqqq", "soxl", "upro", "xlk", "vgt",
                  "spym", "schg", "schb", "spyg", "spyd", "qld", "sso", "efa", "eem", "arkk"] { map[t] = .equity }
        for t in ["tlt", "ief", "shy", "bnd", "agg", "sgov", "bil", "tmf", "govt", "lqd", "hyg", "vgsh", "vglt",
                  "edv", "zroz", "tip", "schp"] { map[t] = .bond }
        for t in ["gld", "iau", "gldm", "slv", "dbc", "pdbc", "uso", "sgol"] { map[t] = .commodity }
        for t in ["vnq", "o", "schh", "xlre"] { map[t] = .realEstate }
        for t in ["ibit", "fbtc", "bito", "etha"] { map[t] = .crypto }
        // `o` (리얼티인컴) 은 한 글자라 다른 이름의 낱말과 부딪힌다 — 뺀다.
        map["o"] = nil
        return map
    }()

    /// 이 말이 이름 어딘가에 있으면(띄어쓰기 무시) 그 자산군. 앞의 줄이 먼저다.
    static let containsRules: [(words: [String], assetClass: AssetClass)] = [
        (["비트코인", "이더리움", "bitcoin", "ethereum", "가상자산", "가상화폐"], .crypto),
        // 금 — 한 글자 `금` 은 아래 `goldWords` 가 따로 본다.
        (["골드", "gold", "금현물", "금통장", "krx금", "실물금", "금실물", "금투자", "금적립", "금펀드", "금선물",
          "금etf", "금은", "실버", "silver", "원자재", "원유", "wti", "commodity"], .commodity),
        (["리츠", "reit"], .realEstate),
        (["채권", "국채", "국고채", "회사채", "미국채", "단기채", "장기채", "bond", "treasury"], .bond),
        // 맡긴 돈 — `연금저축` 의 `저축` 은 안 본다(펀드일 수 있다).
        (["청약", "정기예금", "예금", "적금", "발행어음"], .deposit),
        // `달러` 는 뺐다 — `미국달러선물` ETF 를 현금이라고 하게 된다.
        (["예수금", "현금"], .cash),
    ]

    /// 투자 국가 낱말 (273번). 여러 나라 · 한 나라 밖이 먼저 — `글로벌` 은 미국이 섞여도 `기타`.
    // `세계` 는 `신세계` 에, `다우` 는 `다우기술` 에 있다 — 넣지 않는다.
    static let globalWords = ["글로벌", "전세계", "선진국", "신흥국", "중국", "차이나", "china", "일본", "japan",
                              "인도", "india", "베트남", "유럽", "europe", "acwi", "msci", "world"]
    static let usWords = ["미국", "s&p", "sp500", "나스닥", "nasdaq", "다우존스", "dowjones", "필라델피아", "뉴욕"]
    static let krWords = ["코스피", "코스닥", "kospi", "kosdaq", "국내", "한국"]

    /// 투자 국가 — 단서가 없으면 nil. 금 · 원자재 · 암호화폐 · 현금성은 나라를 묻지 않는다.
    static func investmentCountry(compact: String) -> (String, String)? {
        if let word = globalWords.first(where: { compact.contains($0) }) { return ("XX", word) }
        if let word = usWords.first(where: { compact.contains($0) }) { return ("US", word) }
        if let word = krWords.first(where: { compact.contains($0) }) { return ("KR", word) }
        return nil
    }

    /// 혼합형 · 생애주기 — 상품 종류만 펀드로 본다(자산군은 사람이 정한다).
    static let mixedWords = ["tdf", "혼합", "밸런스", "자산배분", "타겟데이트", "targetdate", "라이프사이클"]

    // MARK: - 다듬기

    /// 이름을 읽기 좋게 다듬은 세 가지 (275번, 12-14 사용자: *"개인IRP 라고 쓰면 IRP 로 분류가 되어야 하는데"*).
    ///
    /// - `compact`: 소문자 · 띄어쓰기 없앰 · 전각 문자(`ＩＲＰ`)를 반각으로. 한글 낱말은 이 안에서 찾는다.
    /// - `tokens`: 글자 · 숫자가 아닌 것으로 자른 낱말. 한글과 영문이 붙으면 한 낱말(`개인irp`)이 된다.
    /// - `latin`: **영문만 이어진 조각**. 한글에 붙여 쓴 영문 약어를 떼어 낸다 — `개인IRP` → `irp`,
    ///   `중개형ISA` → `isa`, `미국VOO` → `voo`. 영문 단어 안의 글자(`visa` 의 `isa`)는 조각이 통째로 같을 때만 맞으니 안 걸린다.
    struct Normalized {
        let compact: String
        let tokens: [String]
        let latin: [String]

        init(_ name: String) {
            let lower = name.precomposedStringWithCompatibilityMapping.lowercased()
            compact = lower.filter { !$0.isWhitespace }
            tokens = lower.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
            latin = lower.split(whereSeparator: { !($0.isASCII && $0.isLetter) }).map(String.init)
        }

        /// 영문 약어가 따로 있는가 — 낱말이 통째로 같거나, 한글에 붙어 쓴 영문 조각이 같을 때.
        func hasAbbreviation(_ word: String) -> Bool {
            tokens.contains(word) || latin.contains(word)
        }
    }

    // MARK: - 짐작

    /// 종목 이름 하나로 짐작한다. 단서가 없으면 nil.
    public static func hint(forHolding name: String) -> Hint? {
        let text = Normalized(name)
        let compact = text.compact
        let tokens = text.tokens
        guard !tokens.isEmpty else { return nil }

        var hint = Hint(clue: "")
        var clues: [String] = []

        // 1) 미국 티커 — 낱말이 통째로 같거나 한글에 붙은 영문 조각이 같을 때(`미국VOO`).
        if let ticker = (tokens + text.latin).first(where: { usETFTickers[$0] != nil }), let assetClass = usETFTickers[ticker] {
            hint.assetClass = assetClass
            hint.instrumentType = .etf
            hint.countryCode = "US"
            if [.equity, .bond, .realEstate].contains(assetClass) { hint.investmentCountryCode = "US" }
            clues.append(ticker.uppercased())
        }
        // 2) 국내 ETF 상표 — 이름의 첫머리일 때. 이름에 `미국` 이 있어도 **상장은 한국**이다.
        //    붙여 써도(`TIGER미국S&P500`) 첫 영문 조각이 상표이고 이름이 그것으로 시작하면 본다.
        let brand: String? = {
            if let first = tokens.first, koreanETFBrands.contains(first) { return first }
            if let first = text.latin.first, koreanETFBrands.contains(first), compact.hasPrefix(first) { return first }
            return koreanETFBrands.first { $0.first?.isNumber == true && compact.hasPrefix($0) }   // `1Q…`
        }()
        if let brand {
            hint.instrumentType = .etf
            hint.countryCode = "KR"
            clues.append(brand.uppercased())
        }
        // 2-1) 이름에 `ETF` 라고 적힌 것 (285번) — 상표나 티커가 없어도 ETF 다(`Vanguard S&P 500 ETF` · `미국 배당 ETF`).
        //      낱말이 통째로 같거나 한글에 붙은 영문 조각일 때만. 상장 국가는 이름으로 알 수 없어 그대로 둔다.
        if hint.instrumentType == nil, text.hasAbbreviation("etf") {
            hint.instrumentType = .etf
            clues.append("ETF")
        }
        // 3) 자산군 낱말.
        if hint.assetClass == nil {
            if case let (word, assetClass)? = assetClassWord(text) {
                hint.assetClass = assetClass
                clues.append(word)
            }
        }
        // 4) 혼합형 · TDF — 상품 종류만.
        if hint.instrumentType == nil, let word = mixedWords.first(where: { compact.contains($0) }) {
            hint.instrumentType = .fund
            clues.append(word == "tdf" ? "TDF" : word)
        }
        // 투자 국가 (273번) — 이름의 나라 낱말. 금 · 원자재 · 암호화폐 · 현금성에는 묻지 않는다.
        if hint.investmentCountryCode == nil, !nationless(hint.assetClass),
           case let (code, word)? = investmentCountry(compact: compact) {
            hint.investmentCountryCode = code
            clues.append(word)
        }
        // 맡긴 돈 · 현금은 상품 종류가 `현금성` 하나다.
        if let assetClass = hint.assetClass, hint.instrumentType == nil,
           assetClass.allowedInstrumentTypes == [.cash] {
            hint.instrumentType = .cash
        }
        // 상장 국가 — 상장하지 않는 것은 한국으로 잡는다(앱의 규칙). 금 실물 · 예적금 · 현금은 한국.
        if hint.countryCode == nil, let assetClass = hint.assetClass,
           [.deposit, .cash].contains(assetClass) {
            hint.countryCode = "KR"
        }
        guard !hint.isEmpty else { return nil }
        hint.clue = clues.joined(separator: " · ")
        return hint
    }

    /// 나라를 묻지 않는 자산군 — 금 · 원자재 · 암호화폐 · 현금성 · 보험.
    public static func nationless(_ assetClass: AssetClass?) -> Bool {
        guard let assetClass else { return false }
        return [.commodity, .crypto, .insurance].contains(assetClass) || assetClass.isCashLike
    }

    /// 계좌 이름 · 기관으로 자산군을 짐작한다 — 종목 이름에 단서가 없을 때만 쓴다(`금투자` 계좌의 `실물`).
    /// 맡긴 돈 · 현금 낱말은 안 본다 — `가족통장` 의 종목이 다 현금은 아니다.
    public static func assetClass(forAccount name: String, institution: String = "") -> (AssetClass, String)? {
        guard case let (word, assetClass)? = assetClassWord(Normalized(name + " " + institution)),
              [.commodity, .crypto, .bond, .realEstate].contains(assetClass) else { return nil }
        return (assetClass, word)
    }

    /// 계좌 이름이 말해 주는 계좌 종류. 단서가 없으면 nil.
    public static func accountKind(forAccount name: String) -> (AccountKind, String)? {
        let text = Normalized(name)
        let c = text.compact
        func has(_ words: [String]) -> String? { words.first { c.contains($0) } }
        // 순서가 뜻이다 — 좁은 것이 먼저. `전세자금대출` 은 대출, `주택청약` 은 청약(부동산 아님), `IRP` 는 퇴직연금보다 먼저.
        if let w = has(["대출", "마이너스통장", "마통", "주담대", "담보"]) { return (.loan, w) }
        if text.hasAbbreviation("irp") || c.contains("개인형퇴직") { return (.irp, "IRP") }
        if text.hasAbbreviation("isa") || c.contains("개인종합자산") { return (.isa, "ISA") }
        if c.contains("연금저축") { return (.pensionSavings, "연금저축") }
        if let w = has(["보험"]) { return (.insurance, w) }          // 연금보험 · 변액보험 — `연금저축보험` 은 위에서 연금저축
        if c.contains("개인연금") { return (.pensionSavings, "개인연금") }
        if c.contains("퇴직") || text.hasAbbreviation("dc") || text.hasAbbreviation("db") { return (.retirementPension, "퇴직연금") }
        if c.contains("청약") { return (.deposit, "청약") }
        if let w = has(["보증금", "전세금", "전세"]) { return (.leaseDeposit, w) }   // `월세` 는 안 본다 — 월세 받는 통장일 수 있다
        if let w = has(["빌려준", "대여금", "받을돈"]) { return (.receivable, w) }
        if let w = has(["아파트", "오피스텔", "토지", "상가", "빌라", "주택"]) { return (.realEstate, w) }
        if let w = has(["정기예금", "예금", "적금", "파킹", "저축은행"]) ?? (text.hasAbbreviation("cma") ? "CMA" : nil) {
            return (.deposit, w)
        }
        if let w = has(["위탁", "종합매매", "종합계좌", "주식계좌", "해외주식", "국내주식", "증권계좌", "일반계좌"]) {
            return (.general, w)
        }
        return nil
    }

    private static func assetClassWord(_ text: Normalized) -> (String, AssetClass)? {
        let compact = text.compact
        // `금` 한 글자: 낱말이 통째로 `금` 이거나, 이름이 `금` 으로 시작하고 바로 뒤가 숫자 · 괄호 · 점일 때(`금99.99` · `금(1kg)`).
        if text.tokens.contains("금") { return ("금", .commodity) }
        if compact.hasPrefix("금"), let next = compact.dropFirst().first, next.isNumber || "(.[".contains(next) {
            return ("금", .commodity)
        }
        for rule in containsRules {
            if let word = rule.words.first(where: { compact.contains($0) }) {
                // `금은` 은 `지금은` · `요금은` 에도 있다 — 첫머리일 때만.
                if word == "금은", !compact.hasPrefix("금은") { continue }
                // `적금` 은 `누적금액` 에도 있다.
                if word == "적금", compact.contains("누적금") { continue }
                return (word, rule.assetClass)
            }
        }
        // 영문 약어 — 띄어 쓰든 붙여 쓰든(`삼성CMA`) 조각이 통째로 같을 때만 (275번).
        if text.hasAbbreviation("btc") { return ("BTC", .crypto) }
        if let word = ["cma", "mmf", "rp"].first(where: { text.hasAbbreviation($0) }) { return (word.uppercased(), .cash) }
        return nil
    }

    // MARK: - 어긋남

    /// 종목 하나의 어긋난 칸.
    public enum Field: String, Sendable, Hashable {
        case assetClass, instrumentType, country, investmentCountry, accountKind, equityShare
    }

    public struct Mismatch: Sendable, Hashable {
        public var field: Field
        public var current: String
        public var suggested: String
        public init(field: Field, current: String, suggested: String) {
            self.field = field
            self.current = current
            self.suggested = suggested
        }
    }

    /// 종목 · 계좌를 보고 어긋난 칸을 고른다.
    public struct Input: Sendable, Hashable {
        public var memberName: String
        public var accountName: String
        public var institution: String
        public var accountKind: AccountKind
        public var holdingName: String
        public var assetClass: AssetClass
        public var instrumentType: InstrumentType
        public var countryCode: String
        /// 투자 국가 (273번) — 빈 칸이 아니라 실제로 쓰는 값(빈 칸이면 상장 국가를 넣어 넘긴다). nil = 비교하지 않음.
        public var investmentCountryCode: String?
        /// 혼합형의 주식 비중(basis point). 0 = 안 적음.
        public var equityShareBP: Int

        public init(memberName: String = "", accountName: String, institution: String = "", accountKind: AccountKind,
                    holdingName: String, assetClass: AssetClass, instrumentType: InstrumentType,
                    countryCode: String, investmentCountryCode: String? = nil, equityShareBP: Int = 0) {
            self.investmentCountryCode = investmentCountryCode
            self.memberName = memberName
            self.accountName = accountName
            self.institution = institution
            self.accountKind = accountKind
            self.holdingName = holdingName
            self.assetClass = assetClass
            self.instrumentType = instrumentType
            self.countryCode = countryCode
            self.equityShareBP = equityShareBP
        }
    }

    /// 이름이 말하는 것과 적힌 분류가 다른 칸. 단서가 없거나 다 맞으면 빈 목록.
    ///
    /// 자산군을 고를 수 없는 계좌(예적금 계좌의 금)는 **계좌 종류**를 바꾸라고 한다.
    public static func mismatches(_ input: Input) -> [Mismatch] {
        var out: [Mismatch] = []
        let own = hint(forHolding: input.holdingName)
        // 종목 이름에 자산군 단서가 없으면 계좌 이름 · 기관을 본다(금 계좌의 `실물`).
        var expectedClass = own?.assetClass
        if expectedClass == nil, case let (assetClass, _)? = self.assetClass(forAccount: input.accountName, institution: input.institution),
           input.accountKind.countsAsInvestable {
            expectedClass = assetClass
        }

        // 그 자산군을 이 계좌에서 고를 수 없으면 — 계좌 종류가 한 가지 일만 하는 것(예적금 · 보증금 · 부동산 ·
        // 받을 돈 · 보험)일 때만 계좌 종류를 바꾸라고 한다. 연금저축의 `정기예금` 처럼 투자 계좌라면 말하지 않는다.
        // 계좌 이름이 이미 종류를 말하면(`accountMismatch`) 거기서 한 번만 말한다.
        let singlePurpose: Set<AccountKind> = [.deposit, .leaseDeposit, .realEstate, .receivable, .insurance]
        var classAfter = input.assetClass
        if let expected = expectedClass, expected != input.assetClass {
            if input.accountKind.allowedAssetClasses.contains(expected) {
                classAfter = expected
                out.append(Mismatch(field: .assetClass, current: input.assetClass.label, suggested: expected.label))
            } else if singlePurpose.contains(input.accountKind) {
                classAfter = expected
                if accountMismatch(name: input.accountName, kind: input.accountKind) == nil {
                    let kind: AccountKind = expected == .deposit ? .deposit : .other
                    out.append(Mismatch(field: .accountKind, current: input.accountKind.label, suggested: kind.label))
                }
                out.append(Mismatch(field: .assetClass, current: input.assetClass.label, suggested: expected.label))
            }
        }
        if let type = own?.instrumentType, type != input.instrumentType, classAfter.allowedInstrumentTypes.contains(type) {
            out.append(Mismatch(field: .instrumentType, current: input.instrumentType.label, suggested: type.label))
        }
        if let country = own?.countryCode, country != input.countryCode {
            out.append(Mismatch(field: .country, current: countryLabel(input.countryCode), suggested: countryLabel(country)))
        }
        // 투자 국가 (273번) — 나라를 묻는 자산군일 때만.
        if let current = input.investmentCountryCode, let country = own?.investmentCountryCode,
           country != current, !nationless(classAfter) {
            out.append(Mismatch(field: .investmentCountry, current: countryLabel(current), suggested: countryLabel(country)))
        }
        // 혼합형인데 주식 비중을 안 적었다 — 자산군 막대가 통째로 한 칸이 된다(258번).
        let compactName = input.holdingName.lowercased().filter { !$0.isWhitespace }
        if mixedWords.contains(where: { compactName.contains($0) }), MixedFund.canMix(classAfter),
           input.equityShareBP == 0 {
            out.append(Mismatch(field: .equityShare, current: "안 적음", suggested: "주식 비중 적기"))
        }
        return out
    }

    /// 계좌 이름이 말하는 계좌 종류와 다르면 그 어긋남. 계좌마다 한 번 본다.
    public static func accountMismatch(name: String, kind: AccountKind) -> Mismatch? {
        guard case let (expected, _)? = accountKind(forAccount: name), expected != kind else { return nil }
        // **약한 단서는 투자 계좌를 흔들지 않는다** (275번). `연금저축 해외주식` 은 위에서 연금저축으로 잡히지만,
        // 이름이 `해외주식` 뿐인 ISA · 연금 계좌를 일반 위탁으로 바꾸라고 하면 틀린다. ISA · IRP 의 `정기예금` 도 그 안에서 맞다.
        let investing: Set<AccountKind> = [.general, .isa, .pensionSavings, .irp, .retirementPension]
        if expected == .general, investing.contains(kind) { return nil }
        if expected == .deposit, [.isa, .irp, .retirementPension].contains(kind) { return nil }
        return Mismatch(field: .accountKind, current: kind.label, suggested: expected.label)
    }

    /// 상장 국가 칸의 이름 — 종목 편집의 `상장 국가` 와 같은 말.
    public static func countryLabel(_ code: String) -> String {
        switch code {
        case "KR": return "한국"
        case "US": return "미국"
        default: return "기타"
        }
    }

    /// 화면 한 줄 — `엄마 · 금투자 · 실물 — 자산군 기타 → 금 · 원자재`. 계좌만의 줄은 `holding` 을 비운다.
    public static func line(member: String, account: String, holding: String?, _ mismatches: [Mismatch]) -> String {
        var names = [member, account.isEmpty ? "이름 없는 계좌" : account]
        if let holding { names.append(holding.isEmpty ? "이름 없음" : holding) }
        let place = names.filter { !$0.isEmpty }.joined(separator: " · ")
        let parts = mismatches.map { m -> String in
            switch m.field {
            case .assetClass: return "자산군 \(m.current) → \(m.suggested)"
            case .instrumentType: return "상품 종류 \(m.current) → \(m.suggested)"
            case .country: return "상장 국가 \(m.current) → \(m.suggested)"
            case .investmentCountry: return "투자 국가 \(m.current) → \(m.suggested)"
            case .accountKind: return "계좌 종류 \(m.current) → \(m.suggested)"
            case .equityShare: return "혼합형 주식 비중 안 적음"
            }
        }
        return "\(place) — \(parts.joined(separator: ", "))"
    }
}
