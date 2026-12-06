import Core
import CoreData
import SwiftUI

/// `가족 자산 배분` 으로 밀어 넣는 표 (docs/24). `navigationDestination(isPresented:)` 는 iOS 27 SDK 빌드에서
/// 밀어 넣지 못했다(CI 341 — 갈고리가 목록에 머묾). 폰에서 도는 것이 확인된 `navigationDestination(item:)` 으로 연다.
struct FamilyAllocationRoute: Hashable, Identifiable {
    var id: Int { 0 }
}

/// 가족 전체 자산을 세 가지로 갈라 본다 (docs/08-feedback.md 15번).
///
/// 1. **구성원** — 각자의 자산이 가족 안에서 몇 %인가. 목표는 없다
/// 2. **지역** — 미국과 한국의 비중. 목표를 적을 수 있다
/// 3. **자산군** — 주식 · 채권 · 금 · 예적금 …. 목표를 적을 수 있다. 투자자산 기준이고(257번)
///    부동산 · 전월세보증금 · 받을 돈은 막대 밖 한 줄로 적는다
///
/// 2와 3은 **계좌 구조를 가로지르는 질문**이다. 계좌 안 종목 목표를 아무리 잘
/// 세워도 "우리 집 돈에서 미국이 몇 %인가" 에는 답이 안 나온다. 그래서 따로 둔다.
struct FamilyAllocationView: View {
    @Fetched(sort: \Member.sortIndex) private var members: [Member]
    @Fetched(sort: \Plan.createdAt) private var plans: [Plan]
    @Fetched private var targets: [FamilyTarget]
    /// 비중은 종목 값에서 나온다 — 종목을 직접 감시해야 고친 값이 바로 보인다 (72번).
    @Fetched private var holdings: [Holding]

    /// 손잡이의 초안 — `차원|키` 별 목표 bp (169번 후속). 비중 라벨이 모델 대신
    /// 이것을 그려 누르는 즉시 움직인다.
    @State private var drafts: [String: Int] = [:]
    @Environment(\.managedObjectContext) private var context
    // 가족 전체의 목표 비중은 가구 하나에 한 벌이다.
    @Environment(\.canManageHousehold) private var canManageHousehold

    private var tolerance: Allocation.Tolerance {
        Plan.primary(plans)?.driftTolerance ?? Allocation.Tolerance()
    }

