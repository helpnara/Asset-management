import Foundation
import CoreData

/// 운용 원칙 — 1페이지 D블록.
///
/// 원본 계획서에서 가장 사람 냄새가 나는 부분이다. "하락장에도 멈추지 않는다"
/// 같은 문장은 앱이 지어낼 수 없다. 그래서 **담을 곳만 만들고 문장은 사용자가
/// 쓴다** (docs/08-feedback.md 10번).
///
/// 자동 점검이 되는 것과 안 되는 것이 섞여 있다. 되는 것은 자산 진단이
/// 이미 여섯 가지를 보고 있으므로, 여기서는 **글로 남기는 몫**만 맡는다.
extension Principle {
    convenience init(context: NSManagedObjectContext, order: Int = 1, title: String = "", detail: String = "") {
        self.init(context: context)
        self.order = order
        self.title = title
        self.detail = detail
    }
}

/// 기본 원칙 스물둘 — "느린 부자의 10가지 원칙" + 앞서 쓰던 스물여섯을 합친 것 (docs/08-feedback.md 24번 → 211번 → 233번),
/// 그리고 256번에서 더한 하나(`내가 할 일과 시간이 할 일을 나눕니다`).
///
/// **233번(2026-11-28)에서 사용자가 다듬기를 청했다** — *"지금 가지고 있는 목록과 통합해서 …
/// 말투부터 중요도 순서로 다시 정렬"*. 그 전까지는 "원문 그대로, 앱이 다듬지 않는다" 였다.
/// 그래서 이번 문장도 사용자의 두 목록에서만 왔다: 말투를 `~합니다` 로 맞추고, 같은 뜻은
/// 한 원칙의 설명으로 합쳤다. 어느 옛 원칙이 어디로 갔는지는 233번 표에 있다.
///
/// **순서가 중요도다.** 1 ~ 10 은 사용자가 고른 열 가지 그 순서, 11 ~ 21 은 앞서 쓰던 것 중 남은 것.
///
/// **첫 실행 때 자동으로 심지 않는다.** 그러면 이미 쓰고 있는 사람에게는 영영
/// 오지 않는다. 운용 원칙 화면의 `기본 원칙 넣기` 버튼이 채운다. 옛 기본 원칙이
/// 남아 있으면 `새 기본 원칙으로 바꾸기` 가 대신 뜬다 (`legacyTitles`).
enum DefaultPrinciples {
    struct Item: Hashable {
        let title: String
        var detail: String = ""
    }

