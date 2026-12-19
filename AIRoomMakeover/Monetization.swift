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
            message = "This purchase is not available yet. Try again in a moment."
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
                    message = "Purchase could not be verified."
                }
            case .userCancelled:
                break
            case .pending:
                message = "Purchase is pending approval."
            @unknown default:
                break
            }
        } catch {
            message = "Purchase failed. You have not been charged."
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await StoreKit.AppStore.sync()
            await refreshEntitlements()
            message = isPremium
                ? "Purchases restored. Premium is active."
                : "No previous purchases found for this Apple Account."
        } catch {
            message = "Restore failed. Try again in a moment."
        }
    }

    private func successMessage(for productID: String) -> String {
        switch productID {
        case ProductID.premiumMonthly, ProductID.premiumYearly:
            return "Welcome to Premium. 50 credits added."
        case ProductID.credits20:
            return "20 credits added."
        case ProductID.credits100:
            return "100 credits added."
        default:
            return "Thank you for supporting AI Room Makeover."
        }
    }
}