    var body: some View {
        let _ = holdings.count
        List {
            Section {
                ForEach(FamilyAllocation.memberSlices(members)) { slice in
                    HStack {
                        Text(slice.label)
                            .font(.scaled(12.5))
                            .foregroundStyle(Color.bodyText)
                        Spacer()
                        WeightLabel(slice: slice, showsStatus: false)
                    }
                }
            } header: {
                HStack {
                    Text("구성원")
                    Spacer()
                    Text(Won.abbreviated(familyTotal, suffix: "원"))
                        .font(.figure(11, weight: .semibold))
                        .foregroundStyle(Color.ink)
                }
                .textCase(nil)
            } footer: {
                Text("각자의 자산이 가족 안에서 차지하는 몫입니다. 목표를 두지 않습니다 — 누가 얼마를 버는지가 정하는 값이라 비율로 고를 수 있는 것이 아닙니다.")
            }

            dimensionSection(.region)
            dimensionSection(.assetClass)
        }
        .readableWidth()
        .navigationTitle("가족 자산 배분")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if familyTotal.minorUnits == 0 {
                Text("먼저 자산을 등록하세요")
                    .font(.scaled(13))
                    .foregroundStyle(Color.muted)
            }
        }
    }

    private var outsideTotal: Money {
        Money(minorUnits: FamilyAllocation.outsideInvestableMinor(members), currency: .krw)
    }

    private var familyTotal: Money {
        Money(minorUnits: members.reduce(0) { $0 + $1.assetTotalMinor }, currency: .krw)
    }

    @ViewBuilder
    private func dimensionSection(_ dimension: FamilyTarget.Dimension) -> some View {
        let prefix = "\(dimension)|"
        let overrides = Dictionary(uniqueKeysWithValues: drafts
            .filter { $0.key.hasPrefix(prefix) }
            .map { (String($0.key.dropFirst(prefix.count)), $0.value) })
        let slices = FamilyAllocation.slices(members, dimension: dimension,
                                             targets: targets, tolerance: tolerance,
                                             overrides: overrides)
        Section {
            ForEach(slices) { slice in
                HStack(spacing: 8) {
                    Text(slice.label)
                        .font(.scaled(12.5))
                        .foregroundStyle(Color.bodyText)
                    Spacer(minLength: 6)
                    WeightLabel(slice: slice, hidesNoTarget: true)
                    if canManageHousehold {
                        // 모델에 직접 묶지 않는다 (169번 후속) — 한 칸마다 저장소가
                        // 바뀌어 멈칫거렸다. 쓰기는 손을 멈춘 뒤 한 번.
                        let key = key(for: slice, in: dimension)
                        DeferredStepper(value: binding(dimension, key: key),
                                        range: 0...10_000, step: 100,
                                        onDraft: { draft in
                                            let id = "\(dimension)|\(key)"
                                            if let draft { drafts[id] = draft } else { drafts.removeValue(forKey: id) }
                                        }) { _ in EmptyView() }
                            .labelsHidden()
                    }
                }
            }
            // **막대 밖** (257번) — 자산군도 투자자산으로 재므로 빠진 몫을 한 줄로 밝힌다. 목표는 없다.
            if dimension == .assetClass, outsideTotal.minorUnits > 0 {
                HStack(spacing: 8) {
                    Text("투자자산 밖 · 부동산 · 보증금 · 받을 돈")
                        .font(.scaled(12.5))
                        .foregroundStyle(Color.muted)
                    Spacer(minLength: 6)
                    Text(Won.abbreviated(outsideTotal, suffix: "원"))
                        .font(.figure(12.5))
                        .foregroundStyle(Color.muted)
                }
            }
        } header: {
            HStack {
                Text(dimension.label)
                Spacer()
                sumLabel(dimension)
            }
            .textCase(nil)
        } footer: {
            // 미국 목표는 여기가 원본이다 (A4). 진단의 "국가 배분" 이 이 값을 읽는다.
            Text(dimension == .region
                 ? dimension.footnote + " 여기 적은 미국 목표를 자산 진단의 국가 배분이 씁니다 — 안 적으면 미국 \(PercentFormatter.integer(Decimal(Plan.primary(plans)?.usTargetBP ?? 5_000) / 10_000))% 가 기본입니다."
                 : dimension.footnote)
        }
    }

    /// 화면은 라벨을 보여주지만 저장은 rawValue 로 한다. 라벨에서 키를 되찾는다.
    private func key(for slice: Allocation.Slice, in dimension: FamilyTarget.Dimension) -> String {
        FamilyAllocation.usedKeys(members, dimension: dimension)
            .first { FamilyAllocation.label(forKey: $0, dimension: dimension) == slice.label }
            ?? slice.label
    }

    private func sumLabel(_ dimension: FamilyTarget.Dimension) -> some View {
        let sum = FamilyAllocation.targetSumBP(targets, dimension: dimension)
        // 아직 하나도 안 적었으면 다그치지 않는다. 목표는 선택이다.
        let tone: Color = sum == 0 ? .faint : (sum == 10_000 ? .gain : .loss)
        return Text(sum == 0 ? "목표 없음"
                    : "목표 합 \(PercentFormatter.integer(Decimal(sum) / 10_000))%")
            .font(.figure(11, weight: sum == 10_000 || sum == 0 ? .regular : .semibold))
            .foregroundStyle(tone)
    }

    private func binding(_ dimension: FamilyTarget.Dimension, key: String) -> Binding<Int> {
        Binding(
            get: { existing(dimension, key: key)?.targetBP ?? 0 },
            set: { newValue in
                if let target = existing(dimension, key: key) {
                    target.targetBP = newValue
                    // 같은 목표의 사본이 있으면 이참에 지운다 (194번 2단계).
                    for copy in targets where copy != target && !copy.isDeleted
                        && copy.dimension == dimension && copy.key == key {
                        context.delete(copy)
                    }
                } else {
                    _ = FamilyTarget(context: context, dimension: dimension, key: key, targetBP: newValue)
                }
            }
        )
    }

    private func existing(_ dimension: FamilyTarget.Dimension, key: String) -> FamilyTarget? {
        FamilyAllocation.canonical(targets).first { $0.dimension == dimension && $0.key == key }
    }
}
