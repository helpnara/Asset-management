import Core
import SwiftUI

/// **도움말 · 용어집** (docs/05-roadmap.md G1).
///
/// 남에게 건네면 설명할 사람이 없다. 화면마다 "왜 이 기준인가" 는 진단 카드
/// 안에 이미 접혀 있으니, 여기는 **앱을 처음 여는 사람이 30초 안에 읽을
/// 것**과 **자주 헷갈리는 말**만 둔다. 실제 금액은 어디에도 없다.
struct HelpView: View {

    struct Entry: Identifiable {
        let term: String
        let meaning: String
        var id: String { term }
    }

    /// **처음 시작하는 순서** (194번 U8). 용어만 있고 무엇부터 하는지가 없었다.
    private static let firstSteps: [Entry] = [
        Entry(term: "1. 구성원", meaning: "자산 탭에서 사람을 넣습니다. 혼자면 한 명이면 됩니다. 맨 위 사람의 은퇴 나이가 계획의 은퇴 연도가 됩니다."),
        Entry(term: "2. 계좌 · 종목", meaning: "사람마다 계좌(증권 · 연금 · 예적금 · 보증금 …)를 만들고, 그 안에 종목과 지금 금액을 적습니다."),
        Entry(term: "3. 계획", meaning: "계획 탭에서 월 적립 · 기대수익률 · 은퇴 후 생활비를 적습니다. 모르면 0 으로 두고 아는 만큼 고칩니다."),
        Entry(term: "4. 주간 점검", meaning: "정한 요일에 알림이 오면 현황판 `지금 할 일` 의 `지금 입력` 으로 종목 값을 훑어 적습니다. 그 주에 새로 산 종목은 목록 맨 끝의 `종목 추가` 로 그 자리에서 넣습니다. 두 번 적으면 궤적이 그려집니다."),
    ]

    private static let howItWorks: [Entry] = [
        Entry(term: "매주 한 번, 직접 적는다",
              meaning: "시세를 가져오지 않습니다. 증권사·은행 앱에서 본 숫자를 내 손으로 옮겨 적는 것이 이 앱의 전부이고, 그래서 숫자를 믿을 수 있습니다. 해외 종목도 원화로 환산해 적습니다."),
        Entry(term: "계획선 위인가 아래인가",
              meaning: "계획 탭의 가정(월 적립 · 기대수익률 · 은퇴 연도)으로 그린 선이 계획선, 매주 적은 총액을 이은 선이 실적선입니다. 현황판의 궤적은 둘을 겹쳐 보입니다. 매월 적립을 고치면 계획선은 고친 날부터 새 금액으로 이어지고, 지나온 구간은 그대로입니다."),
        Entry(term: "가족이 함께 본다",
              meaning: "관리자가 초대하면 가족 각자의 아이폰 · 아이패드에서 같은 기록을 봅니다. 참가자는 관리자가 허락한 구성원의 종목만 고칠 수 있습니다. 설정 → 가족 에서 관리합니다."),
        Entry(term: "모르면 0",
              meaning: "은퇴 후 소득·생활비처럼 아직 모르는 값은 0 으로 두세요. 그 값이 필요한 진단은 \"입력 필요\" 로 표시되고, 나머지는 정상으로 계산됩니다."),
    ]

