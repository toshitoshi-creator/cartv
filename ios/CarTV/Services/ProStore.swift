import StoreKit
import SwiftUI

/// CarTV Pro subscription (StoreKit 2).
/// Pro removes the periodic ads and unlocks the browser ad blocker.
@MainActor
final class ProStore: ObservableObject {
    /// Must match the product IDs registered in App Store Connect (and CarTV.storekit for local testing).
    static let productIDs = ["cartv.pro.monthly", "cartv.pro.yearly"]

    @Published private(set) var products: [Product] = []
    @Published private(set) var isPro = UserDefaults.standard.bool(forKey: "isProCached")
    @Published var errorMessage: String?
    @Published private(set) var purchasing = false
    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let tx) = result { await tx.finish() }
                await self?.refreshEntitlements()
            }
        }
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit { updates?.cancel() }

    func loadProducts() async {
        do {
            products = try await Product.products(for: Self.productIDs)
                .sorted { $0.price < $1.price }
        } catch {
            errorMessage = "プランを読み込めませんでした: \(error.localizedDescription)"
        }
    }

    func refreshEntitlements() async {
        var pro = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, Self.productIDs.contains(tx.productID), tx.revocationDate == nil {
                pro = true
            }
        }
        isPro = pro
        UserDefaults.standard.set(pro, forKey: "isProCached")
    }

    func purchase(_ product: Product) async {
        purchasing = true
        defer { purchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let tx) = verification {
                    await tx.finish()
                } else {
                    errorMessage = "購入を確認できませんでした"
                }
                await refreshEntitlements()
            case .pending:
                errorMessage = "購入の承認待ちです"
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            errorMessage = "購入に失敗しました: \(error.localizedDescription)"
        }
    }

    /// Opens Apple's offer code redemption sheet (codes created in App Store Connect).
    /// A redeemed code arrives through Transaction.updates, which refreshes isPro.
    func redeemOfferCode() async {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        do {
            try await AppStore.presentOfferCodeRedeemSheet(in: scene)
            await refreshEntitlements()
        } catch {
            errorMessage = "コード入力画面を開けませんでした: \(error.localizedDescription)"
        }
    }

    func restore() async {
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if !isPro { errorMessage = "復元できる購入がありませんでした" }
        } catch {
            errorMessage = "復元に失敗しました: \(error.localizedDescription)"
        }
    }
}
