// **이 파일은 이제 손으로 고친다.** 예전에는 생성물이었다.
//
// 4차 1b-2 로 `@Model` 이 사라지면서 원본이 `App/SlowRich.xcdatamodeld` 가
// 됐다. 그런데 모델 파일에는 주석 칸이 없다 — 아래 `///` 들은 "왜 이 칸이
// 있나" 를 적어 둔 이 저장소의 자산인데, 모델에서 다시 뽑으면 **전부
// 날아간다.** 그래서 `generate-managed-classes.py` 는 더 돌리지 않는다
// (돌리면 스스로 막는다).
//
// 칸을 더할 때는 **셋을 함께** 고친다:
//   App/SlowRich.xcdatamodeld · 이 파일 · Tools/cloudkit/slowrich.ckdb
// CI 가 서로 대조하므로 하나만 고치면 빌드가 막힌다.

import CoreData
import Foundation


extension Holding {

    @nonobjc class func fetchRequest() -> NSFetchRequest<Holding> {
        NSFetchRequest<Holding>(entityName: "Holding")
    }

    @NSManaged var id: UUID

    @NSManaged var name: String

    /// **증권사 캡처에 나오는 이 종목의 이름** (222번, 모델 3판). 앱 이름(`name`)과 증권사 이름이 다를 때만 적는다 —
    /// 처음 한 번 사람이 짝을 지으면 기억하고, 다음 캡처부터는 이 이름으로 먼저 맞춘다. 빈 값 = `name` 으로만 맞춘다.
    @NSManaged var captureName: String

    @NSManaged var assetClassRaw: String

    @NSManaged var instrumentTypeRaw: String

    @NSManaged var listingCountryCode: String
    /// **투자 국가** (273번, 모델 6판). 빈 값 = 상장 국가와 같다 — 옛 자료 · 옛 판 앱은 이 칸을 모르고, 숫자가 안 바뀐다.
    /// 지역 비중 · 국가 배분 진단이 읽는다(`investmentCountry`). 상장 국가는 PFIC · 세금 몫으로 남는다.
    @NSManaged var investmentCountryCode: String

    @NSManaged var statusRaw: String

    @NSManaged var cadenceRaw: String

    /// 사용자가 매주 직접 적어 넣는 평가액. 이 앱의 진실의 원천이다 (ADR-0005).
    @NSManaged var valueMinor: Int

    /// 직전 점검에서 적은 값. 증감 표시에만 쓴다.
    @NSManaged var lastEnteredValueMinor: Int

    @NSManaged var lastEnteredAt: Date?

    @NSManaged var note: String

    /// **이 종목이 속한 계좌 안에서**의 목표 비중 (basis point).
    ///
    /// 분모가 계좌인 이유는 계좌마다 투자 목적과 규모가 다르기 때문이다.
    /// 한 계좌 안 종목들의 목표는 **합이 100%** 가 되어야 한다
    /// (docs/08-feedback.md 15번).
    ///
    /// nil 이면 아직 안 정한 것이고, 그건 조용히 넘어갈 일이 아니라 알림거리다.
    /// `Int?` 는 `@NSManaged` 가 직접 못 든다. 저장은 `NSNumber?` 로 하고
    /// KVC 이름만 `targetWeightBP` 로 붙여 준다 — 모델의 칸 이름이 그것이기 때문이다.
    @NSManaged @objc(targetWeightBP) var targetWeightBPNumber: NSNumber?

    /// 쓰는 쪽은 예전 그대로 `Int?` 를 본다.
    var targetWeightBP: Int? {
        get { targetWeightBPNumber?.intValue }
        set { targetWeightBPNumber = newValue.map(NSNumber.init(value:)) }
    }

    /// **혼합형 펀드 · TDF 의 주식 비중** (258번, 모델 5판, basis point). 0 = 나누지 않음.
    /// 자산군이 주식 · 채권일 때만 쓴다 — 이 비율만큼 주식, 나머지를 채권으로 센다(`MixedFund`).
    /// 옛 판 앱은 이 칸을 모르고 종목 하나를 자산군 하나로 그대로 센다(자료는 그대로).
    @NSManaged var equityShareBP: Int

    @NSManaged var sortIndex: Int

    @NSManaged var createdAt: Date

    /// 계좌 UUID. `Account.ownerID` 와 같은 이유로 관계와 함께 들고 다닌다.
    @NSManaged var accountID: UUID?

    @NSManaged var account: Account?
    /// 공유의 뿌리 (docs/09-family-sharing.md 2단계). `CKShare` 는 **관계로
    /// 이어진 것**만 공유 존으로 옮기므로, 이 한 줄이 없으면 나중에 만든 것이
    /// 상대 화면에 조용히 안 보인다. 옵셔널인 것은 CloudKit 제약이다.
    @NSManaged var household: Household?

    /// 이 종목을 왜 샀고 생각이 어떻게 바뀌었나 (186번). 최신이 위로 읽힌다.
    /// 종목을 지우면 함께 지운다 (`Cascade`) — **판 종목은 지우지 말고
    /// `정리 완료` 로 둔다.** 그러면 이유가 그대로 남는다.
    @NSManaged var notes: NSSet?

}