    static let items: [Item] = [
        // 1 ~ 10 — 느린 부자의 10가지 원칙 (233번, 사용자 순서 그대로)
        Item(title: "먼저 나에게 투자합니다",
             detail: "월급이 들어오면 미래의 나를 위한 몫부터 떼어 둡니다. 쓰고 남은 돈이 아니라, 떼고 남은 돈으로 삽니다. 소비보다 자산을 먼저 만듭니다."),
        Item(title: "나이만큼 투자 비율을 높입니다",
             detail: "20대는 월급의 10%, 30대는 15~20%, 40대는 30~40%. 시간이 줄어든 만큼 비율로 채웁니다."),
        Item(title: "오늘 시작하는 것이 가장 빠릅니다",
             detail: "복리는 처음 10년은 조용하고, 20년 뒤부터 크게 자랍니다. 다 배우고 시작하면 그만큼의 시간을 잃습니다. 오늘이 남은 인생에서 가장 젊은 날이고, 투자하기 가장 좋은 날은 어제였습니다."),
        Item(title: "하루 2만 원이 노후를 바꿉니다",
             detail: "한 달 50만 원은 하루 2만 원입니다. 오늘의 커피 한 잔이 30년 뒤 어떤 돈이 될지 떠올려 봅니다."),
        Item(title: "부자처럼 보이려 하지 않습니다",
             detail: "비싼 차와 명품은 자산이 아니라 자산을 줄이는 지출입니다. 진짜 부자는 겉모습이 아니라 돈에 휘둘리지 않는 사람입니다. 그래서 생활 습관이 중요합니다."),
        Item(title: "사고팔지 않고, 모아 갑니다",
             detail: "주식은 매매 기술이 아니라 기업을 소유하는 일입니다. 차트와 소문 대신, 보유한 주식 수가 늘어나는 것을 봅니다. ETF 도 가격보다 몇 주를 가졌는지를 보며 꾸준히 모읍니다."),
        Item(title: "좋은 빚과 나쁜 빚을 구분합니다",
             detail: "갚는 기간과 자산을 갖고 있는 기간이 맞으면 좋은 빚, 소비를 위한 빚은 나쁜 빚입니다. 빚으로 주식을 사지 않습니다 — 빚으로 산 주식은 변동성을 버티지 못합니다."),
        Item(title: "집에 모든 것을 걸지 않습니다",
             detail: "부동산은 전체 자산의 35%를 넘지 않게 합니다. 한 곳에 쏠린 자산은 한 번에 흔들립니다. 집 마련에 집착하지 않고, 전월세가 자가 대비 적절한지 5% 규칙으로 따져 봅니다."),
        Item(title: "노후 목표는 1년 생활비의 25배입니다",
             detail: "그만큼 모으면 매년 4%씩 꺼내 써도 원금이 줄지 않습니다. 목표가 숫자로 보이면 오늘 할 일도 보입니다."),
        Item(title: "나이가 들수록 천천히 지킵니다",
             detail: "주식 비중은 '110 − 나이'를 기준으로 조금씩 줄입니다. 젊을 때는 키우고, 나이 들어서는 지킵니다."),
        // 11 ~ 21 — 앞서 쓰던 스물여섯 가운데 위 열에 합쳐지지 않은 것 (211번 원문을 같은 말투로)
        Item(title: "투자는 노후를 위한 것입니다",
             detail: "주식 투자를 하는 유일한 이유는 노후 준비입니다. 투자는 돈을 버는 기술이 아니라 삶을 설계하는 철학입니다."),
        Item(title: "여유자금으로 오래 투자합니다",
             detail: "자금의 성격이 중요합니다. 전월세 자금, 대출금은 투자금으로 쓰지 않습니다."),
        Item(title: "하락을 두려워하지 않습니다",
             detail: "시장의 변동성이 아니라 함께하고 싶은 기업에 투자한 것입니다. 믿고 기다립니다. 내가 투자한 기업이 어제와 오늘 바뀌었는지를 봅니다."),
        Item(title: "주가보다 기업을 봅니다",
             detail: "주식 투자는 그 회사의 주인이 되는 일입니다. 변동성보다 펀더멘털에 관심을 둡니다."),
        Item(title: "때를 맞추려 하지 않습니다",
             detail: "No market timing, fully invested! 가격을 맞추려 하지 않고 늘 투자해 둡니다."),
        // 256번(12-06) — 강의 "씨앗을 파헤치지 말고 해야 할 일을 하며 기다린다". 이미 쓰는 기기에는
        // `기본 원칙 넣기` 로 맨 뒤에 붙는다. 이 자리는 새로 시작하는 사람의 순서다.
        Item(title: "내가 할 일과 시간이 할 일을 나눕니다",
             detail: "매주 적고, 원칙대로 넣고, 돌아보는 것은 내 일입니다. 불어나는 것은 시간의 일입니다. 심은 씨앗을 날마다 파헤치면 싹이 나지 않습니다 — 주식 창 대신 물을 주고 잡초를 뽑습니다."),
        Item(title: "남을 따라 투자하지 않습니다",
             detail: "남이 벌었다는 곳마다 옮겨 다니면 구덩이만 남습니다. 신중히 고른 한 곳을 꾸준히 파야 우물이 됩니다."),
        Item(title: "단순하게 투자합니다",
             detail: "경우의 수를 줄입니다. 투자 방향도 종목 수도 단순해야 관리할 수 있습니다."),
        Item(title: "ISA · 연금저축 · 퇴직연금을 활용합니다"),
        Item(title: "돈이 일하게 합니다",
             detail: "내 노동만 일하게 두지 않습니다. 자본과 자산이 일하게 만듭니다."),
        Item(title: "아이에게 점수보다 금융을 가르칩니다",
             detail: "금융과 문제를 푸는 힘을 가르칩니다. 사교육비(30조 원)보다 투자를 — 아이들도 부자가 될 수 있게 합니다."),
        Item(title: "투자는 철학이고 훈련입니다",
             detail: "주식은 철학이고 훈련이고 라이프스타일입니다. 미루지 않고 습관으로 이어 갑니다."),
    ]

    /// 원칙 화면 맨 아래에 늘 붙는 말 (233번 — 사용자 목록의 `※` 줄 그대로).
    static let disclaimer = "이 원칙들은 자산 관리를 위한 참고 기준이며, 특정 상품에 대한 투자 권유가 아닙니다. 투자 판단과 그 결과의 책임은 본인에게 있습니다."