    /// **매주 · 매달 · 해마다** (286 · 287번 — 2.0 에 생긴 것). 2.0 은 "매주 · 매달 · 해마다 이어지는 앱" 이라,
    /// 새로 생긴 화면을 그 박자대로 적는다. 화면에 보이는 이름과 가는 길은 코드에서 확인한 그대로다.
    private static let rhythm: [Entry] = [
        Entry(term: "매주 — 지금 할 일",
              meaning: "현황판의 `지금 할 일` 에 이번 주 점검 · 이번 달 적립 · 챙길 것이 모입니다. 계좌 만기 · 올해 한도 · 계획 다시 보기 · 한 해 결산은 해당하는 때에만 같은 자리에 뜹니다. 줄을 누르면 그 화면이 열립니다."),
        Entry(term: "매주 — 캡처로 채우기",
              meaning: "주간 점검 왼쪽 위의 `캡처로 채우기` 에서 증권사 화면 캡처를 고르면, 기기 안에서 글자를 읽어 종목 금액을 미리 채웁니다. 캡처는 어디로도 보내지 않습니다. 채운 값을 훑어보고 `완료` 를 눌러야 기록되고, 앱 종목과 짝이 없는 줄은 눌러서 `새 종목으로 만들기` 를 고를 수 있습니다."),
        Entry(term: "매주 — 다음에 볼 것",
              meaning: "점검을 끝내면 완료 화면에 비중이 어긋난 종목 · 이번 달 적립 · 챙길 것 · 그 달의 회고가 뜹니다. 누르면 점검이 닫히고 그 화면으로 갑니다."),
        Entry(term: "매달 — 이번 달 적립",
              meaning: "자산 탭에서 구성원을 펼치면 이름 아래에 `이번 달 적립` 한 줄이 있습니다. 누르면 계획 탭의 월 적립을 계좌별 · 종목별로 어떻게 나누면 되는지 보여 줍니다. `세제혜택 고려` 를 켜면 IRP · 연금저축 · ISA 를 올해 남은 한도까지 먼저 채우고, 끄면 목표 비중에 가장 모자란 종목부터 나눕니다. 상태가 `적립중` 인 종목만 받습니다."),
        Entry(term: "매달 — 회고",
              meaning: "돌아보기 탭의 첫 화면입니다. 지난달에 넣은 돈과 자란 돈을 나눠 보입니다. `월간` 은 주마다의 순자산 선을, `연간` 은 달마다 넣은 돈 · 자란 돈 막대를 그립니다."),
        Entry(term: "해마다 — 한 해 결산",
              meaning: "그해의 마지막 점검을 끝내면 현황판 `지금 할 일` 에 `2026년 결산 · 새해 계획` 같은 줄이 뜨고 이듬해 1월 31일까지 있습니다. 한 해의 숫자 · 열두 달 · 우리가 한 일 · 새해에 다시 볼 것 · 올해의 한 줄을 옆으로 넘겨 봅니다. 지난 해의 결산은 돌아보기 탭에서 회고를 `연간` 으로 두면 나오는 `결산 넘겨 보기` 줄로 다시 엽니다."),
        Entry(term: "언제든 — 만약에",
              meaning: "계획 탭 맨 위에서 `만약에` 를 고르면 손잡이를 옮겨 은퇴 때의 금액이 어떻게 달라지는지 봅니다. `한 번 눌러 보기` 의 월 10만원 더 · 은퇴 2년 늦게 · 수익률 1%p 낮게 · 시장이 30% 빠지면 은 누르면 그 손잡이만 옮기고, 다시 누르면 돌아옵니다. 여기서 옮긴 값은 계획을 바꾸지 않습니다."),
    ]

