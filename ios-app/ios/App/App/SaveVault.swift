import Capacitor
import Security
import StoreKit
import UIKit

// Keeps a copy of the game's save in the iPhone keychain. Keychain items stay when the app is deleted and come back
// with an iPhone backup, so bought gems survive a reinstall. No iCloud setup or extra Apple permissions needed.
@objc(SaveVaultPlugin)
public class SaveVaultPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "SaveVaultPlugin"
    public let jsName = "SaveVault"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "get", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "set", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "review", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "env", returnType: CAPPluginReturnPromise),
    ]
    private let service = "com.dasnowyone.lineoflegends.save"

    private func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    @objc func get(_ call: CAPPluginCall) {
        let key = call.getString("key") ?? "save"
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecSuccess, let data = out as? Data, let text = String(data: data, encoding: .utf8) {
            call.resolve(["value": text])
        } else {
            call.resolve(["value": NSNull()])
        }
    }

    @objc func set(_ call: CAPPluginCall) {
        let key = call.getString("key") ?? "save"
        guard let value = call.getString("value"), let data = value.data(using: .utf8) else { return call.reject("value missing") }
        let q = query(key)
        let attrs: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        var status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(q.merging(attrs) { $1 } as CFDictionary, nil) }
        if status == errSecSuccess { call.resolve() } else { call.reject("keychain error \(status)") }
    }

    // Apple's own "Enjoying the game?" stars. Apple decides whether it shows (at most 3 times a year).
    @objc func review(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            let scene = UIApplication.shared.connectedScenes
                .first { $0.activationState == .foregroundActive } as? UIWindowScene
            if let scene { SKStoreReviewController.requestReview(in: scene) }
            call.resolve()
        }
    }

    // TestFlight installs carry a sandbox receipt; App Store installs do not. The game keeps tester tools for TestFlight only.
    // On iOS 16 and later Apple's own app record says which it is, so that is asked too (v134)
    @objc func env(_ call: CAPPluginCall) {
        let receipt = Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        if #available(iOS 16.0, *) {
            Task {
                var sandbox = false
                if let result = try? await AppTransaction.shared {
                    switch result {
                    case .verified(let t), .unverified(let t, _): sandbox = t.environment == .sandbox || t.environment == .xcode
                    }
                }
                call.resolve(["testflight": receipt || sandbox])
            }
        } else {
            call.resolve(["testflight": receipt])
        }
    }
}

// The app's web view controller: Capacitor's own, plus the save vault above
class GameViewController: CAPBridgeViewController {
    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(SaveVaultPlugin())
    }
}
