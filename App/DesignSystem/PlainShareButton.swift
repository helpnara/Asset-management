import SwiftUI

/// **금액 빼고 공유** (284번 · K13) — `그림으로 공유` 바로 아래의 옅은 단추.
///
/// 그림은 공유하려고 만드는 것이라 금액이 그대로 나간다(가리기와 상관없이). 가족 단톡에는 그게 맞지만
/// 친구 · 모임에 보여 줄 때는 금액을 말하기 어렵다 — 그때 누르는 단추다. 금액 대신 비율 · 주수 ·
/// 계획선 위의 자리(`약 4개월 앞`)만 담는다.
///
/// 주간 점검 완료 · 회고 · 결산 마지막 장이 같은 단추와 같은 설명을 쓴다. 고르는 창을 띄우지 않고
/// 단추를 둘로 둔 것은, 매주 누르는 `그림으로 공유` 가 한 번에 되던 것을 두 번으로 늘리지 않으려는 것이다.
struct PlainShareButton: View {
    /// 단추 아래 설명 — 세 화면이 같은 말을 쓴다.
    static let footnote = "그림으로 공유에는 금액이 그대로 나옵니다 — 가리기가 켜져 있어도요. 금액 빼고 공유에는 금액 대신 비율 · 주수 · 계획 대비만 담깁니다."

    /// CI 가 금액을 뺀 그림을 화면에서 찍을 때 (`-previewPlainShare`). 공유 창은 시뮬레이터 그림으로 남길 수 없어,
    /// 같은 그림을 화면 맨 위에 한 번 그린다.
    static var showsPreview: Bool {
        ProcessInfo.processInfo.arguments.contains("-previewPlainShare")
    }

    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("금액 빼고 공유", systemImage: "eye.slash")
                .font(.scaled(12.5, weight: .medium))
                .foregroundStyle(Color.brand)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