    private static let glossary: [Entry] = [
        Entry(term: "목 · 실 · 감", meaning: "매일 한 줄씩 적는 목표 · 실적 · 감사. 주간 점검과는 별개로, 돈이 아니라 하루를 기록합니다."),
        Entry(term: "주간 점검", meaning: "매주 정한 요일(처음엔 토요일)에 종목 값을 훑어 적는 일. 끝내면 그 주의 총액이 궤적의 점 하나로 남습니다."),
        Entry(term: "매주 · 월 1회 · 고정", meaning: "종목마다 얼마나 자주 물어볼지. 예적금은 월 1회, 전월세보증금처럼 안 변하는 돈은 고정으로 두면 점검이 짧아집니다."),
        Entry(term: "기준값과 변동", meaning: "이번 주 처음 값을 고치는 순간, 그 전 값이 기준값이 됩니다. 변동은 지금 값 − 기준값입니다. 같은 주에 여러 번 고쳐도 기준값은 그대로입니다."),
        Entry(term: "오늘 돈 기준", meaning: "물가를 뺀 값. \"65세부터 월 150만원\" 은 지금 물가로 말한 것이라, 앱이 물가상승률만큼 알아서 키웁니다. 은퇴 후 소득·생활비는 전부 이 기준으로 적습니다."),
        Entry(term: "4% 규칙", meaning: "연 생활비의 25배가 있으면 해마다 4% 씩 꺼내 써도 원금이 오래 버틴다는 경험칙. 은퇴 필요 자금의 결승선입니다."),
        Entry(term: "기대수익률", meaning: "주식 · ETF 가 한 해 평균 얼마나 자랄지에 대한 가정. 채권 · 금 · 예적금 · 부동산은 각자의 값으로 따로 굴립니다. 보장이 아니라 가정입니다."),
        Entry(term: "지킴 · 주의 · 조치 · 입력 필요", meaning: "자산 진단의 네 상태. 조치는 위반이 아니라 \"할 일이 있다\" 입니다. 규칙은 막지 않고 알립니다."),
        Entry(term: "세제혜택 계좌", meaning: "IRP · 연금저축 · ISA. 같은 돈을 넣어도 세액공제만큼 먼저 붙으니 이 순서로 채우라고 진단이 알려 줍니다. 한도는 해가 바뀌면 사라집니다."),
        Entry(term: "올해 넣은 돈 · 한도 채움", meaning: "세제혜택 계좌의 연간 한도 가운데 올해 얼마를 넣었는지. 자산 진단 → 진단 기준 바꾸기 → 세제혜택 계좌에 적습니다. 한도를 다 채운 계좌는 자산 탭의 계좌 옆에 `한도 채움` 띠지가 붙고 이번 달 적립에서 빠집니다. 해가 바뀌면 0부터 다시 셉니다."),
        Entry(term: "적립중 · 동결", meaning: "종목의 상태. 종목 편집의 `상태` 에서 고릅니다. 동결한 종목에는 이번 달 적립을 나누지 않습니다 — 팔지는 않지만 더 사지도 않는 종목에 씁니다."),
        Entry(term: "상장 국가 · 투자 국가", meaning: "한국에 상장한 미국 지수 ETF 는 상장 국가가 한국, 투자 국가가 미국입니다. 국가 비중과 자산 진단의 국가 배분은 투자 국가로 가릅니다."),
        Entry(term: "분류 점검", meaning: "자산 진단의 카드 하나. 이름으로 미루어 자산군 · 상품 종류 · 국가가 어긋나 보이는 종목을 짚습니다. 이름만 보고 한 짐작이라, 일부러 그렇게 적은 곳은 `한 번에 고치기` 에서 `유지` 로 두면 이 기기에서 다시 묻지 않습니다."),
        Entry(term: "가족 자산 배분", meaning: "자산 탭 맨 위의 `가족 총자산`(혼자 쓰면 `총자산`) 줄을 누르면 구성원 · 지역 · 자산군 비중을 한 화면에서 보고, 지역 · 자산군의 목표 비중을 정합니다."),
        Entry(term: "실제 넣는 금액", meaning: "계획의 매월 적립과 다르게 넣고 있을 때만 적는 금액입니다. 계획 탭 → 실제 넣는 금액에서 언제부터 얼마를 적습니다. 계획선은 계획 금액으로만 그려 움직이지 않고, 돌아보기의 넣은 돈 · 자란 돈 어림과 현황판 지금 할 일의 계획보다 덜 넣는 중 줄이 이 금액을 읽습니다. 여섯 달 넘게 어긋나면 다시 계획대로 넣을지 계획을 고칠지 한 번 묻습니다."),
        Entry(term: "약 n개월 앞 · 뒤", meaning: "현황판과 점검 완료의 계획 대비 줄 끝에 붙는 말. 지금 금액이 계획선의 몇 달 뒤 자리와 같은지(앞), 몇 달 전 자리와 같은지(뒤)입니다. 차이가 한 달이 안 되거나 1% 안쪽이면 적지 않습니다."),
        Entry(term: "챙길 것", meaning: "계획 탭 → 내가 정한 것 → 챙길 것. 잊으면 안 되는 일을 적어 둡니다. 날짜를 적으면 30일 전과 당일 아침 9시에 알리고 현황판 `지금 할 일` 에도 뜹니다."),
        Entry(term: "관리자 · 참가자", meaning: "관리자는 처음 만든 사람 — 계획과 가족을 관리합니다. 참가자는 초대받은 가족으로, 허락된 구성원의 종목만 고칩니다."),
        Entry(term: "월간 회고", meaning: "매달 1일, 지난달에 얼마가 들어가고 얼마가 자랐는지 한 장으로 돌아봅니다. 돌아보기 탭의 첫 화면입니다."),
        Entry(term: "1페이지", meaning: "계획 전체를 종이 한 장에 담은 문서. 냉장고에 붙이거나 가족에게 보내는 용도입니다. 설정 → 내보내기."),
        Entry(term: "금액 빼고 공유", meaning: "점검 완료 · 회고 · 결산의 `그림으로 공유` 바로 아래에 있습니다. 금액 대신 비율 · 주수 · 계획 대비만 담은 그림을 만듭니다. `그림으로 공유` 에는 금액이 그대로 나옵니다."),
        Entry(term: "되돌리기 지점", meaning: "주간 점검을 끝낼 때마다 그때의 기록 전부를 이 기기 안에 한 벌 남깁니다 — 한 주에 하나, 최근 8주. 설정 → 내보내기 → 저절로 남긴 되돌리기 지점에서 파일로 꺼내거나 그 지점으로 되돌립니다. 되돌리기는 관리자 기기에서만 됩니다."),
    ]

