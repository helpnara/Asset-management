import SwiftUI

/// **새로워진 것** (docs/08-feedback.md 281번 · docs/17 K19).
///
/// 2.0 에서 탭이 바뀌었다. 매주 쓰던 사람이 업데이트한 날 "회고가 어디 갔지" 가 되면 안 되므로,
/// **업데이트한 뒤 첫 실행에 한 번** 옮겨진 자리를 보여 준다. 그 뒤에는 `설정` 탭 맨 아래 `도움말` 구역의 `새로워진 것` 줄에서
/// 다시 본다. 처음 깐 사람에게는 띄우지 않는다 — 옛 자리를 모르는 사람에게 "옮겼습니다" 는 소음이다.
///
/// 내용은 **이 판에 실제로 들어 있는 것만** 적는다. 다음 묶음이 들어오면 줄을 더하고 `edition` 을 올린다.
///
/// **판 2 (282번 — 2.0 ② 흐름).** `지금 할 일` · `다음에 볼 것` · 점검 안 `종목 추가` 를 더했다. 탭 안내(판 1)를 이미 본
/// 기기에는 새로 생긴 것부터, 아직 못 본 기기(1.0 에서 바로 올라온 사람)에는 탭부터 보여 준다 — 길을 먼저 알아야 한다.
///
/// **판 3 (283번 — 2.0 ③ 해의 리듬).** 한 해 결산과 쓰기 시작한 해의 회고를 더했다. 탭을 이미 본 기기에는 결산부터,
/// 못 본 기기에는 탭 → 매주(판 2) → 해마다(판 3) 순서로.
enum WhatsNew {
    /// 알릴 내용의 판 번호. 기기에 적힌 값보다 크면 한 번 띄운다.
    static let edition = 6
    /// 탭이 바뀐 것을 알린 판. 기기에 적힌 값이 이보다 작으면 탭 안내를 아직 못 봤다.
    static let tabsEdition = 1
    static let seenKey = "whatsNew.seenEdition"

    struct Row: Identifiable {
        let icon: String
        let title: String
        let detail: String
        var id: String { title }
    }

    struct Move: Identifiable {
        let before: String
        let now: String
        var id: String { before }
    }

    /// 탭 줄 — 왼쪽부터. 아이콘은 탭 줄의 것과 같다.
    static let tabs: [Row] = [
        Row(icon: "chart.bar", title: "현황판 · 자산 · 계획",
            detail: "자리도 이름도 그대로입니다."),
        Row(icon: "clock.arrow.circlepath", title: "돌아보기",
            detail: "새 탭입니다. 누르면 이번 달 회고가 바로 열리고, 맨 위 카드에서 자산 진단 · 지난 기록 · 변경 이력 · 목 · 실 · 감으로 갑니다."),
        Row(icon: "gearshape", title: "설정",
            detail: "더보기의 새 이름입니다. 내보내기 · 알림 · 앱 설정 · 가족 · 동기화 · 도움말이 순서 그대로 있습니다."),
    ]

    /// **새로 생긴 것** (판 2 · 282번) — 화면에 보이는 이름 그대로 적는다.
    static let flow: [Row] = [
        Row(icon: "checklist", title: "현황판 — 지금 할 일",
            detail: "이번 주 점검과 챙길 것 카드가 한 장이 됐습니다. 이번 달 적립 · 계좌 만기 · 올해 한도 · 계획 다시 보기도 해당하는 때에만 같은 자리에 뜹니다."),
        Row(icon: "arrow.turn.down.right", title: "점검 완료 — 다음에 볼 것",
            detail: "비중이 어긋난 종목 · 이번 달 적립 · 챙길 것 · 그 달의 회고를 누르면 점검이 닫히고 그 화면이 바로 열립니다."),
        Row(icon: "plus.circle", title: "주간 점검 — 종목 추가",
            detail: "목록 맨 끝의 종목 추가에서 계좌를 고르면, 점검을 나가지 않고 새 종목을 넣습니다."),
    ]

    /// **해마다** (판 3 · 283번) — 화면에 보이는 이름 그대로 적는다.
    static let yearly: [Row] = [
        Row(icon: "flag.checkered", title: "한 해 결산 · 새해 계획",
            detail: "그해의 마지막 점검을 끝내면 현황판의 지금 할 일에 뜨고, 이듬해 1월 31일까지 있습니다. 한 해의 숫자 · 열두 달 · 우리가 한 일 · 새해에 다시 볼 것 · 올해의 한 줄을 옆으로 넘겨 봅니다."),
        Row(icon: "clock.arrow.circlepath", title: "돌아보기 — 결산 넘겨 보기",
            detail: "회고를 연간으로 두면 증감을 낼 수 있는 해마다 결산 넘겨 보기 줄이 있습니다. 지난 해의 결산도 여기서 다시 엽니다."),
        Row(icon: "calendar", title: "쓰기 시작한 해의 회고",
            detail: "기록을 시작한 달과 해는 첫 기록부터 증감을 냅니다. 전에는 앞선 기록이 없다며 증감을 내지 못했습니다."),
    ]

