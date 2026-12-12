import Foundation

/// **증권사 보유 화면 캡처에서 종목 · 평가금액을 고른다** (docs/25 J3, 11-20 사용자: *"착수하자. 시험 화면 만들어줘"*).
///
/// 글자 인식(Vision)은 앱 쪽 일이고, 여기는 **읽은 글자 줄에서 무엇이 무엇인지** 만 정한다 — 그래서
/// 리눅스에서도 시험된다. 화면 배치를 미리 알지 않는다(증권사마다 다르다):
/// 0. **표 머리줄** — `평가금액` 과 같은 줄이 모두 이름표(셋 이상)면 표다. 그 열(위아래로 쌓인 칸이면 몇째 단인지)을 기억한다
/// 1. 계좌 총액 — 표면 머리줄 위 `평가금액` 이름표 오른쪽 금액, 아니면 맨 위에서 가장 큰 글씨의 금액
///    (같은 줄에 종목 이름이 있으면 첫 종목의 금액이지 총액이 아니다 — 총액 없는 화면). `출금가능금액` 같은 현금도 읽어 둔다
/// 2. 숫자가 아닌 왼쪽 줄 = 종목 이름 (두 줄로 꺾인 이름은 붙이고, 같은 줄에 겹친 아이콘 글자는 버린다)
/// 3. 이름 아래 · 다음 이름 전에서 평가금액 — 표면 그 열, 아니면 `평가금액` 이름표 줄, 없으면 가장 큰 글씨
///    (같으면 큰 값). 부호(+ −)가 붙은 손익 · % · 주 · 소수 · 매입 · 원금 · 현재가 · 담보 는 뺀다.
///    **금액이 하나도 없는 이름은 종목이 아니다** (메뉴 · 탭 · 묶음 머리)
/// 4. **검산** — 읽은 금액의 합(화면 총액이 현금을 품었으면 + 현금) = 계좌 총액(해외 종목 환산 반올림만큼 종목 수 × 1원 봐줌).
///    맞지 않으면 사람이 본다
///
/// 규칙은 `Tools/ocr-sim/parser.py` 와 줄 단위로 같다 — 가상 캡처 18장(실제 화면 배치를 본뜬 9장 포함)으로 다듬었다.
public enum CaptureParser {

    /// 글자 한 줄. 좌표는 그림 크기에 대한 비율(0~1), **위에서부터**.
    public struct Line: Sendable, Hashable {
        public let text: String
        public let x: Double
        public let top: Double
        public let width: Double
        public let height: Double

        public init(text: String, x: Double, top: Double, width: Double, height: Double) {
            self.text = text
            self.x = x
            self.top = top
            self.width = width
            self.height = height
        }

        var bottom: Double { top + height }
        var centerX: Double { x + width / 2 }
        var centerY: Double { top + height / 2 }
    }

    public struct Item: Sendable, Hashable {
        public let name: String
        /// 평가금액(원). 못 고르면 nil.
        public let valueMinor: Int?

        public init(name: String, valueMinor: Int?) {
            self.name = name
            self.valueMinor = valueMinor
        }
    }

    public struct Result: Sendable, Hashable {
        /// 계좌를 알아볼 줄(종류 · 번호 · 이름) — 있으면.
        public let accountLine: String?
        public let totalMinor: Int?
        public let items: [Item]
        /// 화면의 현금(`출금가능금액` · `예수금`) — 있으면. 계좌 총액이 현금을 품은 화면의 검산에 쓴다.
        public var cashMinor: Int?
        /// 화면의 비용(`수수료` · `제세금` · `예상매도비용`) — 있으면. 계좌 총액이 팔면 받을 돈(비용을 뺀 값)인 화면의 검산에 쓴다(227번).
        public var feeMinor: Int?
        /// 금액이 **달러로만** 적힌 종목 수(229번) — 증권사 앱이 `$` 로 보이는 화면. 읽지 않고 `원` 으로 바꿔 찍어 달라고 알린다.
        public var dollarAmounts = 0
        /// 본문이 시작되는 자리(머리 아래 끝, 없으면 −1) — 여러 장을 이을 때 둘째 장부터의 머리를 버리는 데 쓴다(226번).
        var bodyTop: Double = -1

        public init(accountLine: String?, totalMinor: Int?, items: [Item], cashMinor: Int? = nil, feeMinor: Int? = nil) {
            self.accountLine = accountLine
            self.totalMinor = totalMinor
            self.items = items
            self.cashMinor = cashMinor
            self.feeMinor = feeMinor
        }

        public var sumMinor: Int { items.reduce(0) { $0 + ($1.valueMinor ?? 0) } }
        /// **총액이 품은 것** — 화면에 적힌 현금은 더하고 비용은 빼서 총액과 맞는 조합(현금 · 비용 · 둘 다)이 있으면 그것.
        /// 없으면 둘 다 nil — 합만으로 견준다.
        public var applied: (cashMinor: Int?, feeMinor: Int?) {
            guard let totalMinor else { return (nil, nil) }
            var combos: [(Int?, Int?)] = []
            if let cashMinor { combos.append((cashMinor, nil)) }
            if let feeMinor { combos.append((nil, feeMinor)) }
            if let cashMinor, let feeMinor { combos.append((cashMinor, feeMinor)) }
            for (cash, fee) in combos where abs(totalMinor - (sumMinor + (cash ?? 0) - (fee ?? 0))) <= items.count {
                return (cash, fee)
            }
            return (nil, nil)
        }
        /// 총액과 견줄 합 — 화면 총액이 현금을 품었거나 비용을 뺐으면 그것까지.
        public var expectedSumMinor: Int {
            let (cash, fee) = applied
            return sumMinor + (cash ?? 0) - (fee ?? 0)
        }
        /// 총액이 없으면 nil — 검산할 수 없다. 해외 종목은 원화 환산 반올림으로 몇 원 다를 수 있어 종목 수만큼(원) 봐준다.
        public var isBalanced: Bool? {
            guard let totalMinor else { return nil }
            guard !items.isEmpty, items.allSatisfy({ $0.valueMinor != nil }) else { return false }
            return abs(totalMinor - expectedSumMinor) <= items.count
        }
    }

