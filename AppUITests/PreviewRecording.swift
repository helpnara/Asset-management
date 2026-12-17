import UIKit
import XCTest

/// **App Store 미리 보기 녹화** (Tools/preview, 2026-10-12).
///
/// 애플 규정(2.3.4)상 미리 보기는 **앱 화면을 녹화한 것만** 쓸 수 있다. 그래서 체험 자료(가상의 가족)로
/// 앱을 띄워 실제로 눌러 가며 장면 다섯을 만든다. CI(`preview.yml`)가 그동안 시뮬레이터를 녹화하고,
/// 여기서 찍는 `PREVIEW-MARK` 표시(장면 이름 · 시작/끝 · 시각)로 녹화를 잘라 붙인다.
///
/// 앱 동작을 시험하는 테스트가 아니다 — 앱 CI 스킴(`SlowRich`)에는 안 들어가고 `SlowRichPreview` 스킴에만 있다.
@MainActor
final class PreviewRecording: XCTestCase {

    private func mark(_ scene: String, _ edge: String) {
        let line = "PREVIEW-MARK \(scene) \(edge) \(String(format: "%.3f", Date().timeIntervalSince1970))"
        print(line)
        NSLog("%@", line)
    }

    private func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

    /// 앱이 **앞으로 나온 뒤에** 돌려준다. 첫 녹화에서 점검 완료 장면에 홈 화면이 찍혔다 —
    /// 앱이 뜨기 전에 표시를 찍었다.
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-seedSampleData"] + arguments
        app.launch()
        if !app.wait(for: .runningForeground, timeout: 8) { app.activate() }
        _ = app.wait(for: .runningForeground, timeout: 5)
        return app
    }

    /// 사람 손처럼 천천히 끈다. `velocity` 는 초당 포인트.
    private func drag(_ app: XCUIApplication, from: CGVector, to: CGVector, velocity: CGFloat = 260) {
        let start = app.coordinate(withNormalizedOffset: from)
        let end = app.coordinate(withNormalizedOffset: to)
        start.press(forDuration: 0.05, thenDragTo: end,
                    withVelocity: XCUIGestureVelocity(rawValue: velocity), thenHoldForDuration: 0.25)
    }

    /// **한 글자씩 친다** (12-17 세 번째 녹화부터). 한 번에 치니 CI 시뮬레이터에서 글자 하나가 빠져
    /// `48,650,000` 이 `4,865,000` 으로 찍혔다(12-17 녹화 둘 다) — 금액 칸이 글자마다 쉼표를 다시 넣는데
    /// 기계가 그보다 빨리 쳤다. 한 글자마다 앱이 쉴 때까지 기다리면 빠지지 않는다. 치는 동안은 길고
    /// 반쪽 숫자에 "30%↑" 표시가 번쩍이므로, 편집에서 **치기 전** 과 **다 친 뒤** 두 토막만 쓴다.
    private func type(_ app: XCUIApplication, _ text: String) {
        for character in text { app.typeText(String(character)) }
    }

    func testRecordPreview() throws {
        continueAfterFailure = true

        // 1. 주간 점검 — 종목 평가액을 적으면 지난주 대비 증감이 바로 (첫 칸에 저절로 커서가 간다)
        // 사람처럼 현황판의 `지금 입력` 을 눌러 연다. `-startReview` 로 바로 열면 아이패드에서 점검 창이
        // 열렸다 닫혔다를 되풀이해 칸을 누를 수 없었다 (아이패드 세 번째 녹화).
        var app = launch(["-startTab", "dashboard"])
        pause(1.5)
        let open = app.buttons.matching(NSPredicate(format: "label IN %@", ["지금 입력", "다시 열기"])).firstMatch
        if open.waitForExistence(timeout: 5) { open.tap() }
        pause(1.5)
        mark("review", "start")
        pause(0.8)
        if UIDevice.current.userInterfaceIdiom == .pad {
            // **아이패드는 치지 않고 보여만 준다.** 칸을 누르자 점검 창이 15초쯤 뒤 저절로 닫혀(아이패드 네 번째
            // 녹화) 뒤 장면을 하나도 못 찍었다. 첫 칸에는 이미 커서가 가 있다.
            pause(4.0)
        } else {
            type(app, "48650000")
            mark("review", "typed")
            pause(2.2)
            // 둘째 칸은 치지 않는다 — CI 에서는 치는 데 몇 초가 걸려, 장면 끝에 반쪽 숫자와
            // "30% 넘게" 표시가 남았다 (12-17 녹화). 다음 칸으로 넘어가는 것까지만 보여 준다.
            let next = app.buttons["다음"]
            if next.waitForExistence(timeout: 2) { next.tap() }
            pause(1.6)
        }
        mark("review", "end")
        app.terminate()

        // 2. 점검 완료 — 연속 기록 · 축하
        app = launch(["-startTab", "dashboard", "-showReviewComplete"])
        pause(1.5)
        mark("complete", "start")
        pause(4.5)
        mark("complete", "end")
        app.terminate()

        // 3. 현황판 — 궤적과 로드맵이 보이게 천천히 내린다.
        // 2.0 의 기본 순서는 `지금 할 일` 이 위라 궤적이 두 화면 아래다. 스토어 스크린샷 1번과 같은 카드 순서
        // (`설정` 의 현황판 카드 순서로 사용자가 바꿀 수 있는 값)로 연다 — 자막이 말하는 궤적이 첫 화면에 온다.
        app = launch(["-startTab", "dashboard", "-dashboard.cardOrder",
                      "trajectory,hero,roadmap,attribution,weekly,diary,monthly,lifeEvents,diagnostics,members,totals"])
        pause(2.0)
        mark("dashboard", "start")
        pause(1.2)
        drag(app, from: CGVector(dx: 0.5, dy: 0.78), to: CGVector(dx: 0.5, dy: 0.38))
        pause(1.2)
        drag(app, from: CGVector(dx: 0.5, dy: 0.78), to: CGVector(dx: 0.5, dy: 0.42))
        pause(1.5)
        mark("dashboard", "end")
        app.terminate()

        // 4. 만약에(계획 탭 · 예전의 시뮬레이션) — `한 번 눌러 보기` 를 누르면 맨 위 숫자와 그래프가 따라온다.
        // 예전에는 월 적립 손잡이를 끌었다. 2.0 에서 `한 번 눌러 보기` 카드가 손잡이 위에 들어와 손잡이가
        // 화면 아래로 내려갔고, 손잡이까지 내리면 맨 위의 은퇴 때 금액이 화면 밖으로 나갔다 (12-17 녹화).
        app = launch(["-startTab", "whatif"])
        pause(2.5)
        mark("simulation", "start")
        pause(1.2)
        for title in ["월 10만원 더", "은퇴 2년 늦게", "시장이 30% 빠지면"] {
            let chip = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            if chip.waitForExistence(timeout: 3) { chip.tap() }
            mark("simulation", "tapped")
            pause(2.4)
        }
        // CI 에서는 마지막 결과가 2 ~ 3초 늦게 그려졌다 (12-17 녹화: 끝나기 1초 전에 숫자가 바뀜).
        pause(4.0)
        mark("simulation", "end")
        app.terminate()

        // 5. 자산 진단 — 원칙들이 한 화면에
        app = launch(["-startTab", "lookback", "-startDiagnostics"])
        pause(2.0)
        mark("diagnostics", "start")
        pause(1.5)
        drag(app, from: CGVector(dx: 0.5, dy: 0.78), to: CGVector(dx: 0.5, dy: 0.4))
        pause(2.0)
        mark("diagnostics", "end")
        app.terminate()
    }
}
