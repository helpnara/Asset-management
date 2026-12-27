import SwiftUI

/// **탭 첫 화면의 머리 — 다섯 탭이 같은 한 벌을 쓴다** (docs/08-feedback.md 294번).
///
/// 2026-12-27 사용자: *"같은 앱이라는 느낌보다는 따로 만들어진 느낌이 들어. 화면별로 상단 구성이 동일하게 맞춰야 …
/// 특히 계획은 화면 제목도 없어서 … 화면 제목, 설명 등 높낮이를 맞추면"*.
///
/// 예전에는 현황판만 손수 그린 큰 제목이었고, 자산 · 돌아보기 · 설정은 가운데 작은 제목, 계획은 제목이 없었다.
/// 이제 모두 **윗줄(한 줄 설명) + 왼쪽 큰 제목 + 오른쪽 단추** 다. 글씨와 여백은 현황판의 머리(`DashboardView.header`)와
/// 같다 — 12pt 브랜드 색 · 24pt 굵게 · 가장자리 20 · 위 12 · 아래 4. 한쪽을 고치면 다른 쪽도 고친다.
struct TabHeader<Trailing: View>: View {
    /// 제목 위 한 줄 — 그 탭을 한 줄로 말해 주는 값. 이미 화면 어딘가에 있는 것만 쓴다.
    let eyebrow: String
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow)
                    .font(.scaled(12, weight: .semibold))
                    .foregroundStyle(Color.brand)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(title)
                    .font(.scaled(24, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 8)
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
    }
}

extension View {
    /// 탭 첫 화면에 머리를 얹는다. 시스템 제목 줄은 감추고 그 자리에 머리가 선다 — 안쪽으로 들어간 화면의 제목 줄은
    /// 그대로다. `below` 는 머리 바로 아래에 늘 붙어 있어야 하는 것(자산의 찾기 칸 · 계획의 `계획 | 만약에`).
    ///
    /// 머리는 본문 위에 붙어 있다 — 본문이 그 밑으로 지나가므로 바탕을 칠해 가린다. 넓은 화면에서는 본문과 같은
    /// 폭(`readableWidth` 의 700)으로 가운데에 둔다.
    func tabHeader<Trailing: View, Below: View>(
        eyebrow: String, title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder below: () -> Below
    ) -> some View {
        let actions = trailing()
        let extra = below()
        return self
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    TabHeader(eyebrow: eyebrow, title: title) { actions }
                    extra
                }
                .padding(.bottom, 6)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
                .background(Color.ground)
            }
            .toolbar(.hidden, for: .navigationBar)
    }

    /// 단추도, 아래에 붙는 것도 없는 머리.
    func tabHeader(eyebrow: String, title: String) -> some View {
        tabHeader(eyebrow: eyebrow, title: title, trailing: { EmptyView() }, below: { EmptyView() })
    }
}

/// **구역 이름** — `Form` 의 구역 머리를 현황판의 머리글과 같은 글씨로 (294번).
///
/// 현황판 · 돌아보기는 바탕 위에 15pt 굵은 잉크색 머리글을 손수 그렸고, 계획 · 설정은 `Form` 이 주는 회색 큰 글씨였다.
/// 탭 첫 화면의 구역 이름은 이것으로 쓴다. 안쪽 화면의 `Form` 은 시스템 모양 그대로 둔다.
struct FormHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.scaled(15, weight: .bold))
            .foregroundStyle(Color.ink)
            .textCase(nil)
            // 카드(가장자리 16)보다 4 안쪽 — 큰 제목과 현황판의 머리글이 서는 자리(가장자리 20)와 같다.
            .listRowInsets(EdgeInsets(top: 12, leading: 4, bottom: 8, trailing: 0))
    }
}

/// **탭 첫 화면의 목록 · 폼이 서는 자리** (294번) — 카드가 현황판 · 돌아보기의 카드와 같은 데서 시작하게 한다.
///
/// 아이폰은 시스템이 주는 가장자리가 이미 16 이라 건드리지 않는다. 넓은 화면에서는 `readableWidth` 로 묶은 폭 안에서
/// 시스템 가장자리가 8 남짓으로 줄어, 카드가 머리의 제목보다 12 나 왼쪽으로 나가 있었다 — 거기서만 16 을 준다.
/// `top` 은 첫 구역에 이름이 없는 목록(자산)의 위쪽 빈 틈을 줄일 때만 준다.
struct TabListMargins: ViewModifier {
    var top: CGFloat?
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, sizeClass == .regular ? Card.margin : nil, for: .scrollContent)
            .contentMargins(.top, top, for: .scrollContent)
    }
}

extension View {
    func tabListMargins(top: CGFloat? = nil) -> some View {
        modifier(TabListMargins(top: top))
    }
}

/// **찾기 칸** — 머리 아래에 붙는 한 줄 (294번). 시스템 찾기 칸(`.searchable`)은 제목 줄에 달려 있어,
/// 제목 줄을 감추면 함께 사라진다.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.muted)
            TextField(prompt, text: $text)
                .focused($isFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { isFocused = false }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.faint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("찾는 말 지우기")
            }
        }
        .font(.scaled(15))
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