    /// **읽기 · 안전** (판 4 · 284번) — 화면에 보이는 이름 그대로 적는다.
    static let reading: [Row] = [
        Row(icon: "calendar.badge.clock", title: "계획보다 몇 달 앞",
            detail: "현황판과 점검 완료의 계획 대비 줄 끝에 약 4개월 앞처럼 계획선 위의 자리를 함께 적습니다. 차이가 한 달이 안 되거나 1% 안쪽이면 적지 않습니다."),
        Row(icon: "hand.tap", title: "만약에 — 한 번 눌러 보기",
            detail: "월 10만원 더 · 은퇴 2년 늦게 · 수익률 1%p 낮게 · 시장이 30% 빠지면. 누르면 그 손잡이만 옮기고, 다시 누르면 돌아옵니다."),
        Row(icon: "eye.slash", title: "금액 빼고 공유",
            detail: "점검 완료 · 회고 · 결산의 그림으로 공유 바로 아래에 있습니다. 금액 대신 비율 · 주수 · 계획 대비만 담습니다."),
        Row(icon: "arrow.counterclockwise.circle", title: "저절로 남긴 되돌리기 지점",
            detail: "주간 점검을 끝낼 때마다 그때의 기록 전부를 이 기기 안에 한 벌 남깁니다. 설정 탭의 내보내기에서 그 지점으로 되돌리거나 파일로 꺼냅니다."),
        Row(icon: "chart.line.uptrend.xyaxis", title: "계획선 — 고친 날부터 새 금액",
            detail: "계획 탭의 매월 적립을 고치면 계획선은 고친 날부터 새 금액으로 이어집니다. 지나온 구간은 그대로라, 적립을 올려도 지금까지의 계획 대비가 달라지지 않습니다."),
    ]

    /// 판 5 — 처음 쓰는 집의 세 걸음과, 캡처에서 바로 만드는 새 종목 (285번).
    static let starting: [Row] = [
        Row(icon: "plus.rectangle.on.rectangle", title: "캡처에서 새 종목 만들기",
            detail: "주간 점검의 캡처로 채우기에서 앱 종목과 짝이 없는 줄을 눌러 새 종목으로 만들기를 고르면, 그 계좌에 캡처의 이름과 금액으로 종목이 생깁니다. 자산군 · 상품 종류 · 나라는 이름으로 고릅니다."),
        Row(icon: "list.number", title: "시작하기 — 세 걸음",
            detail: "처음 쓰는 집의 현황판에 구성원 · 계좌와 종목 · 계획 세 걸음이 한 장으로 섭니다. 첫 점검을 끝내면 사라집니다 — 이미 기록이 있는 집에는 보이지 않습니다."),
    ]

    /// 판 6 — 계획은 그대로 두고 따라가는지를 본다 (2.1 · 290 ~ 292번). 화면에 보이는 이름 그대로 적는다.
    static let following: [Row] = [
        Row(icon: "arrow.left.arrow.right", title: "계획 — 실제 넣는 금액",
            detail: "계획 탭의 매월 적립 아래에 있습니다. 계획과 다르게 넣고 있을 때만 언제부터 얼마를 적습니다. 계획선은 움직이지 않고, 넣은 돈 · 자란 돈 어림만 그 금액으로 셉니다. 달마다 적지 않아도 됩니다."),
        Row(icon: "arrow.down.right.circle", title: "현황판 — 계획보다 덜 넣는 중",
            detail: "실제 넣는 금액을 계획보다 적게 적어 둔 동안 지금 할 일에 뜹니다. 여섯 달이 넘으면 실제 넣는 금액 화면이 다시 계획대로 넣을지 계획을 고칠지 한 번 묻습니다."),
        Row(icon: "calendar.badge.checkmark", title: "넣은 돈 — 그때의 금액으로",
            detail: "회고와 결산의 넣은 돈은 이제 그때그때의 매월 적립으로 셉니다. 매월 적립을 올려도 지난 회고의 넣은 돈 · 자란 돈은 움직이지 않습니다."),
        Row(icon: "pin", title: "계획을 고칠 때",
            detail: "계획 탭의 최초 계획 수립일은 옮기기 전에 한 번 묻습니다. 기대수익률처럼 지나온 계획선을 다시 그리는 고침은 돌아보기 탭의 변경 이력에 얼마에서 얼마로 남습니다."),
        Row(icon: "chart.xyaxis.line", title: "순자산 궤적 — 중간 해 · 달 눈금",
            detail: "현황판 순자산 궤적의 아래 축에 보기마다 중간 해가 보이고, 1년 보기에는 달이 보입니다. 크게 보기도 같습니다."),
        Row(icon: "diamond", title: "연간 막대 — 목돈은 표시로",
            detail: "돌아보기의 연간 회고와 결산의 열두 달에서 목돈 이벤트는 그 달 위의 ◆ 와 금액으로 적고 막대에는 넣지 않습니다. 목돈 든 달 하나가 나머지 달을 납작하게 만들지 않습니다."),
    ]

