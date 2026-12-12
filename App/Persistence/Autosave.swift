import CoreData
import Foundation
import SwiftUI

/// **Core Data 는 스스로 저장하지 않는다.**
///
/// SwiftData 의 `ModelContext` 는 자동 저장이었다. 4차 1b-2 에서 갈아타면서
/// 그것이 사라졌는데 **아무것도 티가 나지 않았다** — 화면은 메모리에 있는
/// 값을 그대로 보여 주기 때문이다. 앱을 켜 둔 채로는 전부 정상으로 보이고,
/// 앱이 내려간 뒤에야 적은 것이 사라져 있다.
///
/// 심판 셋이 나란히 못 잡았다:
///
///  · CI 스크린샷 — 인메모리 저장소라 애초에 저장할 일이 없다
///  · 컴파일러 — 저장을 안 부르는 것은 오류가 아니다
///  · 1c 기기 확인 — 앱을 켠 채 한 바퀴 돌아서 전부 정상으로 보였다
///
/// 갈아탈 때 **"없어진 것"은 스크린샷에 안 나온다**는 것을 여기서 배웠다.
///
/// ## 언제 저장하나
///
/// 바뀔 때마다 바로 저장하면 한 글자 칠 때마다 디스크와 iCloud 로 간다.
/// 그래서 **잠깐 모았다가** 한 번에 쓴다. 그리고 앱이 내려갈 때는 모아 둔
/// 것이 남아 있으면 안 되므로 **그 자리에서 바로** 쓴다.
@MainActor
@Observable
final class Autosave {

    static let shared = Autosave()

    /// 마지막 저장이 실패했다면 그 이유. 더보기 → 동기화에 그대로 보여 주고,
    /// 위쪽 띠에 "저장하지 못했습니다" 를 띄운다 (192번 A).
    ///
    /// "저장되고 있다고 생각했는데 아니었다"가 이 앱에서 제일 위험한 상태라,
    /// 조용히 삼키지 않는다.
    private(set) var lastFailure: String?
    /// 마지막으로 기기에 쓴 시각. "고쳤는데 안 올라간다" 를 풀 때 첫 질문이
    /// "기기에는 썼나" 라서 내놓는다 (165번).
    private(set) var lastSaveAt: Date?

    private var context: NSManagedObjectContext?
    private var pending: Task<Void, Never>?
    private var observer: NSObjectProtocol?

    private init() {}

    /// 앱이 뜰 때 한 번 건다.
    func start(_ context: NSManagedObjectContext) {
        guard observer == nil else { return }
        self.context = context
        observer = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextObjectsDidChange,
            object: context,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSave() }
        }
    }

    /// 앱이 내려가기 직전 · 잠글 때. 모아 둔 것을 그 자리에서 쓴다.
    func flush() {
        pending?.cancel()
        pending = nil
        saveNow()
    }

    /// **알림 안에서 바로 저장하지 않는다.** 저장은 다시 변경 알림을 부르고,
    /// 그 안에서 또 저장하면 재진입한다. 한 박자 뒤로 미루면서 겸사겸사
    /// 연속된 변경을 하나로 모은다.
    private func scheduleSave() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func saveNow() {
        guard let context else { return }

        // 새로 만든 것을 가구에 매다는 자리다 (docs/09-family-sharing.md 2단계).
        // 저장 직전이어야 한다 — 그래야 한 곳도 안 샌다.
        Household.attachNew(in: context)

        save(context)
    }

    /// **바로 저장하는 자리도 이 문을 지난다** (192번 A).
    ///
    /// 종목 삭제 · 순서 바꾸기 · 백업 되돌리기처럼 400ms 를 기다리지 않고 그
    /// 자리에서 쓰는 곳이 열한 곳 있었다. 전부 `try? context.save()` 라서 실패해도
    /// `lastFailure` 에 안 남았고, 한 번 막히면 그 뒤로 고친 것이 앱을 껐다 켜면
    /// 사라지는데 사용자는 몰랐다. 이제 실패는 여기 한 곳에 적히고, `RootView`
    /// 의 위쪽 띠가 풀릴 때까지 보여 준다.
    ///
    /// **매달기(`Household.attachNew`)도 여기서 한다** (263번 A2). 예전에는 "필요한 자리가 직접 부른다" 고
    /// 두었는데, 새 객체를 만들고 400ms 자동 저장을 기다리는 사이에 순서 바꾸기 같은 바로 저장이 끼면 그 객체가
    /// 가구 없이 개인 저장소에 굳었다 — 저장된 뒤에는 `insertedObjects` 에 없어 다시 못 잡고, 참가자 기기에서는
    /// 고칠 길이 없다. 새로 만든 것이 없으면 `attachNew` 는 아무것도 안 하므로 다른 저장의 뜻은 그대로다.
    @discardableResult
    func save(_ context: NSManagedObjectContext) -> Bool {
        guard context.hasChanges else { return true }
        Household.attachNew(in: context)
        do {
            try context.save()
            lastFailure = nil
            lastSaveAt = .now
            return true
        } catch {
            recordFailure(error)
            return false
        }
    }

    /// 뒤쪽 문맥(공유 정리 등)에서 난 저장 실패도 같은 자리에 적는다.
    func recordFailure(_ error: Error) {
        let ns = error as NSError
        lastFailure = "\(ns.domain) \(ns.code) "
            + (ns.localizedFailureReason ?? ns.localizedDescription)
            + Self.fields(of: ns)
    }

    /// **어느 칸에서 막혔나** (docs/18 5-5). 검사 실패(1560 · 1570 …)는 엔티티와 칸을
    /// `userInfo` 에 들고 오는데, 사유 글에는 안 나와 "저장하지 못했습니다" 만 보였다.
    /// `Holding.name` 꼴로 셋까지 붙인다. 값은 붙이지 않는다 — 금액이 섞인다.
    static func fields(of error: NSError) -> String {
        var found: [String] = []
        func collect(_ error: NSError) {
            guard let key = error.userInfo[NSValidationKeyErrorKey] as? String else { return }
            let entity = (error.userInfo[NSValidationObjectErrorKey] as? NSManagedObject)?.entity.name ?? "?"
            let field = "\(entity).\(key)"
            if !found.contains(field) { found.append(field) }
        }
        collect(error)
        for detail in error.userInfo[NSDetailedErrorsKey] as? [NSError] ?? [] { collect(detail) }
        guard !found.isEmpty else { return "" }
        let shown = found.prefix(3).joined(separator: " · ")
        return " (칸: \(shown)\(found.count > 3 ? " 외 \(found.count - 3)" : ""))"
    }
}
