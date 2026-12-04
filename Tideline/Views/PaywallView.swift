import StoreKit
import SwiftUI

struct PaywallView: View {
    @EnvironmentObject private var pro: ProEntitlement
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID = ProEntitlement.yearlyID
    @State private var drawn = false

    private var selected: Product? { pro.products.first { $0.id == selectedID } }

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
                    feature("water.waves", "Re-scored on every frontier release", "A push within hours when the tide moves.")
                    feature("chart.line.uptrend.xyaxis", "Flood forecast to 2030", "Drift, Trend and FOOM scenarios, task by task.")
                    feature("arrow.up.right", "Moves for your hours", "What to hand to AI and where to climb, sized to your week.")
                    feature("plus.circle", "What-if roles", "See the island of a job before you move to it.")
                }

                plans

                VStack(spacing: 10) {
                    Button {
                        if let selected { Task { await pro.purchase(selected) } }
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

    @ViewBuilder
    private var plans: some View {
        if pro.products.isEmpty {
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
                ForEach(pro.products, id: \.id) { product in
                    planRow(product)
                }
            }
        }
    }

    private func planRow(_ product: Product) -> some View {
        let on = product.id == selectedID
        let yearly = product.id == ProEntitlement.yearlyID
        let trial = pro.trialEligible[product.id] == true
        let savings: Int? = {
            guard yearly, let monthly = pro.products.first(where: { $0.id == ProEntitlement.monthlyID }) else { return nil }
            return ProEntitlement.yearlySavingsPercent(monthly: monthly.price, yearly: product.price)
        }()
        return Button { selectedID = product.id } label: {
            HStack(spacing: 14) {
                Circle()
                    .strokeBorder(on ? Theme.tide : Theme.lineStrong, lineWidth: on ? 6 : 1.5)
                    .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(yearly ? "Yearly" : "Monthly").font(Theme.sans(15, weight: .semibold))
                    Text(yearly ? (trial ? "\(Self.trialText(product)), then \(product.displayPrice) a year" : "\(product.displayPrice) a year")
                                : "\(product.displayPrice) a month")
                        .font(Theme.sans(12)).foregroundStyle(Theme.mist)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(product.displayPrice).font(Theme.sans(16, weight: .semibold))
                    if let savings {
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
        if selected.id == ProEntitlement.yearlyID, pro.trialEligible[selected.id] == true { return "Try \(Self.trialText(selected))" }
        return selected.id == ProEntitlement.yearlyID ? "Subscribe for \(selected.displayPrice) a year" : "Subscribe for \(selected.displayPrice) a month"
    }

    private var fineprint: String {
        guard let selected else { return "Cancel anytime in Settings." }
        let period = selected.id == ProEntitlement.yearlyID ? "year" : "month"
        let trial = selected.id == ProEntitlement.yearlyID && pro.trialEligible[selected.id] == true
        return (trial ? "\(Self.trialText(selected).capitalizedFirst), then " : "") + "\(selected.displayPrice) per \(period). Renews automatically unless cancelled at least 24 hours before the period ends. Manage it in Settings."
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
