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
    /// **보는 대상** (262번, 12-08 사용자: "구성원별로 국내, 해외 주식 투자 비중을 확인할 방법이 있어?").
    /// nil 이면 가족 전체. 고른 사람의 계좌만으로 지역 · 자산군을 다시 잰다 — 목표는 가족 단위라 붙이지 않는다.
    @State private var scopeID: UUID?
    /// 지역을 **주식 · ETF 만**으로 (262번). 예적금 · 현금이 한국으로 잡혀 "국내 주식" 비중이 흐려지던 것.
    @State private var stocksOnly = false
    @Environment(\.managedObjectContext) private var context
    // 가족 전체의 목표 비중은 가구 하나에 한 벌이다.
    @Environment(\.canManageHousehold) private var canManageHousehold

    private var tolerance: Allocation.Tolerance {
        Plan.primary(plans)?.driftTolerance ?? Allocation.Tolerance()
    }

    /// 지금 재는 사람들 — 가족 전체이거나 고른 한 사람.
    private var scoped: [Member] {
        guard let scopeID else { return members }
        let one = members.filter { $0.id == scopeID }
        return one.isEmpty ? members : one
    }

    private var isFamilyScope: Bool { scoped.count == members.count }

    /// 목표를 붙이고 고치는가 — 가족 전체 · 투자자산 전체일 때만. 목표는 그 분모로 적은 값이다.
    private func showsTargets(_ dimension: FamilyTarget.Dimension) -> Bool {
        isFamilyScope && !(dimension == .region && stocksOnly)
    }

    var body: some View {
        let _ = holdings.count
        List {
            if members.count > 1 {
                Section {
                    Picker("보는 대상", selection: $scopeID) {
                        Text("가족 전체").tag(UUID?.none)
                        ForEach(members, id: \.id) { member in
                            Text(member.name.isEmpty ? "이름 없음" : member.name).tag(UUID?.some(member.id))
                        }
                    }
                    .pickerStyle(.segmented)
                    // **한 사람의 자산 = 투자자산 + 밖** (272번, 12-14 사용자: "엄마 자산이 왜 다르게 나오는지") —
                    // 자산 탭의 사람 합계와 아래 막대의 합이 달라 보이던 것을 한 줄로 잇는다.
                    if !isFamilyScope, let person = scoped.first {
                        let outside = FamilyAllocation.outsideInvestableMinor(scoped)
                        let total = person.assetTotalMinor
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(person.name.isEmpty ? "이름 없음" : person.name) 자산")
                                .font(.scaled(12.5))
                                .foregroundStyle(Color.bodyText)
                            Spacer(minLength: 6)
                            Text("투자자산 \(Won.abbreviated(Money(minorUnits: total - outside, currency: .krw), suffix: "원")) + 밖 \(Won.abbreviated(Money(minorUnits: outside, currency: .krw), suffix: "원")) = \(Won.abbreviated(Money(minorUnits: total, currency: .krw), suffix: "원"))")
                                .font(.figure(12))
                                .foregroundStyle(Color.ink)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                } footer: {
                    Text(isFamilyScope
                         ? "한 사람을 고르면 그 사람의 계좌만으로 아래 지역 · 자산군을 다시 잽니다."
                         : "\(scoped.first?.name ?? "") 의 계좌만으로 잽니다. 목표 비중은 가족 전체에 두는 값이라 여기서는 실제 비중만 보입니다.")
                }
            }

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
        Money(minorUnits: FamilyAllocation.outsideInvestableMinor(scoped), currency: .krw)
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
        let withTargets = showsTargets(dimension)
        let slices = FamilyAllocation.slices(scoped, dimension: dimension,
                                             targets: withTargets ? targets : [], tolerance: tolerance,
                                             overrides: withTargets ? overrides : [:],
                                             equityOnly: dimension == .region && stocksOnly,
                                             includeTargetOnly: withTargets)
        Section {
            if dimension == .region {
                Picker("재는 범위", selection: $stocksOnly) {
                    Text("투자자산 전체").tag(false)
                    Text("주식 · ETF 만").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if slices.isEmpty {
                Text(dimension == .region && stocksOnly ? "주식 · ETF 가 없습니다" : "투자자산이 없습니다")
                    .font(.scaled(12.5))
                    .foregroundStyle(Color.muted)
            }
            ForEach(slices) { slice in
                HStack(spacing: 8) {
                    Text(slice.label)
                        .font(.scaled(12.5))
                        .foregroundStyle(Color.bodyText)
                    Spacer(minLength: 6)
                    if withTargets {
                        WeightLabel(slice: slice, hidesNoTarget: true)
                    } else {
                        // 목표 없이 실제 비중과 금액만 (262번).
                        Text(Won.abbreviated(slice.amount, suffix: "원"))
                            .font(.figure(11))
                            .foregroundStyle(Color.muted)
                        WeightLabel(slice: slice, showsStatus: false)
                    }
                    if canManageHousehold, withTargets {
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
                    // 실제 계좌 이름을 적는다 (272번) — 종류 이름만 적으니 청약 계좌가 왜 빠졌는지 안 보였다.
                    let names = FamilyAllocation.outsideInvestableNames(scoped)
                    Text(names.isEmpty ? "투자자산 밖 · 부동산 · 보증금 · 받을 돈"
                                       : "투자자산 밖 · \(names.prefix(4).joined(separator: " · "))\(names.count > 4 ? " 외 \(names.count - 4)" : "")")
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
                if withTargets {
                    sumLabel(dimension)
                } else {
                    Text("실제 비중")
                        .font(.figure(11))
                        .foregroundStyle(Color.faint)
                }
            }
            .textCase(nil)
        } footer: {
            Text(footer(dimension))
        }
    }

    private func footer(_ dimension: FamilyTarget.Dimension) -> String {
        if dimension == .region, stocksOnly {
            return "주식 · ETF 만 상장 국가로 가릅니다 — 예적금 · 현금 · 채권 · 금은 빼고, 혼합형 펀드는 주식 몫만 셉니다. 목표 비중과 자산 진단의 국가 배분은 투자자산 전체 기준이라 여기서는 실제 비중만 봅니다."
        }
        guard dimension == .region, isFamilyScope else { return dimension.footnote }
        // 미국 목표는 여기가 원본이다 (A4). 진단의 "국가 배분" 이 이 값을 읽는다.
        return dimension.footnote + " 여기 적은 미국 목표를 자산 진단의 국가 배분이 씁니다 — 안 적으면 미국 \(PercentFormatter.integer(Decimal(Plan.primary(plans)?.usTargetBP ?? 5_000) / 10_000))% 가 기본입니다."
    }

    /// 화면은 라벨을 보여주지만 저장은 rawValue 로 한다. 라벨에서 키를 되찾는다.
    /// 줄의 열쇠는 `slice.key` 가 들고 있다(`Allocation.Entry` 의 열쇠 = 저장 rawValue) — 가진 종목이 없는
    /// 목표만의 줄(271번)도 같은 열쇠라, 라벨로 되찾다 못 찾아 라벨을 열쇠로 새 목표를 만드는 일이 없다.
    private func key(for slice: Allocation.Slice, in dimension: FamilyTarget.Dimension) -> String {
        slice.key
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