    static let labels: Set<String> = Set<String>(["평가금액", "평가액", "평가금", "매입금액", "매입가", "매입단가", "수익률", "손익률", "투자원금",
                                      "종목명", "잔고", "체결", "손익", "평가손익", "보유", "보유수량", "주문", "주문가능", "현재가",
                                      "평균단가", "평단가", "수량", "매도가능",
                                      // 표 보기의 열 이름표 — `종목명 · 총 수익 · 1주 평균 금액 · 총 금액` (토스 표 보기, 232번)
                                      "총수익", "1주평균금액", "평균금액", "총금액"]).union(assetWords)
    static let valueLabels: Set<String> = ["평가금액", "평가액", "평가금"]
    static let totalLabels: Set<String> = Set<String>(["평가금액", "평가액", "평가금", "총평가금액", "총평가액", "총평가",
                                                       "평가금액합계", "평가합계"]).union(assetWords)
    /// 계좌 총액 이름표 — `자산 43,491 원` 처럼 총액 옆에 붙는 말. 종목 이름이 아니다 (228번, 자산이 종목으로 읽힌 일).
    static let assetWords: Set<String> = ["자산", "총자산", "순자산", "추정자산", "예탁자산", "총예탁자산", "추정예탁자산",
                                          "평가자산", "총평가자산"]
    /// 이 말 바로 뒤의 숫자는 평가금액이 아니다.
    static let notValuePrefixes = ["매입", "원금", "손익", "평균", "단가", "현재가", "매수", "평단", "담보", "환율", "예수금",
                                   "출금", "가능금액"]
    static let cashWords = ["출금가능", "예수금", "주문가능현금"]
    /// 총액에서 빠진 비용 — 화면 총액이 '팔면 받을 돈'(수수료 · 세금을 뺀 값)일 때 (227번).
    static let feeWords = ["수수료", "제세금", "매도비용", "예상비용", "제비용"]
    /// 부호 — 텍스트 인식이 마이너스를 여러 줄표로 읽는다(11-21 `–7,4xx,xxx` 가 부호 없는 금액이 되어 종목이 됨).
    static let signs = "+-−‐‑‒–—―﹣－"
    static let numberPattern = #"[+\-−‐‑‒–—―﹣－]?\d{1,3}(?:,\d{3})+(?:원)?"#