    /// 211번 기본 원칙 스물여섯의 제목 — 233번에서 위 스물하나로 합쳤다.
    /// 기기에 이 제목이 남아 있으면 `새 기본 원칙으로 바꾸기` 가 뜬다. **지우지 않는다** —
    /// 아직 옛 판을 쓰던 기기가 언제 이 판으로 올라올지 모른다.
    /// 18번은 사용자 기기에 오타(`인생애서`)로 남아 있을 수 있어 둘 다 둔다(211번).
    static let legacyTitles: Set<String> = [
        "주식투자하는 유일한 이유는 노후준비하기 위함이다.",
        "시간에 투자하라",
        "빚내서 투자하지 마라",
        "여유자금으로 장기 투자하라",
        "주가보다 기업을 보라",
        "하락을 두려워하지 마라",
        "남을 따라 투자하지 마라",
        "ETF를 꾸준히 모아라",
        "ISA·연금저축·퇴직연금을 활용하라",
        "소비보다 자산을 먼저 만들어라",
        "일찍 시작하고 오래 투자하라",
        "복리는 시간과 함께 커진다",
        "노후 준비는 지금부터 시작하라",
        "부동산에 자산을 과도하게 집중하지 마라",
        "돈(자본, 자산)이 일하게 만들어라",
        "자녀에게 점수보다 금융과 문제해결 능력을 가르쳐라",
        "투자는 돈을 버는 기술이 아니라 삶을 설계하는 철학이다",
        "오늘이 내 남은 인생에서 가장 젊은 날이다",
        "오늘이 내 남은 인생애서 가장 젊은 날이다",
        "심플하게 살자! 경우의 수를 줄이자!",
        "No market timing, fully invested!",
        "주식은 철학이고 훈련이고 라이프스타일이다",
        "아이들에게 사교육비(30조원)보다는 투자를!",
        "집 마련에 집착하지 마라",
        "부자처럼 보이려고 하지 말고 진짜 부자가 되어라.",
        "투자하기 가장 좋은 날은 어제께다.",
        "주식 투자는 그 회사의 주인이 되는 것이다.",
    ]

    /// 이미 적어 둔 것과 겹치지 않게 **빠진 것만** 고른다 — 제목으로 견준다.
    /// 두 번 눌러도 스물하나가 마흔둘이 되지 않는다.
    static func missing(from existing: [Principle]) -> [Item] {
        missing(fromTitles: existing.map(\.title))
    }

    /// 제목은 기본과 같은데 **설명이 빈** 원칙 — 기본에 설명이 생긴 것 (256번 `남을 따라 투자하지 않습니다`).
    /// `기본 원칙 넣기` 가 빠진 원칙을 넣으면서 이 설명도 함께 채운다. 사용자가 적은 설명은 건드리지 않는다.
    static func blankDetails(in existing: [Principle]) -> [(Principle, String)] {
        let byTitle = Dictionary(items.filter { !$0.detail.isEmpty }.map { (normalized($0.title), $0.detail) },
                                 uniquingKeysWith: { first, _ in first })
        return existing.compactMap { principle in
            guard principle.detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let detail = byTitle[normalized(principle.title)] else { return nil }
            return (principle, detail)
        }
    }

    static func missing(fromTitles existing: [String]) -> [Item] {
        let have = Set(existing.map(normalized))
        return items.filter { !have.contains(normalized($0.title)) }
    }

    /// 기기에 남아 있는 옛 기본 원칙 (211번 스물여섯 중 제목이 그대로인 것).
    static func legacy(in existing: [Principle]) -> [Principle] {
        existing.filter { isLegacy($0.title) }
    }

    static func isLegacy(_ title: String) -> Bool {
        legacyTitles.contains(normalized(title))
    }

    private static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 무엇이 언제 어떻게 바뀌었는지.
///
/// 가족 공유(13번)를 붙이면 "누가" 가 참가자 이름이 되지만, **공유가 없어도
/// 쓸모가 있다** — 지난주에 내가 무엇을 고쳤는지 돌아볼 수 있다.
/// 스키마를 바꾸는 김에 지금 넣어 둔다. 나중에 넣으면 배포가 한 번 더 필요하다.
///
/// **전부 기록하지 않는다.** 주간 점검 입력 · 계좌와 종목 추가·삭제 ·
/// 계획 값 변경 셋만 남긴다. 모든 필드를 남기면 금세 쓸모없이 길어진다.
extension ChangeLog {
    convenience init(context: NSManagedObjectContext, kind: ChangeKind = .other, subject: String = "", summary: String = "", actor: String = "") {
        self.init(context: context)
        self.kindRaw = kind.rawValue
        self.subject = subject
        self.summary = summary
        self.actor = actor
    }
}

enum ChangeKind: String, Codable, Sendable, CaseIterable {
    case weeklyEntry    // 주간 점검 입력
    case structure      // 계좌 · 종목 추가와 삭제
    case planValue      // 계획 값 변경
    /// 선을 넘긴 주 — 억 단위 · 두 배 · 목표 · 연속 기록 (88번).
    case milestone
    /// 자산 탭에서 평가액을 직접 고쳤다 (111번). 주간 점검 밖의 값 변경.
    case valueEdit
    case other

    var label: String {
        switch self {
        case .weeklyEntry: return "주간 점검"
        case .structure: return "구성 변경"
        case .planValue: return "계획 변경"
        case .milestone: return "축하"
        case .valueEdit: return "값 변경"
        case .other: return "기타"
        }
    }
}

extension ChangeLog {
    var kind: ChangeKind { ChangeKind(rawValue: kindRaw) ?? .other }
}
