import Foundation
import RevenueCat

/// SDK transport only. The shared Godot client requests authoritative server
/// reconciliation after success/restore; native CustomerInfo grants nothing.
@MainActor
@objc(WWRevenueCatBridge)
public final class WWRevenueCatBridge: NSObject {
    @objc public static let shared = WWRevenueCatBridge()
    @objc public var completion: ((String) -> Void)?
    private var key: String?
    private var account = ""
    private var offeringID = ""
    private var products: [String: String] = [:]
    private var packages: [String: RevenueCat.Package] = [:]
    private var busy = false

    @objc(dispatch:)
    public func dispatch(_ json: String) {
        guard let data = json.data(using: .utf8),
              let request = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = request["request_id"] as? String,
              let operation = request["operation"] as? String else { return }
        guard !busy else { respond(id, false, ["error": "sdk_busy"]); return }
        busy = true
        Task {
            defer { busy = false }
            do {
                switch operation {
                case "configure":
                    guard let config = request["config"] as? [String: Any],
                          let nextKey = config["api_key"] as? String,
                          let user = config["app_user_id"] as? String, !user.isEmpty,
                          let offering = config["offering_id"] as? String, !offering.isEmpty,
                          let mapping = config["products"] as? [String: String], !mapping.isEmpty,
                          nextKey.hasPrefix("appl_") || nextKey.hasPrefix("test_") else {
                        respond(id, false, ["error": "invalid_configuration"]); return
                    }
                    // Never bypass RevenueCat's own Test Store release guard.
                    #if !DEBUG
                    guard !nextKey.hasPrefix("test_") else {
                        respond(id, false, ["error": "test_store_requires_debug"]); return
                    }
                    #endif
                    if let previousKey = key, previousKey != nextKey {
                        respond(id, false, ["error": "sdk_key_change_requires_restart"]); return
                    }
                    packages.removeAll()
                    if key == nil {
                        Purchases.configure(withAPIKey: nextKey, appUserID: user)
                        key = nextKey
                    } else if Purchases.shared.appUserID != user {
                        _ = try await Purchases.shared.logIn(user)
                    }
                    guard Purchases.shared.appUserID == user else {
                        respond(id, false, ["error": "account_mismatch"]); return
                    }
                    account = user
                    offeringID = offering
                    products = mapping
                    respond(id, true)
                case "offerings":
                    guard ready else { respond(id, false, ["error": "not_configured"]); return }
                    let offerings = try await Purchases.shared.offerings()
                    guard let offering = offerings.all[offeringID] else {
                        respond(id, false, ["error": "offering_unavailable"]); return
                    }
                    var prices: [String: String] = [:]
                    packages.removeAll()
                    for (catalogID, productID) in products {
                        guard let package = offering.availablePackages.first(where: {
                            $0.identifier == catalogID && $0.storeProduct.productIdentifier == productID
                        }) else { continue }
                        packages[catalogID] = package
                        prices[catalogID] = package.storeProduct.localizedPriceString
                    }
                    respond(id, true, ["prices": prices])
                case "purchase":
                    guard ready, let product = request["product_id"] as? String,
                          let package = packages[product] else {
                        respond(id, false, ["error": "package_unavailable"]); return
                    }
                    let result = try await Purchases.shared.purchase(package: package)
                    respond(id, !result.userCancelled, ["cancelled": result.userCancelled])
                case "restore":
                    guard ready else { respond(id, false, ["error": "not_configured"]); return }
                    _ = try await Purchases.shared.restorePurchases()
                    respond(id, true)
                case "customer_info":
                    guard ready else { respond(id, false, ["error": "not_configured"]); return }
                    _ = try await Purchases.shared.customerInfo()
                    respond(id, true)
                default:
                    respond(id, false, ["error": "invalid_operation"])
                }
            } catch {
                // No receipt, API key, account ID, or provider error detail logs.
                let cancelled = (error as NSError).code == ErrorCode.purchaseCancelledError.rawValue
                respond(id, false, ["error": "sdk_error", "cancelled": cancelled])
            }
        }
    }

    private var ready: Bool { key != nil && !account.isEmpty && Purchases.shared.appUserID == account }

    private func respond(_ id: String, _ ok: Bool, _ body: [String: Any] = [:]) {
        var result = body
        result["request_id"] = id
        result["ok"] = ok
        guard let bytes = try? JSONSerialization.data(withJSONObject: result),
              let json = String(data: bytes, encoding: .utf8) else { return }
        completion?(json)
    }
}