    /// 예전 자리 → 지금 자리. 화면에 보이는 이름 그대로 적는다.
    static let moves: [Move] = [
        Move(before: "시뮬레이션 탭", now: "계획 탭 맨 위의 만약에"),
        Move(before: "더보기의 회고", now: "돌아보기 탭의 첫 화면"),
        Move(before: "더보기의 자산 진단 · 지난 기록 · 변경 이력", now: "돌아보기 탭 맨 위 카드"),
        Move(before: "더보기의 한눈에", now: "돌아보기 탭 — 지난 기록 칸과 카드 아래 한 줄"),
        Move(before: "더보기의 운용 원칙 · 인생 이벤트 · 챙길 것", now: "계획 탭의 내가 정한 것"),
        Move(before: "더보기의 나머지", now: "설정 탭"),
    ]

    /// 지금 띄울 것인가. CI 스크린샷 · 미리보기 녹화(`-skipOnboarding`)는 시트에 막히면 안 되고,
    /// 시트 자체를 찍을 때만 `-showWhatsNew` 로 연다.
    static var shouldPresent: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-showWhatsNew") { return true }
        if arguments.contains("-skipOnboarding") { return false }
        return UserDefaults.standard.integer(forKey: seenKey) < edition
    }

    static func markSeen() {
        UserDefaults.standard.set(edition, forKey: seenKey)
    }

    /// **처음 깐 사람은 본 것으로 친다.** 앱이 뜰 때 환영 화면을 아직 안 지났으면 새로 깐 기기다.
    /// 다음에 `edition` 이 오르면 그때는 이 사람도 쓰던 사람이라 띄운다.
    static func skipForNewInstall() {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "onboarding.completed") {
            defaults.set(edition, forKey: seenKey)
        }
    }
}

/// 본문 — 시트와 `설정` 탭의 `새로워진 것` 줄이 같은 것을 그린다.
struct WhatsNewView: View {
    /// 탭이 바뀐 안내를 아직 못 본 기기인가 — 그러면 탭부터, 봤으면(그리고 `설정` 에서 다시 볼 때는) 새로 생긴 것부터.
    var tabsFirst = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if tabsFirst {
                    tabsBlock(isLead: true)
                    flowBlock(isLead: false)
                    yearlyBlock(isLead: false)
                    readingBlock(isLead: false)
                    startingBlock(isLead: false)
                    followingBlock(isLead: false)
                } else {
                    followingBlock(isLead: true)
                    startingBlock(isLead: false)
                    readingBlock(isLead: false)
                    yearlyBlock(isLead: false)
                    flowBlock(isLead: false)
                    tabsBlock(isLead: false)
                }