    /// 빈칸만 걷는다 — 괄호 안도 남긴다(`현금잔고(예수금)` 의 예수금, 228번). 현금 · 비용 줄 알아보기에 쓴다.
    static func plain(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// **배당 이름표 줄인가** (230번) — `배당금` · `이번 달 배당금 12,345원` · `배당금 내역 ›` · `예상 배당금(세전)`.
    /// 종목이 아니고 그 금액은 평가금이 아니다. **이름표로만 된 줄**만 본다 — `미국배당다우존스` 같은 종목 이름에도 배당이 들어 있다.
    static func dividendLine(_ text: String) -> Bool {
        let head = text.replacingOccurrences(of: #"\([^)]*\)|[+\-−‐‑‒–—―﹣－]?[\d,.]+\s*(원|%)?"#, with: "",
                                             options: .regularExpression)
        return plain(head).range(of: #"^(이번달|이달|올해|받을|받은|예상|누적|지난달|월|연간)?(배당금?|분배금)(예정|예정금|내역|일정|캘린더|보기|합계)?[›>]?$"#,
                                 options: .regularExpression) != nil
    }

    /// 현금 · 비용 줄인가 — 종목이 아니라 총액이 품거나 뺀 돈.
    static func moneyWord(_ text: String) -> Bool {
        let squeezed = plain(text)
        return (cashWords + feeWords).contains { squeezed.contains($0) }
    }

    /// 쉼표 없는 작은 금액까지(`491원`) — 현금 · 비용 칸에서만 쓴다(228번). 수량 · 비율 · 손익 괄호 · 소수는 뺀다.
    /// 부호(−)가 붙은 것은 비용 줄에서만(`signed`).
    static func looseAmount(in text: String, signed: Bool) -> Int? {
        guard let pattern = try? NSRegularExpression(
            pattern: #"(?<![\d,.])([+\-−‐‑‒–—―﹣－]?)(\d{1,3}(?:,\d{3})*)(?![\d,.%(]|\s?%|\s?주)"#) else { return nil }
        let fixed = digitsFixed(text)
        let ns = fixed as NSString
        for match in pattern.matches(in: fixed, range: NSRange(location: 0, length: ns.length)) {
            if match.range(at: 1).length > 0 && !signed { continue }
            return Int(ns.substring(with: match.range(at: 2)).filter(\.isNumber))
        }
        return nil
    }

    /// 달러로 적힌 평가금인가 — `$3,303.22`. `0.93 USD` 같은 현재가 줄은 아니다(평가금은 원화, 현재가만 달러인 화면).
    static func isDollar(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespaces)
            .range(of: #"^(?:US)?\$\s?\d{1,3}(?:,\d{3})*(?:\.\d+)?$"#, options: .regularExpression) != nil
    }

    /// 이름표 비교용 — 괄호 안(`(%)` · `(장마감)`) · % · 빈칸을 걷는다.
    static func label(_ text: String) -> String {
        var out = text.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "%", with: "")
        out.removeAll { $0.isWhitespace }
        return out
    }

    /// 이름표 줄인가 — 끝에 붙은 한 글자 조각까지 봐준다(`종목명 7` · `총 금액 C` · `1주 평균 금액 〈` — 정렬 화살표를
    /// 텍스트 인식이 글자로 읽는다, 232번 실제 화면).
    static func isLabel(_ text: String) -> Bool {
        if labels.contains(label(text)) { return true }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let range = trimmed.range(of: #"\s+\S$"#, options: .regularExpression) else { return false }
        let head = String(trimmed[..<range.lowerBound])
        return !head.isEmpty && labels.contains(label(head))
    }

    /// 숫자 사이에 낀 닮은 글자를 숫자로 — 텍스트 인식이 굵은 1 을 l · I 로, 0 을 O 로 읽을 때. **길이는 그대로**(자리 어림이 안 어긋난다).
    static func digitsFixed(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<=[\d,])[lI|](?=[\d,원]|$)"#, with: "1", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=[\d,])[Oo](?=[\d,원]|$)"#, with: "0", options: .regularExpression)
            .replacingOccurrences(of: #"(?<=\d)B(?=[\d,원]|$)"#, with: "8", options: .regularExpression)
            // 쉼표 뒤 빈칸 — `250, 001원` 을 `250,001 원` 으로(빈칸을 뒤로 옮겨 길이는 그대로). 11-21 SPYM 을 놓친 일.
            // 뒤로 쉼표 묶음이 더 이어져도 끝까지 — `123, 456,789원` 을 `123,456,789 원` 으로. 예전에는 빈칸을 `456` 뒤로
            // 옮겨 `123,456` 만 읽었다(264번, 12-12 계좌 총액이 1,000 분의 1 로).
            .replacingOccurrences(of: #"(\d),\s(\d{3}(?:,\d{3})*)(?!\d)"#, with: "$1,$2 ", options: .regularExpression)
    }

    /// **은행 거래내역 화면인가** (234번) — 입출금 줄 왼쪽의 이름은 보낸 사람 · 받는 곳 · 적요지 종목이 아니다. 두 꼴:
    /// ① `잔액 6,100,000원` 줄과 `+ 100,000원` 처럼 부호로 시작하는 금액만 있는 줄이 함께 있다(은행 앱)
    /// ② 오른쪽에 **부호 금액만 있는 줄 바로 아래 부호 없는 금액만 있는 줄**(그 뒤 잔액)이 두 번 넘게 있다(`잔액` 이름표 없는 통장 · 모으기)
    /// 부호 금액은 쉼표 없는 작은 입출금(`+474원`)도 — 대신 `원` 이 붙어 있어야 한다.
    static func isLedger(_ rows: [Line]) -> Bool {
        let balance = #"^잔액\d{1,3}(?:,\d{3})+원?$"#
        let signedPattern = #"^[+\-−‐‑‒–—―﹣－]\d{1,3}(?:,\d{3})*원$"#
        let amountOnly = #"^\d{1,3}(?:,\d{3})+\s?원?$"#
        let signed = rows.filter { plain(digitsFixed($0.text)).range(of: signedPattern, options: .regularExpression) != nil }
        if !signed.isEmpty, rows.contains(where: { plain(digitsFixed($0.text)).range(of: balance, options: .regularExpression) != nil }) {
            return true
        }
        let paired = signed.filter { line in
            line.x > 0.5 && rows.contains { other in
                other != line && other.x > 0.5 && other.top - line.top > 0 && other.top - line.top < line.height * 2.5
                    && digitsFixed(other.text).trimmingCharacters(in: .whitespaces)
                        .range(of: amountOnly, options: .regularExpression) != nil
            }
        }
        return paired.count >= 2
    }

    /// 첫 금액의 크기 — 부호(−)가 붙어 있어도. 비용 줄(`-12,345`)을 읽을 때.
    static func anyAmount(in text: String) -> Int? {
        guard let number = try? NSRegularExpression(pattern: numberPattern) else { return nil }
        let fixed = digitsFixed(text)
        let ns = fixed as NSString
        return number.firstMatch(in: fixed, range: NSRange(location: 0, length: ns.length))
            .flatMap { Int(ns.substring(with: $0.range).filter(\.isNumber)) }
    }

    /// 부호 없는 첫 금액 — 현금 줄처럼 앞말을 가리지 않고 읽을 때.
    static func unsignedAmount(in text: String) -> Int? {
        guard let number = try? NSRegularExpression(pattern: numberPattern) else { return nil }
        let fixed = digitsFixed(text)
        let ns = fixed as NSString
        for match in number.matches(in: fixed, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: match.range)
            if let first = token.first, signs.contains(first) { continue }
            return Int(token.filter(\.isNumber))
        }
        return nil
    }

    static func sameRow(_ a: Line, _ b: Line) -> Bool {
        abs(a.centerY - b.centerY) < max(a.height, b.height) * 0.6
    }

    /// 그 줄에서 평가금액 후보가 될 금액(원)과 글자 자리.
    static func amountSpans(in text: String) -> [(value: Int, range: NSRange)] {
        // 정규식은 그 자리에서 만든다 — 정적 값으로 두면 `NSRegularExpression` 이 Sendable 이 아니라 Swift 6 이 막는다.
        guard let number = try? NSRegularExpression(pattern: numberPattern) else { return [] }
        let text = digitsFixed(text)
        let ns = text as NSString
        var out: [(value: Int, range: NSRange)] = []
        for match in number.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: match.range)
            if let first = token.first, signs.contains(first) { continue }
            guard var value = Int(token.filter(\.isNumber)) else { continue }
            var range = match.range
            // 금액 바로 뒤에 숫자가 붙어 있다 — 쉼표 하나를 빠뜨리고 읽은 것(`6,000000`, 11-21 딸 계좌 총액).
            // 정확히 세 자리면 빠진 쉼표로 보고 붙이고, 아니면 망가진 숫자라 고르지 않는다(앞부분만 고르면 틀린 값이 된다).
            let next = ns.substring(with: NSRange(location: NSMaxRange(range), length: min(4, ns.length - NSMaxRange(range))))
            if !token.hasSuffix("원"), next.first?.isNumber == true {
                guard next.range(of: #"^\d{3}(?!\d)"#, options: .regularExpression) != nil,
                      let tail = Int(next.prefix(3)) else { continue }
                value = value * 1000 + tail
                range.length += 3
            }
            let afterStart = NSMaxRange(range)
            let after = ns.substring(with: NSRange(location: afterStart, length: min(2, ns.length - afterStart)))
            if after.hasPrefix("주") || after.hasPrefix("%") || after.hasPrefix("(") { continue }
            // `금액 (12.4%)` — 빈칸 하나 두고 괄호가 오면 손익과 비율이다
            let wider = ns.substring(with: NSRange(location: afterStart, length: min(3, ns.length - afterStart)))
            if wider.range(of: #"^\s?\("#, options: .regularExpression) != nil { continue }
            if after.range(of: #"^\.\d"#, options: .regularExpression) != nil { continue }   // 소수 — 환율 1,352.70
            if after.hasPrefix(",") { continue }   // 쉼표 뒤가 끊긴 숫자 — 덜 읽은 것은 고르지 않는다
            let beforeStart = max(0, match.range.location - 6)
            let before = ns.substring(with: NSRange(location: beforeStart, length: match.range.location - beforeStart))
            if notValuePrefixes.contains(where: { before.contains($0) }) { continue }
            out.append((value, range))
        }
        return out
    }

    /// 그 줄에서 평가금액 후보가 될 금액(원).
    public static func amounts(in text: String) -> [Int] {
        amountSpans(in: text).map(\.value)
    }

    /// 줄을 빈칸으로 나눈 낱말 — 자리는 글자 수 비율로 어림한다(텍스트 인식이 표의 칸을 붙여 읽을 때).
    static func words(_ line: Line) -> [Line] {
        guard let word = try? NSRegularExpression(pattern: #"\S+"#) else { return [] }
        let ns = line.text as NSString
        let count = Double(max(1, ns.length))
        return word.matches(in: line.text, range: NSRange(location: 0, length: ns.length)).map { match in
            Line(text: ns.substring(with: match.range),
                 x: line.x + line.width * Double(match.range.location) / count, top: line.top,
                 width: line.width * Double(match.range.length) / count, height: line.height)
        }
    }

    /// 금액과 그 자리(낱말 크기의 상자).
    struct Placed {
        let value: Int
        let box: Line
        /// 읽어 낸 줄과 그 줄에서 금액이 끝나는 자리 — 총액의 떨어진 끝 세 자리를 붙일 때 쓴다(`withTail`).
        let line: Line
        let end: Int
    }

    /// 그 금액의 오른쪽 끝 — 한 줄에 금액이 여럿이면 글자 자리로 어림한다 (232번 열 맞추기).
    static func rightEdge(_ line: Line, value: Int) -> Double {
        placed(line).first { $0.value == value }.map { $0.box.x + $0.box.width } ?? line.x + line.width
    }

    static func placed(_ line: Line) -> [Placed] {
        let count = Double(max(1, (line.text as NSString).length))
        return amountSpans(in: line.text).map { span in
            Placed(value: span.value,
                   box: Line(text: "", x: line.x + line.width * Double(span.range.location) / count, top: line.top,
                             width: line.width * Double(span.range.length) / count, height: line.height),
                   line: line, end: NSMaxRange(span.range))
        }
    }

    /// **총액의 끝 세 자리가 떨어져 읽혔을 때 붙인다** (11-21 빌드 152 — `10,8xx,xxx` 를 앞 두 묶음만 읽음).
    /// 텍스트 인식이 마지막 쉼표를 빈칸 · 점으로 읽거나(`6,000 000`), 끝 묶음을 따로 읽었을 때(`6,000` | `000`).
    /// **총액에만 쓴다** — 표의 한 줄에서는 이웃 칸의 세 자리 숫자를 잘못 붙일 수 있다.
    static func withTail(_ value: Int, line: Line, end: Int, rightEdge: Double, rows: [Line]) -> Int {
        let text = digitsFixed(line.text) as NSString
        if end < text.length,
           let tail = try? NSRegularExpression(pattern: #"[ ,.]\d{3}(?![\d,.주%(])"#),
           let match = tail.firstMatch(in: text as String, options: .anchored,
                                       range: NSRange(location: end, length: text.length - end)),
           let digits = Int(text.substring(with: match.range).filter(\.isNumber)) {
            return value * 1000 + digits
        }
        for other in rows where other != line && sameRow(other, line)
            && other.x >= rightEdge - 0.005 && other.x <= rightEdge + 0.04 {
            let trimmed = other.text.trimmingCharacters(in: .whitespaces)
            if trimmed.range(of: #"^[,.]?\d{3}(원)?$"#, options: .regularExpression) != nil,
               let digits = Int(trimmed.filter(\.isNumber)) {
                return value * 1000 + digits
            }
        }
        return value
    }

    /// **목록형 종목 줄의 금액** — 끝 세 자리가 떨어져 읽혔으면 붙인다 (QQQM 이 `31,5xx` 로 읽힌 일, 11-21).
    /// `5,000 000원`(마지막 쉼표를 빈칸으로) · `5,000,` | `000원`(끝 묶음을 따로). 표의 열 고르기(머리줄)에는 쓰지 않는다 —
    /// 표에서는 이웃 칸의 숫자가 같은 줄에 붙어 읽힐 수 있다. 목록형은 금액 칸이 줄 끝에 홀로 있다.
    static func lineValues(_ line: Line, rows: [Line]) -> [Int] {
        let count = Double(max(1, (line.text as NSString).length))
        let spans = amountSpans(in: line.text)
        if !spans.isEmpty {
            return spans.map { span in
                let end = NSMaxRange(span.range)
                return withTail(span.value, line: line, end: end,
                                rightEdge: line.x + line.width * Double(end) / count, rows: rows)
            }
        }
        // `5,000,` — 끝 묶음이 따로 읽힌 앞 조각
        let trimmed = digitsFixed(line.text).trimmingCharacters(in: .whitespaces)
        guard trimmed.range(of: #"^\d{1,3}(,\d{3})+[,.]$"#, options: .regularExpression) != nil,
              let value = Int(trimmed.dropLast().filter(\.isNumber)) else { return [] }
        let joined = withTail(value, line: line, end: (line.text as NSString).length,
                              rightEdge: line.x + line.width, rows: rows)
        return joined == value ? [] : [joined]
    }

    static func isName(_ line: Line) -> Bool {
        let text = line.text.trimmingCharacters(in: .whitespaces)
        guard line.x < 0.5, !isLabel(text) else { return false }
        guard text.unicodeScalars.contains(where: { CharacterSet.letters.contains($0) }) else { return false }
        // 숫자 묶음(1,234)이 든 줄은 이름이 아니다 — 매입 … · 투자원금 … · 수량 줄 (쉼표 뒤 빈칸 `현재가 390, 000원` 도)
        if digitsFixed(text).range(of: #"\d,\d{3}"#, options: .regularExpression) != nil { return false }
        if text.contains("****") || text.hasPrefix("총 ") || text.contains("평가손익") { return false }
        if text.range(of: #"\d{2,}-\d{2,}"#, options: .regularExpression) != nil { return false }   // 계좌 번호 줄
        // 현금 · 비용 줄은 종목이 아니다 (227번 · 228번 괄호 안까지 — `현금잔고(예수금)`)
        if moneyWord(text) { return false }
        if dividendLine(text) { return false }   // 배당 이름표 줄 (230번)
        // 한 글자 한글 · 낱자 — 가려진 글자 · 아이콘 조각(`트` · `ㅧ`)
        if text.count == 1, let scalar = text.unicodeScalars.first,
           (0xAC00...0xD7A3).contains(scalar.value) || (0x3131...0x318E).contains(scalar.value) { return false }
        // 숫자에 단위만 붙은 줄 — 0.123456주 · 652원
        if text.contains(where: \.isNumber),
           text.allSatisfy({ $0.isNumber || $0.isWhitespace || ".,+-−%()$주원좌개".contains($0) }) { return false }
        // 숫자 + 글자 한 자 — 단위를 잘못 읽어도(3.123456수) 이름이 아니다. 소수거나 세 자리 이상일 때만(3M 같은 이름은 남긴다)
        if text.range(of: #"^[+\-−]?\d[\d,.]*\s*[^\d\s]?$"#, options: .regularExpression) != nil,
           text.contains(".") || text.filter(\.isNumber).count >= 3 { return false }
        return true
    }

    /// 표의 평가금액 열.
    struct Column {
        /// 머리줄의 이름표 낱말들 — 금액이 어느 열인지 가장 가까운 이름표로 정한다.
        let block: [Line]
        let x: Double
        let tolerance: Double
        /// 한 칸에 위아래로 쌓인 이름표 가운데 `평가금액` 이 몇째 단인가(0 부터).
        let rank: Int
        /// 머리줄 아래 끝 — 여기부터 종목.
        let start: Double
        /// 머리줄 위 끝 — 계좌 총액은 이보다 위에서 찾는다.
        let top: Double

        func contains(_ box: Line) -> Bool {
            guard let nearest = block.min(by: { abs($0.centerX - box.centerX) < abs($1.centerX - box.centerX) }) else { return false }
            return abs(nearest.centerX - x) < tolerance
        }
    }

    public static func parse(_ lines: [Line]) -> Result {
        parse(lines, findsTotal: true)
    }

    /// **모임통장 첫 화면** (234번) — 통장 잔액(큰 글씨, `0원` 도)과 그 안 보관함 `N원 보관중`. 앱에는 **한 종목으로 합쳐** 적는다
    /// (11-29 사용자 답). 이름은 잔액 바로 위 왼쪽 줄. 보관중 줄이 없거나 그 위에 금액만 있는 줄이 없으면 nil.
    static func pooledAccount(_ rows: [Line]) -> Result? {
        let storedPattern = #"^(\d{1,3}(?:,\d{3})*)원보관중$"#
        let barePattern = #"^(\d{1,3}(?:,\d{3})*)원$"#
        func flat(_ line: Line) -> String { plain(digitsFixed(line.text)) }
        func won(_ text: String) -> Int { Int(text.prefix { $0 != "원" }.filter(\.isNumber)) ?? 0 }
        let stored = rows.filter { flat($0).range(of: storedPattern, options: .regularExpression) != nil }
        guard let first = stored.min(by: { $0.top < $1.top }) else { return nil }
        let bare = rows.filter {
            $0.top < first.top && $0.x < 0.5 && flat($0).range(of: barePattern, options: .regularExpression) != nil
        }
        guard let head = bare.max(by: { $0.height < $1.height }) else { return nil }
        let value = won(flat(head)) + stored.reduce(0) { $0 + won(flat($1)) }
        let above = rows.filter { line in
            line.top < head.top && line.x < 0.5 && !isLabel(line.text)
                && line.text.range(of: #"[^\W\d_]"#, options: .regularExpression) != nil
                && amounts(in: line.text).isEmpty
        }
        let name = above.last?.text.trimmingCharacters(in: .whitespaces) ?? "통장"
        var result = Result(accountLine: name, totalMinor: value, items: [Item(name: name, valueMinor: value)])
        result.bodyTop = head.bottom
        return result
    }

    static func parse(_ lines: [Line], findsTotal: Bool) -> Result {
        let rows = lines.sorted { ($0.top, $0.x) < ($1.top, $1.x) }
        if let pooled = pooledAccount(rows) { return pooled }
        let tokens = rows.flatMap(words).sorted { ($0.top, $0.x) < ($1.top, $1.x) }
        let amountsPlaced = rows.flatMap(placed)

        // 0) 표 머리줄 — `평가금액` 과 같은 줄이 모두 이름표(셋 이상)
        func labelRow(_ token: Line) -> Bool {
            tokens.filter { sameRow($0, token) }.allSatisfy { labels.contains(label($0.text)) }
        }
        var column: Column?
        if let header = tokens.first(where: { token in
            valueLabels.contains(label(token.text)) && tokens.filter { sameRow($0, token) }.count >= 3 && labelRow(token)
        }) {
            let block = tokens.filter {
                $0.top >= header.top - header.height * 0.5 && $0.top <= header.top + header.height * 3
                    && labels.contains(label($0.text)) && labelRow($0)
            }
            let tolerance = max(header.width * 0.5, 0.03)
            let stacked = block.filter { abs($0.centerX - header.centerX) < tolerance }
            column = Column(block: block, x: header.centerX, tolerance: tolerance,
                            rank: stacked.filter { $0.top < header.top - header.height * 0.3 }.count,
                            start: block.map(\.bottom).max() ?? header.bottom,
                            top: header.top - header.height * 0.5)
        }

        // 1) 계좌 총액 — 표가 있으면 머리줄 위 `평가금액` 같은 이름표 오른쪽의 금액, 없으면 위쪽 30% 의 가장 큰 글씨
        var total: Int?
        var totalLine: Line?
        // 다시 읽을 때(`findsTotal` 거짓)는 두 길 모두 끈다 — 표의 이름표 총액도 틀렸을 수 있고, 켜 두면 끝없이 다시 읽는다
        if let column, findsTotal {
            for token in tokens where token.top < column.top && totalLabels.contains(label(token.text)) {
                let right = amountsPlaced.filter { sameRow($0.box, token) && $0.box.x >= token.x + token.width - 0.01 }
                if let nearest = right.min(by: { $0.box.x < $1.box.x }) {
                    total = withTail(nearest.value, line: nearest.line, end: nearest.end,
                                     rightEdge: nearest.box.x + nearest.box.width, rows: rows)
                    break
                }
            }
        }
        if total == nil, findsTotal {
            // 총액 자리 — 위쪽 30%, 또는 **첫 종목 줄 위까지**(그게 더 아래면). 토스처럼 맨 위에 계좌 탭 · 원화 · 달러 카드가
            // 있으면 총액이 37% 쯤에 온다(11-21). 첫 종목 줄 = 같은 줄 오른쪽에 금액이 있는 이름 줄.
            let itemTops = rows.filter { line in
                isName(line) && rows.contains { $0 != line && sameRow($0, line) && $0.x > 0.5 && !amounts(in: $0.text).isEmpty }
            }.map(\.top)
            let reach = itemTops.min().map { max(0.30, $0) } ?? 0.30
            let limit = min(reach, column?.top ?? reach)
            // 같은 줄 왼쪽에 종목 이름이 있으면 총액이 아니라 첫 종목의 금액이다(총액이 없는 화면)
            let head = rows.filter { line in
                line.top < limit && !amounts(in: line.text).isEmpty
                    && !rows.contains { $0 != line && sameRow($0, line) && isName($0) }
            }
            if let line = head.max(by: { $0.height < $1.height }), let first = amountSpans(in: line.text).first {
                totalLine = line
                let end = NSMaxRange(first.range)
                let rightEdge = line.x + line.width * Double(end) / Double(max(1, (line.text as NSString).length))
                total = withTail(first.value, line: line, end: end, rightEdge: rightEdge, rows: rows)
            }
        }
        let start = column?.start ?? totalLine?.bottom ?? -1
        let edge = column?.top ?? totalLine?.top ?? 0.30
        var accountLine = rows.first {
            $0.top < edge && ($0.text.contains("*") || $0.text.range(of: #"\d{2,}-\d{2,}"#, options: .regularExpression) != nil)
        }?.text
        if accountLine == nil, let totalLine {
            accountLine = rows.last { $0.top < totalLine.top && isName($0) }?.text
        }
        // 은행 거래내역 화면 (234번) — 예금 · 청약 · 적금 계좌는 **상품 하나 = 잔액**이다. 입출금 줄은 읽지 않는다.
        // 상품 이름은 계좌 줄 바로 위 왼쪽 줄(`주택청약종합저축 ⌄` — 끝의 펼침 표시 한 글자는 뗀다), 없으면 계좌 줄
        if isLedger(rows) {
            var ledgerItems: [Item] = []
            if let total {
                let anchor = rows.first { $0.text == accountLine } ?? totalLine
                let above = rows.filter { line in
                    guard let anchor else { return false }
                    return line.top < anchor.top && line.x < 0.5 && !isLabel(line.text)
                        && line.text.range(of: #"[^\W\d_]"#, options: .regularExpression) != nil
                        && amounts(in: line.text).isEmpty
                }
                var name = (above.last?.text ?? accountLine ?? "잔액").trimmingCharacters(in: .whitespaces)
                if let range = name.range(of: #"\s+[^\w\s]$"#, options: .regularExpression), range.lowerBound > name.startIndex {
                    name = String(name[..<range.lowerBound])
                }
                ledgerItems = [Item(name: name, valueMinor: total)]
            }
            var ledger = Result(accountLine: accountLine, totalMinor: total, items: ledgerItems)
            ledger.bodyTop = start
            return ledger
        }
        let body = rows.filter { $0.top > start }

        // 현금(출금가능 · 예수금) — 그 이름표 줄이나 같은 줄 오른쪽의 금액
        var cash: Int?
        for line in rows where cashWords.contains(where: { plain(line.text).contains($0) }) {
            cash = unsignedAmount(in: line.text)
                ?? rows.filter { $0 != line && sameRow($0, line) && $0.x > line.x && unsignedAmount(in: $0.text) != nil }
                    .min(by: { $0.x < $1.x }).flatMap { unsignedAmount(in: $0.text) }
            if cash != nil { break }
        }
        // 비용(수수료 · 제세금 · 예상매도비용) — 현금과 같은 자리에서, 부호가 붙어 있어도 크기만 (227번)
        var fee: Int?
        for line in rows where feeWords.contains(where: { plain(line.text).contains($0) }) {
            fee = anyAmount(in: line.text)
                ?? rows.filter { $0 != line && sameRow($0, line) && $0.x > line.x && anyAmount(in: $0.text) != nil }
                    .min(by: { $0.x < $1.x }).flatMap { anyAmount(in: $0.text) }
            if fee != nil { break }
        }

        // 2) 이름 — 두 줄로 꺾인 것은 붙이고(바로 아래 · 같은 왼쪽), 같은 줄에 겹친 것(아이콘 안 글자)은 큰 글씨 하나만
        // 현금 · 비용 이름표만 있는 줄(`현금잔고(예수금)` — 금액은 아래 줄)도 자리를 잡아 둔다: 앞 종목의 금액 칸이 거기서
        // 끝나고, 그 아래 금액은 현금 · 비용으로 읽는다(228번). 금액이 같은 줄에 있는 현금 줄은 위에서 이미 읽었다
        enum Slot { case item, cash, fee, skip }
        var names: [Line] = []
        var slots: [Slot] = []
        // 꺾인 이름의 줄 사이는 **바로 위 조각**의 글씨 높이로 잰다 — 붙인 덩어리의 높이로 재면 붙일수록 커져 화면 전체가
        // 한 이름이 된다(232번 실제 화면: 다섯 종목이 한 이름이 되어 소계와 같은 값으로 검산을 통과했다)
        var fragmentHeight = 0.0
        for line in body {
            // 배당 이름표 줄 (230번) — 자리만 잡는다: 앞 종목의 금액 칸이 거기서 끝나고, 그 줄 · 아래 금액은 어디에도 안 쓴다
            if line.x < 0.5, dividendLine(line.text) {
                names.append(line)
                slots.append(.skip)
                continue
            }
            if line.x < 0.5, moneyWord(line.text),
               line.text.range(of: #"\d,\d{3}"#, options: .regularExpression) == nil {
                names.append(line)
                slots.append(feeWords.contains { plain(line.text).contains($0) } ? .fee : .cash)
                continue
            }
            guard isName(line) else { continue }
            if let previous = names.last, slots.last == .item {
                let gap = line.top - previous.bottom
                if abs(line.x - previous.x) < 0.02, gap > 0, gap < fragmentHeight * 0.9 {
                    names[names.count - 1] = Line(text: previous.text + " " + line.text, x: previous.x, top: previous.top,
                                                  width: max(previous.width, line.width),
                                                  height: line.bottom - previous.top)
                    fragmentHeight = line.height
                    continue
                }
                if sameRow(line, previous) {
                    if line.height > previous.height {
                        names[names.count - 1] = line
                        fragmentHeight = line.height
                    }
                    continue
                }
            }
            names.append(line)
            slots.append(.item)
            fragmentHeight = line.height
        }

        // 3) 이름마다 평가금액. 금액이 하나도 없는 이름(메뉴 · 탭 · 묶음 머리)은 종목이 아니다
        var items: [Item] = []
        var dollars = 0
        /// 종목마다 후보 금액(오른쪽 끝 · 위 · 값) — 검산이 안 맞으면 같은 열로 다시 고른다(232번). 표 열로 고른 종목은 nil.
        var pools: [[(edge: Double, top: Double, value: Int)]?] = []
        /// 묶음 소계 — `Alpha` / `587,601원` (232번).
        var subtotals: [Int] = []
        for (index, name) in names.enumerated() {
            let low = name.top - name.height * 0.6
            // 마지막 이름은 끝까지 — 이어 붙인 여러 장(226번)은 1 을 넘는다
            let high = index + 1 < names.count ? names[index + 1].top - names[index + 1].height * 0.6 : .infinity
            if slots[index] == .skip { continue }
            if slots[index] != .item {
                let band = body.filter { $0.top >= low && $0.top < high && $0 != name && $0.x > 0.25 }
                    .sorted { ($0.top, $0.x) < ($1.top, $1.x) }
                let value = band.lazy.compactMap { looseAmount(in: $0.text, signed: slots[index] == .fee) }.first
                if slots[index] == .cash, cash == nil { cash = value }
                if slots[index] == .fee, fee == nil { fee = value }
                continue
            }
            if let column {
                let candidates = amountsPlaced
                    .filter { $0.box.top >= low && $0.box.top < high && column.contains($0.box) }
                    .sorted { $0.box.top < $1.box.top }
                guard !candidates.isEmpty else { continue }
                pools.append(nil)
                items.append(Item(name: name.text,
                                  valueMinor: candidates.count > column.rank ? candidates[column.rank].value : nil))
            } else {
                let band = body.filter { $0.top >= low && $0.top < high && $0 != name }
                // 묶음 소계 (232번) — 이름 바로 아래 같은 왼쪽 자리의 **훨씬 큰 글씨** 금액(`Alpha` / `587,601원 -7.6%`).
                // 종목이 아니다(오른쪽에 다음 종목의 올라간 칸이 걸려 있어도). 계좌 총액이 화면에 없으면 소계의 합으로 검산한다
                if let big = band.first(where: { line in
                    line.x <= 0.25 && abs(line.x - name.x) < 0.03 && line.top > name.top
                        && line.top < name.bottom + name.height * 2 && line.height > name.height * 1.3
                        && digitsFixed(line.text).trimmingCharacters(in: .whitespaces)
                            .range(of: #"^\d{1,3}(?:,\d{3})+\s?원?(?:\s|$)"#, options: .regularExpression) != nil
                }), let subtotal = amounts(in: big.text).first {
                    subtotals.append(subtotal)
                    continue
                }
                // 같은 줄 왼쪽에 평가금액이 아닌 이름표(`현재가(장마감)` · `매입금액` …)가 있으면 그 줄의 금액은 아니다
                func otherLabelLeft(_ line: Line) -> Bool {
                    rows.contains { sameRow($0, line) && $0.x < line.x && labels.subtracting(valueLabels).contains(label($0.text)) }
                }
                var candidates: [(line: Line, value: Int)] = band.flatMap { line in
                    line.x > 0.25 && !otherLabelLeft(line) ? lineValues(line, rows: rows).map { (line, $0) } : []
                }
                if candidates.isEmpty {
                    // 오른쪽에 금액이 하나도 없으면 — 이름 **바로 아래 같은 왼쪽 자리에 금액만 있는 줄** (231번, 비중 도넛 화면:
                    // `VOO` / `54,xxx,xxx원` 이 왼쪽에 쌓이고 오른쪽은 `42.8%`). 수량 · 매입 줄은 금액만 있는 줄이 아니라 안 걸린다
                    // 글씨가 이름보다 훨씬 크면(1.3배 넘게) 묶음 소계다 — `Alpha` / `587,601원` (토스 표 보기, 231번 검토 중 찾음)
                    let stacked = band.filter { line in
                        line.x <= 0.25 && abs(line.x - name.x) < 0.03 && line.top > name.top && line.height <= name.height * 1.3
                            && digitsFixed(line.text).trimmingCharacters(in: .whitespaces)
                                .range(of: #"^\d{1,3}(?:,\d{3})+\s?원?$"#, options: .regularExpression) != nil
                    }
                    candidates = stacked.prefix(1).flatMap { line in amounts(in: line.text).map { (line: line, value: $0) } }
                }
                guard !candidates.isEmpty else {
                    // 원화 금액이 하나도 없고 달러 금액만 있는 종목 (229번) — 증권사 앱이 `$` 로 보이는 화면. 앱은 원화로만 적고
                    // 환율을 가져오지 않으므로(ADR-0005) 읽지 않고, `원` 으로 바꿔 찍어 달라고 알린다
                    if band.contains(where: { $0.x > 0.5 && isDollar($0.text) }) { dollars += 1 }
                    continue
                }
                if let mark = band.first(where: { valueLabels.contains(label($0.text)) }) {
                    candidates.sort { abs($0.line.centerY - mark.centerY) < abs($1.line.centerY - mark.centerY) }
                } else {
                    candidates.sort { ($0.line.height, $0.value) > ($1.line.height, $1.value) }
                }
                pools.append(candidates.filter { $0.line.x > 0.25 }
                    .map { (edge: rightEdge($0.line, value: $0.value), top: $0.line.top, value: $0.value) })
                items.append(Item(name: name.text, valueMinor: candidates.first?.value))
            }
        }
        // 총액이 가장 큰 종목보다 작을 수는 없다 — 머리 없는 장(아래로 넘겨 찍은 장)에서 종목 금액을 총액으로 잡은 것이다.
        // 그 줄을 머리로 삼아 계좌 줄 · 본문 시작까지 틀렸으니(위쪽 종목이 빠지고 종목 이름이 계좌 줄이 된다, 226번)
        // **총액 없이 처음부터 다시 읽는다**
        if let value = total, let largest = items.compactMap(\.valueMinor).max(), value < largest {
            return parse(lines, findsTotal: false)
        }
        // 묶음 소계가 본문에 있으면 머리에서 잡은 총액은 **첫 묶음의 소계**다(토스 표 보기 — 계좌 총액이 화면에 없다).
        // 총액 없이 처음부터 다시 읽어 소계를 모두 모은다 (232번 실제 화면)
        if findsTotal, !subtotals.isEmpty {
            return parse(lines, findsTotal: false)
        }
        // 계좌 총액이 화면에 없고 묶음 소계가 있으면 그 합 (232번)
        if total == nil, !subtotals.isEmpty, !items.isEmpty, subtotals.count <= items.count {
            total = subtotals.reduce(0, +)
        }
        // **검산이 답을 고른다** (232번) — 고른 값으로 합이 안 맞으면, 종목마다 같은 열(오른쪽 끝이 맞는 칸)의 후보로 다시 고른다.
        // 합이 총액과 맞는 열이 딱 하나면 그 열이다(1주 평균 금액이 총 금액보다 큰 1주 미만 보유 · 열 이름표를 모르는 표)
        if let total, !items.isEmpty, pools.count == items.count {
            let generic = pools.compactMap { $0 }
            func balanced(_ values: [Int?]) -> Bool {
                Result(accountLine: nil, totalMinor: total,
                       items: zip(items, values).map { Item(name: $0.name, valueMinor: $1) },
                       cashMinor: cash, feeMinor: fee).isBalanced == true
            }
            if generic.count == items.count, generic.allSatisfy({ !$0.isEmpty }), !balanced(items.map(\.valueMinor)) {
                // 오른쪽 끝을 0.02 안으로 모아 열을 만든다
                var columns: [[Double]] = []
                for edge in Set(generic.flatMap { $0.map { ($0.edge * 1000).rounded() / 1000 } }).sorted() {
                    if let last = columns.last?.last, edge - last <= 0.02 {
                        columns[columns.count - 1].append(edge)
                    } else {
                        columns.append([edge])
                    }
                }
                var found: Set<[Int]> = []
                var near: [(gap: Int, values: [Int])] = []
                for column in columns {
                    let center = column.reduce(0, +) / Double(column.count)
                    let reach = 0.02 + (column[column.count - 1] - column[0]) / 2
                    let values = generic.compactMap { pool in
                        pool.filter { abs($0.edge - center) <= reach }.min { $0.top < $1.top }?.value
                    }
                    guard values.count == items.count else { continue }
                    if balanced(values) { found.insert(values) }
                    if !near.contains(where: { $0.values == values }) {
                        near.append((gap: abs(total - values.reduce(0, +)), values: values))
                    }
                }
                if found.count == 1, let values = found.first {
                    items = zip(items, values).map { Item(name: $0.name, valueMinor: $1) }
                } else if found.isEmpty, !near.isEmpty {
                    // 딱 맞는 열이 없으면 **거의 맞는 열 하나** — 소계가 수수료 · 환산 반올림만큼(총액의 0.3% 안) 다르고, 다른 열은
                    // 그 열보다 열 배 넘게 어긋날 때만(토스 표 보기 Alpha 소계가 종목 합과 몇십 원 달랐다). 차이는 검산 칸이 그대로 보여 준다
                    near.sort { $0.gap != $1.gap ? $0.gap < $1.gap : $0.values.lexicographicallyPrecedes($1.values) }
                    let best = near[0]
                    let limit = Double(total) * 0.003
                    if Double(best.gap) <= limit,
                       near.dropFirst().allSatisfy({ Double($0.gap) > max(Double(best.gap) * 10, limit) }) {
                        items = zip(items, best.values).map { Item(name: $0.name, valueMinor: $1) }
                    }
                }
            }
        }
        var result = Result(accountLine: accountLine, totalMinor: total, items: items, cashMinor: cash, feeMinor: fee)
        result.bodyTop = start
        result.dollarAmounts = dollars
        return result
    }

    // MARK: - 이름 맞추기

    /// 비교용으로 다듬는다 — 빈칸 · 말줄임 · 괄호 앞뒤 공백을 걷는다.
    static func normalized(_ name: String) -> String {
        name.replacingOccurrences(of: "...", with: "…")
            .replacingOccurrences(of: "…", with: "")
            .filter { !$0.isWhitespace }
            .lowercased()
    }

    /// 0~1. 편집 거리 기준.
    static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a), y = Array(b)
        if x.isEmpty && y.isEmpty { return 1 }
        if x.isEmpty || y.isEmpty { return 0 }
        var previous = Array(0...y.count)
        for i in 1...x.count {
            var current = [i] + Array(repeating: 0, count: y.count)
            for j in 1...y.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            previous = current
        }
        return 1 - Double(previous[y.count]) / Double(max(x.count, y.count))
    }

    /// 읽은 이름을 앱 종목 이름 가운데 하나와 짝짓는다. **잘린 이름(…)은 앞부분이 맞는 하나** →
    /// 앱 이름이 읽은 긴 이름 속에 든 것(긴 펀드 이름 — 가장 긴 것) → 가장 비슷한 것. 0.6 아래면 짝이 없다고 본다.
    public static func match(_ read: String, among candidates: [String]) -> (index: Int, score: Double)? {
        let clean = normalized(read)
        guard !clean.isEmpty else { return nil }
        let prefixLength = max(4, clean.count - 1)
        let prefix = String(clean.prefix(prefixLength))
        let prefixed = candidates.indices.filter { normalized(candidates[$0]).hasPrefix(prefix) }
        if prefixed.count == 1 { return (index: prefixed[0], score: 1) }
        let inside = candidates.indices.filter {
            let name = normalized(candidates[$0])
            return name.count >= 4 && clean.contains(name)
        }
        if let longest = inside.max(by: { normalized(candidates[$0]).count < normalized(candidates[$1]).count }) {
            return (index: longest, score: 0.9)
        }
        let scored = candidates.indices.map { (index: $0, score: similarity(clean, normalized(candidates[$0]))) }
        guard let best = scored.max(by: { $0.score < $1.score }), best.score >= 0.6 else { return nil }
        return best
    }
}
