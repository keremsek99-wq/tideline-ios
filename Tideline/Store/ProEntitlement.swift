import Foundation
import StoreKit

/// Above Water Pro, StoreKit 2. Same shape as Serum's PlusEntitlement.
@MainActor
final class ProEntitlement: ObservableObject {
    static let shared = ProEntitlement()

    nonisolated static let yearlyID = "abovewater.pro.yearly"
    nonisolated static let monthlyID = "abovewater.pro.monthly"
    nonisolated static let productIDs = [yearlyID, monthlyID]

    @Published private(set) var purchased = false
    @Published private(set) var products: [Product] = []
    @Published private(set) var trialEligible: [String: Bool] = [:]
    @Published private(set) var isPurchasing = false
    @Published private(set) var loadFailed = false
    @Published var message: String?

    private var updates: Task<Void, Never>?

    var isPro: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "proOverride") { return true }
        #endif
        return purchased
    }

    func start() async {
        if updates == nil {
            updates = Task { [weak self] in
                for await result in Transaction.updates {
                    if case .verified(let transaction) = result { await transaction.finish() }
                    await self?.refreshEntitlement()
                }
            }
        }
        await refreshEntitlement()
    }

    func loadProducts() async {
        do {
            let loaded = try await Product.products(for: Self.productIDs)
            products = loaded.sorted {
                (Self.productIDs.firstIndex(of: $0.id) ?? .max) < (Self.productIDs.firstIndex(of: $1.id) ?? .max)
            }
            var eligibility: [String: Bool] = [:]
            for product in products {
                if let subscription = product.subscription, subscription.introductoryOffer != nil {
                    eligibility[product.id] = await subscription.isEligibleForIntroOffer
                }
            }
            trialEligible = eligibility
            loadFailed = products.isEmpty
        } catch {
            loadFailed = true
        }
    }

    func purchase(_ product: Product) async {
        guard !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refreshEntitlement()
                    message = purchased ? nil : "We couldn't verify the purchase."
                } else {
                    message = "We couldn't verify the purchase."
                }
            case .pending:
                message = "The purchase is waiting for approval."
            case .userCancelled:
                message = nil
            @unknown default:
                message = nil
            }
        } catch {
            message = "The purchase didn't go through."
        }
    }

    func restore() async {
        do {
            try await AppStore.sync()
            await refreshEntitlement()
            message = purchased ? "Purchases restored." : "No purchases to restore."
        } catch {
            message = "Restore didn't go through."
        }
    }

    func refreshEntitlement() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               Self.grants(productID: transaction.productID, revocationDate: transaction.revocationDate,
                           expirationDate: transaction.expirationDate, now: .now) {
                active = true
            }
        }
        purchased = active
    }

    nonisolated static func grants(productID: String, revocationDate: Date?, expirationDate: Date?, now: Date) -> Bool {
        guard productIDs.contains(productID), revocationDate == nil else { return false }
        if let expirationDate { return expirationDate > now }
        return true
    }

    /// "Save 48%" style badge for the yearly plan; floored, never rounded up.
    nonisolated static func yearlySavingsPercent(monthly: Decimal, yearly: Decimal) -> Int? {
        let fullYear = monthly * 12
        guard fullYear > 0, yearly > 0, yearly < fullYear else { return nil }
        let percent = NSDecimalNumber(decimal: (fullYear - yearly) / fullYear * 100).doubleValue
        let floored = Int(percent.rounded(.down))
        return floored >= 1 ? floored : nil
    }
}
