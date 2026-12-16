import Core
import SwiftUI

/// **시작하기 — 세 걸음** (285번 · K20).
///
/// 환영 화면을 지나면 빈 현황판에 `구성원 추가하기` 단추 하나가 있었고, 구성원을 넣은 뒤로는 계좌 · 종목 · 계획을
/// 어디서 넣는지 화면이 말해 주지 않았다. 세 걸음을 한 장에 세운다 — 끝난 줄은 체크로 바뀌고 무엇을 넣었는지
/// 적힌다. 줄을 누르면 그것을 넣는 자리로 간다. **새 입력 칸은 없다** — 넣는 자리는 그대로 자산 탭과 계획 탭이다.
///
/// 언제 보이나: 끝낸 점검도 지난 기록도 없을 때만(`StartSteps`). 첫 점검을 끝내면 사라지고 다시 오지 않는다 —
/// 쓰던 집에는 한 번도 안 뜬다.
struct StartCard: View {
    let state: StartSteps.State
    /// 끝난 걸음의 둘째 줄 — `아빠 외 1명` · `계좌 2개 · 종목 5개` · `매월 적립 100만 · 월 생활비 300만`.
    let memberText: String
    let holdingText: String
    let planText: String
    /// 이 기기에서 점검을 적을 수 있나 — 마지막 줄의 단추.
    let canReview: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("시작하기")
                    .font(.scaled(15, weight: .bold))
                    .foregroundStyle(Color.ink)
                Spacer()
                Text(state.progress)
                    .font(.figure(11.5))
                    .foregroundStyle(Color.muted)
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 10)

            VStack(spacing: 0) {
                row(.member, number: 1, title: "구성원",
                    todo: "사람마다 나눠 관리합니다. 혼자여도 한 명이면 됩니다.", done: memberText) {
                    if !state.done.contains(.member) { AppRoute.shared.wantsNewMember = true }
                    AppRoute.shared.selectedTab = RootView.Tab.assets
                }
                rule
                row(.holding, number: 2, title: "계좌 · 종목",
                    todo: "자산 탭에서 구성원 줄을 펼쳐 계좌 추가, 계좌를 펼쳐 종목 추가. 한 종목만 넣어도 합계가 그려집니다.",
                    done: holdingText) {
                    AppRoute.shared.selectedTab = RootView.Tab.assets
                }
                rule
                row(.plan, number: 3, title: "계획",
                    todo: "계획 탭에서 매월 적립과 은퇴 후 월 생활비를 적으면 목표와 계획선이 그려집니다.", done: planText) {
                    AppRoute.shared.planMode = .plan
                    AppRoute.shared.selectedTab = RootView.Tab.plan
                }
                if state.isReady {
                    rule
                    ready
                }
            }
            .cardSurface()
        }
    }

    private func row(_ step: StartSteps.Step, number: Int, title: String, todo: String, done: String,
                     action: @escaping () -> Void) -> some View {
        let isDone = state.done.contains(step)
        let isNext = state.next == step
        return Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                marker(number: number, isDone: isDone, isNext: isNext)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.scaled(14, weight: .semibold))
                        .foregroundStyle(isDone ? Color.muted : Color.ink)
                    Text(isDone ? done : todo)
                        .font(.scaled(11.5))
                        .foregroundStyle(Color.muted)
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.scaled(11, weight: .semibold))
                    .foregroundStyle(Color.faint)
                    .padding(.top, 4)
            }
            .padding(.horizontal, Card.inset)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(number)단계 \(title)" + (isDone ? ", 끝" : isNext ? ", 다음에 할 것" : ""))
    }

    /// 끝났으면 체크, 다음 걸음이면 채운 동그라미, 아직이면 빈 동그라미 — 색은 다음 걸음에만 쓴다.
    private func marker(number: Int, isDone: Bool, isNext: Bool) -> some View {
        let side = Font.scaledLength(24)
        return ZStack {
            if isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.scaled(20))
                    .foregroundStyle(Color.brand)
            } else {
                Circle()
                    .fill(isNext ? Color.brand : Color.clear)
                    .overlay(Circle().stroke(isNext ? Color.brand : Color.faint, lineWidth: 1.5))
                    .frame(width: side - 3, height: side - 3)
                Text(verbatim: "\(number)")
                    .font(.figure(12, weight: .semibold))
                    .foregroundStyle(isNext ? Color.onBrand : Color.muted)
            }
        }
        .frame(width: side, height: side)
    }

    private var rule: some View {
        Rectangle().fill(Color.rule).frame(height: 1)
            .padding(.leading, Card.inset + Font.scaledLength(24) + 12)
    }

    /// 셋 다 끝났다 — 남은 것은 첫 점검 하나.
    private var ready: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("준비가 끝났습니다. 첫 점검을 남기면 궤적이 시작되고 이 카드는 사라집니다.")
                .font(.scaled(12))
                .foregroundStyle(Color.bodyText)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if canReview {
                Button("첫 점검 남기기") { AppRoute.shared.showReview = true }
                    .buttonStyle(PrimaryCapsule(fullWidth: true))
            }
        }
        .padding(.horizontal, Card.inset)
        .padding(.vertical, 14)
    }
}