    @State private var trial = TrialMode.shared

    /// CI 스크린샷이 아래 구역을 찍게 — `-helpScrollTo rhythm` · `rhythmEnd` · `glossaryNew` · `glossaryNewEnd` ·
    /// `glossaryEnd` (287번). 글이 전부인 화면이라 맨 위만 찍으면 새로 더한 글을 심판이 못 본다.
    /// 줄의 이름표는 `ForEach` 가 붙인 용어 그대로다(`Entry.id`).
    private static let scrollTarget: (id: String, anchor: UnitPoint)? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-helpScrollTo"),
              index + 1 < arguments.count else { return nil }
        let id: String?
        let anchor: UnitPoint
        switch arguments[index + 1] {
        case "rhythm":
            id = HelpView.rhythm.first?.id
            anchor = .top
        case "rhythmEnd":
            id = HelpView.rhythm.last?.id
            anchor = .bottom
        case "glossaryNew":
            id = "올해 넣은 돈 · 한도 채움"
            anchor = .top
        case "glossaryNewEnd":
            id = "챙길 것"
            anchor = .bottom
        case "glossaryEnd":
            id = HelpView.glossary.last?.id
            anchor = .bottom
        default:
            return nil
        }
        guard let id else { return nil }
        return (id: id, anchor: anchor)
    }()

    var body: some View {
        ScrollViewReader { proxy in
            list
                .task {
                    guard let target = Self.scrollTarget else { return }
                    try? await Task.sleep(for: .milliseconds(400))
                    proxy.scrollTo(target.id, anchor: target.anchor)
                }
        }
        .readableWidth()
        .navigationTitle("도움말 · 용어집")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var list: some View {
        List {
            // **체험에 다시 들어가는 길** (194번 U9). 환영 화면에서 "나중에" 를 누르거나 체험을
            // 끝낸 사람은 다시 둘러볼 길이 없었다. 체험은 인메모리라 실제 기록을 건드리지 않는다.
            if !trial.isActive {
                Section {
                    Button("체험 자료로 둘러보기") { trial.begin() }
                } footer: {
                    Text("가상의 가족 넷 · 12주 기록으로 궤적 · 진단 · 만약에(계획 탭)를 둘러봅니다. 실제 기록은 그대로이고, 위쪽 띠의 `내 자료로 시작` 으로 돌아옵니다.")
                }
            }

            Section {
                ForEach(Self.firstSteps) { row($0) }
            } header: {
                Text("처음 시작하는 순서")
            }

            Section {
                ForEach(Self.howItWorks) { row($0) }
            } header: {
                Text("이 앱은 이렇게 씁니다")
            }

            Section {
                ForEach(Self.rhythm) { row($0) }
            } header: {
                Text("매주 · 매달 · 해마다")
            } footer: {
                Text("2.0 에서 자리가 바뀐 것은 설정 탭 맨 아래의 `새로워진 것` 에 있습니다.")
            }

            Section {
                ForEach(Self.glossary) { row($0) }
            } header: {
                Text("용어")
            } footer: {
                Text("진단 규칙마다 \"왜 이 기준인가\" 는 자산 진단 화면의 각 카드 안에 있습니다.")
            }
        }
    }

    private func row(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.term)
                .font(.scaled(14, weight: .semibold))
                .foregroundStyle(Color.ink)
            Text(entry.meaning)
                .font(.scaled(12.5))
                .foregroundStyle(Color.muted)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}