                Text("이 안내는 설정 탭 맨 아래 도움말 구역의 새로워진 것에서 다시 볼 수 있습니다.")
                    .font(.scaled(11.5))
                    .foregroundStyle(Color.faint)
                    .padding(.horizontal, 4)
            }
            .padding(16)
        }
        .background(Color.ground)
        .readableWidth()
        .navigationTitle("새로워진 것")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 판 6 — 계획은 닻이고, 앱은 따라가는지를 알려 준다.
    @ViewBuilder
    private func followingBlock(isLead: Bool) -> some View {
        heading("계획은 그대로, 따라가는지를 봅니다",
                "계획과 다르게 넣고 있어도 계획을 고치지 않고 실제를 따로 적습니다. 앱은 그 차이를 알려 주고, 오래 어긋났을 때만 계획을 묻습니다.",
                isLead: isLead)
        rows(WhatsNew.following)
    }

    /// 판 5 — 처음 넣는 길과 새로 산 종목을 넣는 길.
    @ViewBuilder
    private func startingBlock(isLead: Bool) -> some View {
        heading("처음도, 새로 산 종목도 쉽게",
                "새 종목을 자산 탭에 먼저 만들지 않아도 캡처에서 바로 들어오고, 처음 쓰는 집에는 무엇부터 넣을지 세 걸음이 보입니다.",
                isLead: isLead)
        rows(WhatsNew.starting)
    }

    /// 판 4 — 같은 숫자를 읽는 길과 돌아갈 자리.
    @ViewBuilder
    private func readingBlock(isLead: Bool) -> some View {
        heading("읽기 쉽게, 잃지 않게",
                "계획 대비를 달 수로도 읽고, 금액 없이도 보여 주고, 잘못 지워도 돌아갈 자리가 생겼습니다. 새로 적어 넣을 것은 없습니다.",
                isLead: isLead)
        rows(WhatsNew.reading)
    }

    /// 판 3 — 해마다 돌아오는 일.
    @ViewBuilder
    private func yearlyBlock(isLead: Bool) -> some View {
        heading("한 해를 넘겨 봅니다",
                "매주 점검 · 매달 적립에 이어, 해마다 돌아오는 결산이 생겼습니다. 숫자는 연간 회고와 같은 계산입니다.",
                isLead: isLead)
        rows(WhatsNew.yearly)
    }

    /// 판 2 — 할 일이 이어지는 자리 셋.
    @ViewBuilder
    private func flowBlock(isLead: Bool) -> some View {
        heading("할 일이 한 장에 모였습니다",
                "현황판에서 지금 할 일을 보고, 점검을 끝내면 다음에 볼 것으로 이어집니다. 새로 적어 넣을 것은 없습니다.",
                isLead: isLead)
        rows(WhatsNew.flow)
    }

    /// 판 1 — 탭과 옮겨진 자리.
    @ViewBuilder
    private func tabsBlock(isLead: Bool) -> some View {
        heading("탭이 새로 나뉘었습니다",
                "지금 · 가진 것 · 앞으로 · 지나온 것 · 앱 꾸리기 순서입니다. 기록과 계산은 그대로입니다.",
                isLead: isLead)
        rows(WhatsNew.tabs)

        Text("옮겨진 자리")
            .font(.scaled(15, weight: .bold))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 4)
            .padding(.top, 10)

        card {
            ForEach(Array(WhatsNew.moves.enumerated()), id: \.element.id) { index, move in
                if index > 0 { rule }
                VStack(alignment: .leading, spacing: 4) {
                    Text(move.before)
                        .font(.scaled(12))
                        .foregroundStyle(Color.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.scaled(11, weight: .semibold))
                            .foregroundStyle(Color.brand)
                        Text(move.now)
                            .font(.scaled(14, weight: .medium))
                            .foregroundStyle(Color.ink)
                    }
                }
                .padding(.vertical, 11)
            }
        }
    }

    /// 맨 위 묶음은 큰 제목, 아래 묶음은 작은 제목.
    private func heading(_ title: String, _ detail: String, isLead: Bool) -> some View {
        VStack(alignment: .leading, spacing: isLead ? 6 : 4) {
            Text(title)
                .font(.scaled(isLead ? 22 : 15, weight: .bold))
                .foregroundStyle(Color.ink)
            Text(detail)
                .font(.scaled(isLead ? 13 : 12.5))
                .foregroundStyle(Color.muted)
                .lineSpacing(3)
        }
        .padding(.horizontal, 4)
        .padding(.top, isLead ? 4 : 10)
    }

    /// 아이콘 · 제목 · 설명 줄을 카드 한 장에.
    private func rows(_ items: [WhatsNew.Row]) -> some View {
        card {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, row in
                if index > 0 { rule }
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: row.icon)
                        .font(.scaled(15, weight: .medium))
                        .foregroundStyle(Color.brand)
                        .frame(width: Font.scaledLength(24))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.title)
                            .font(.scaled(14.5, weight: .semibold))
                            .foregroundStyle(Color.ink)
                        Text(row.detail)
                            .font(.scaled(12.5))
                            .foregroundStyle(Color.muted)
                            .lineSpacing(3)
                    }
                }
                .padding(.vertical, 12)
            }
        }
    }

    private var rule: some View {
        Rectangle().fill(Color.rule).frame(height: 1)
    }

    /// 둥근 카드 한 장 — 줄은 안에서 세로로 쌓는다.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, Card.inset)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: Card.radius, style: .continuous))
    }
}

/// 업데이트한 뒤 첫 실행에 뜨는 시트. 아래 단추 하나로 닫는다 — 쓸어내려도 닫힌다.
struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// 뜨는 순간 한 번 정한다 — 닫을 때 본 것으로 적히므로(`RootView`) 그 전의 값을 읽는다.
    @State private var tabsFirst = UserDefaults.standard.integer(forKey: WhatsNew.seenKey) < WhatsNew.tabsEdition

    var body: some View {
        NavigationStack {
            WhatsNewView(tabsFirst: tabsFirst)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Button("확인") { dismiss() }
                        .buttonStyle(PrimaryCapsule(fullWidth: true))
                        .padding(.horizontal, Card.margin)
                        .padding(.top, 8)
                        .padding(.bottom, 10)
                        .background(Color.ground)
                }
        }
        // 탭 바깥에 달리는 시트라 색을 물려받지 못한다 — 직접 준다.
        .tint(Color.brand)
    }
}
