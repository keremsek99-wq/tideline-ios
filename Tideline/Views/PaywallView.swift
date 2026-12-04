import StoreKit
import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var pro: ProEntitlement
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID = ProEntitlement.yearlyID
    @State private var drawn = false

    private var selected: PlanOption? { options.first { $0.id == selectedID } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44)
                    }
                    .foregroundStyle(Theme.bone)
                    .accessibilityLabel("Close")
                }

                teaser

                VStack(alignment: .leading, spacing: 4) {
                    Kicker("Above Water Pro", color: Theme.tide)
                    (Text("Stay above ") + Text("water.").font(Theme.serif(40, italic: true)).foregroundColor(Theme.tide))
                        .font(Theme.serif(40)).foregroundStyle(Theme.bone)
                        .accessibilityAddTraits(.isHeader)
                }

                VStack(alignment: .leading, spacing: 14) {
                    // Only list what Pro unlocks today (App Review 3.1.2): the Forecast tab.
                    feature("chart.line.uptrend.xyaxis", "Flood forecast to 2030", "Drift, Trend and FOOM scenarios for your week.")
                    feature("list.number", "Which task floods next", "The order your tasks go under, and roughly when.")
                    feature("play.circle", "Play the tide", "Scrub month by month and watch your island flood.")
                    feature("water.waves", "Redrawn with every measurement", "Your forecast updates when frontier AI moves.")
                }

                plans

                VStack(spacing: 10) {
                    Button {
                        if let product = pro.products.first(where: { $0.id == selectedID }) {
                            Task { await pro.purchase(product) }
                        }
                    } label: {
                        if pro.isPurchasing { ProgressView().tint(Theme.abyss) } else { Text(ctaTitle) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(selected == nil || pro.isPurchasing)
                    .accessibilityIdentifier("purchase")

                    Text(fineprint).font(Theme.sans(11)).foregroundStyle(Theme.faint).multilineTextAlignment(.center)
                    HStack(spacing: 14) {
                        Button("Restore") { Task { await pro.restore() } }
                        Link("Terms", destination: AppConfig.termsURL)
                        Link("Privacy", destination: AppConfig.privacyURL)
                    }
                    .font(Theme.sans(12)).foregroundStyle(Theme.mist)
                    if let message = pro.message {
                        Text(message).font(Theme.sans(13)).foregroundStyle(Theme.shore)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .abyssBackground()
        .task {
            await pro.loadProducts()
            drawn = true
        }
        .onChange(of: pro.isPro) { _, isPro in
            if isPro { dismiss() }
        }
    }

    private var teaser: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                TeaserLine(ys: [0.5, 0.5]).stroke(Theme.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                TeaserLine(ys: [0.82, 0.79, 0.74, 0.69, 0.63, 0.57, 0.49, 0.41])
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Theme.mist.opacity(0.5), lineWidth: 2)
                TeaserLine(ys: [0.82, 0.74, 0.63, 0.49, 0.38, 0.27, 0.2, 0.17])
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Theme.tide, lineWidth: 2)
                TeaserLine(ys: [0.82, 0.57, 0.35, 0.2, 0.16, 0.15, 0.15, 0.15])
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Theme.signal, lineWidth: 2)
            }
            .padding(14)
            .animation(.easeOut(duration: 1.8), value: drawn)

            HStack(spacing: 10) {
                Image(systemName: "lock").foregroundStyle(Theme.signalSoft)
                Text("Your forecast is ready: see the month each task goes underwater.")
                    .font(Theme.sans(13)).foregroundStyle(Theme.bone)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(height: 52)
            .background(Theme.trench.opacity(0.9))
        }
        .frame(height: 150)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.trench))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.tide).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.sans(15, weight: .semibold)).foregroundStyle(Theme.bone)
                Text(detail).font(Theme.sans(13)).foregroundStyle(Theme.mist)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// What the plan picker shows, derived from the loaded StoreKit products.
    private var options: [PlanOption] {
        #if DEBUG
        if pro.products.isEmpty, UserDefaults.standard.bool(forKey: "paywallMock") { return PlanOption.mock }
        #endif
        let monthly = pro.products.first { $0.id == ProEntitlement.monthlyID }
        return pro.products.map { product -> PlanOption in
            let yearly = product.id == ProEntitlement.yearlyID
            let trial = yearly && pro.trialEligible[product.id] == true ? Self.trialText(product) : nil
            let savings = yearly ? monthly.flatMap { ProEntitlement.yearlySavingsPercent(monthly: $0.price, yearly: product.price) } : nil
            return PlanOption(id: product.id, displayPrice: product.displayPrice, trial: trial, savings: savings)
        }
    }

    @ViewBuilder
    private var plans: some View {
        if options.isEmpty {
            VStack(spacing: 10) {
                if pro.loadFailed {
                    Text("Plans didn't load.").font(Theme.sans(14)).foregroundStyle(Theme.mist)
                    Button("Try again") { Task { await pro.loadProducts() } }.buttonStyle(GhostButtonStyle())
                } else {
                    ProgressView().tint(Theme.tide)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 146)
        } else {
            VStack(spacing: 10) {
                ForEach(options) { option in
                    planRow(option)
                }
            }
        }
    }

    private func planRow(_ option: PlanOption) -> some View {
        let on = option.id == selectedID
        return Button { selectedID = option.id } label: {
            HStack(spacing: 14) {
                Circle()
                    .strokeBorder(on ? Theme.tide : Theme.lineStrong, lineWidth: on ? 6 : 1.5)
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.yearly ? "Yearly" : "Monthly").font(Theme.sans(15, weight: .semibold))
                    Text(option.subtitle).font(Theme.sans(12)).foregroundStyle(Theme.mist)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(option.displayPrice).font(Theme.sans(16, weight: .semibold))
                    if let savings = option.savings {
                        Text("SAVE \(savings)%").font(Theme.mono(10, weight: .medium)).foregroundStyle(Theme.abyss)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.tide))
                    }
                }
            }
            .foregroundStyle(Theme.bone)
            .padding(.horizontal, 16)
            .frame(minHeight: 68)
            .background(RoundedRectangle(cornerRadius: 16).fill(on ? Theme.tide.opacity(0.06) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(on ? Theme.tide : Theme.line, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var ctaTitle: String {
        guard let selected else { return "Continue" }
        if let trial = selected.trial { return "Try \(trial)" }
        return "Subscribe for \(selected.displayPrice) a \(selected.period)"
    }

    private var fineprint: String {
        guard let selected else { return "Cancel anytime in Settings." }
        return (selected.trial.map { "\($0.capitalizedFirst), then " } ?? "") + "\(selected.displayPrice) per \(selected.period). Renews automatically unless cancelled at least 24 hours before the period ends. Manage it in Settings."
    }

    /// "7 days free", from the product's introductory offer.
    static func trialText(_ product: Product) -> String {
        guard let period = product.subscription?.introductoryOffer?.period else { return "free trial" }
        switch period.unit {
        case .day: return "\(period.value) days free"
        case .week: return "\(period.value * 7) days free"
        case .month: return period.value == 1 ? "1 month free" : "\(period.value) months free"
        case .year: return "1 year free"
        @unknown default: return "free trial"
        }
    }
}

/// One row of the plan picker, as plain values (StoreKit `Product` can't be built by hand).
struct PlanOption: Identifiable, Equatable {
    let id: String
    let displayPrice: String
    /// "7 days free" when the user is eligible for the yearly intro offer.
    let trial: String?
    let savings: Int?

    var yearly: Bool { id == ProEntitlement.yearlyID }
    var period: String { yearly ? "year" : "month" }
    var subtitle: String {
        if let trial { return "\(trial), then \(displayPrice) a \(period)" }
        return "\(displayPrice) a \(period)"
    }

    #if DEBUG
    /// Mirrors Products.storekit, for simulator screenshots where StoreKit isn't configured.
    static let mock: [PlanOption] = [
        PlanOption(id: ProEntitlement.yearlyID, displayPrice: "$79.99", trial: "7 days free",
                   savings: ProEntitlement.yearlySavingsPercent(monthly: Decimal(string: "12.99")!, yearly: Decimal(string: "79.99")!)),
        PlanOption(id: ProEntitlement.monthlyID, displayPrice: "$12.99", trial: nil, savings: nil),
    ]
    #endif
}

private struct TeaserLine: Shape {
    let ys: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (i, y) in ys.enumerated() {
            let p = CGPoint(x: rect.minX + rect.width * Double(i) / Double(max(1, ys.count - 1)), y: rect.minY + rect.height * y)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }
}

private extension String {
    var capitalizedFirst: String { self.prefix(1).uppercased() + String(self.dropFirst()) }
}
