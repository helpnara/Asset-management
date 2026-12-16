import SwiftUI

/// **새로워진 것** (docs/08-feedback.md 281번 · docs/17 K19).
///
/// 2.0 에서 탭이 바뀌었다. 매주 쓰던 사람이 업데이트한 날 "회고가 어디 갔지" 가 되면 안 되므로,
/// **업데이트한 뒤 첫 실행에 한 번** 옮겨진 자리를 보여 준다. 그 뒤에는 `설정` 탭 맨 아래 `도움말` 구역의 `새로워진 것` 줄에서
/// 다시 본다. 처음 깐 사람에게는 띄우지 않는다 — 옛 자리를 모르는 사람에게 "옮겼습니다" 는 소음이다.
///
/// 내용은 **이 판에 실제로 들어 있는 것만** 적는다. 다음 묶음이 들어오면 줄을 더하고 `edition` 을 올린다.
enum WhatsNew {
    /// 알릴 내용의 판 번호. 기기에 적힌 값보다 크면 한 번 띄운다.
    static let edition = 1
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
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("탭이 새로 나뉘었습니다")
                        .font(.scaled(22, weight: .bold))
                        .foregroundStyle(Color.ink)
                    Text("지금 · 가진 것 · 앞으로 · 지나온 것 · 앱 꾸리기 순서입니다. 기록과 계산은 그대로입니다.")
                        .font(.scaled(13))
                        .foregroundStyle(Color.muted)
                        .lineSpacing(3)
                }
                .padding(.horizontal, 4)
                .padding(.top, 4)

                card {
                    ForEach(Array(WhatsNew.tabs.enumerated()), id: \.element.id) { index, row in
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

    var body: some View {
        NavigationStack {
            WhatsNewView()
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
