import Foundation
import StoreKit

/// StoreKit 2: Premium subscriptions, credit packs, support tips.
/// Every verified transaction is reported to the backend, which
/// grants credits idempotently by transaction id (subscription
/// renewals arrive as new transactions and grant the next 50).
@MainActor
final class MonetizationManager: ObservableObject {
    @Published private(set) var products: [String: Product] = [:]
    @Published private(set) var isPremium = false
    @Published private(set) var isWorking = false
    @Published var message: String?

    /// Set by the app: (productID, transactionID) -> backend claim.
    var onTransaction: ((String, UInt64) -> Void)?

    private var transactionTask: Task<Void, Never>?

    init() {
        transactionTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                if case .verified(let transaction) = result {
                    self.onTransaction?(transaction.productID, transaction.id)
                    await transaction.finish()
                    await self.refreshEntitlements()
                }
            }
        }
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    func priceText(for productID: String) -> String {
        products[productID]?.displayPrice
            ?? ProductID.fallbackPrice[productID] ?? ""
    }

    /// Honest value framing from live StoreKit prices only; nil
    /// until products load, so the paywall never invents a saving.
    func yearlyMonthlyEquivalentText() -> String? {
        guard let yearly = products[ProductID.premiumYearly] else { return nil }
        return yearly.priceFormatStyle.format(yearly.price / 12)
    }

    func yearlySavingsPercent() -> Int? {
        guard let yearly = products[ProductID.premiumYearly],
              let monthly = products[ProductID.premiumMonthly],
              monthly.price > 0 else { return nil }
        let full = monthly.price * 12
        guard full > yearly.price else { return nil }
        let pct = (full - yearly.price) / full * 100
        return NSDecimalNumber(decimal: pct).intValue
    }

    func perCreditText(for productID: String, credits: Int) -> String? {
        guard let product = products[productID], credits > 0 else { return nil }
        return product.priceFormatStyle.format(
            product.price / Decimal(credits))
    }

    func loadProducts() async {
        do {
            let loaded = try await Product.products(for: ProductID.all)
            products = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        } catch {
            // Fallback prices show; purchase retries the load.
        }
    }

    func refreshEntitlements() async {
        var premium = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               ProductID.subscriptions.contains(transaction.productID),
               transaction.revocationDate == nil {
                premium = true
                // Re-report so a renewal's credits land even if the
                // app was closed when it renewed. Server dedupes.
                onTransaction?(transaction.productID, transaction.id)
            }
        }
        isPremium = premium
    }

    func purchase(_ productID: String) async {
        if products[productID] == nil { await loadProducts() }
        guard let product = products[productID] else {
            message = L.t("purchase.notAvailable")
            return
        }
        isWorking = true
        defer { isWorking = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    onTransaction?(transaction.productID, transaction.id)
                    await transaction.finish()
                    await refreshEntitlements()
                    message = successMessage(for: productID)
                } else {
                    message = L.t("purchase.unverified")
                }
            case .userCancelled:
                break
            case .pending:
                message = L.t("purchase.pending")
            @unknown default:
                break
            }
        } catch {
            message = L.t("purchase.failed")
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await StoreKit.AppStore.sync()
            await refreshEntitlements()
            message = isPremium
                ? L.t("purchase.restoredActive")
                : L.t("purchase.noneFound")
        } catch {
            message = L.t("purchase.restoreFailed")
        }
    }

    private func successMessage(for productID: String) -> String {
        switch productID {
        case ProductID.premiumMonthly, ProductID.premiumYearly:
            return L.t("purchase.welcomePremium")
        case ProductID.credits20:
            return L.t("purchase.credits20Added")
        case ProductID.credits100:
            return L.t("purchase.credits100Added")
        default:
            return L.t("purchase.thankSupport")
        }
    }
}
