import Foundation
import Security

/// Key store + configuration for the Alakazam SDK.
///
/// The **secret key** (`sk_…`) is stored in the **Keychain** (prototype / backend-side use only —
/// never bundle a secret key in a shipped app; the runtime uses a backend-minted session token,
/// per the two-token rule). Consent + setup flags live in `UserDefaults`.
public enum AlakazamAuth {
    /// Default API base — `https://api.alakazam.gg`.
    public static let defaultBaseUrl = "https://api.alakazam.gg"
    /// Developer docs.
    public static let docsUrl = "https://docs.alakazam.gg"
    /// The account / keys page.
    public static let accountUrl = "https://play.alakazam.gg/account"
    /// The signup page.
    public static let signupUrl = "https://play.alakazam.gg/signup"

    // Keychain coordinates for the secret key.
    private static let keychainService = "gg.alakazam.portal"
    private static let keychainAccount = "apiKey"

    // UserDefaults keys for setup + consent flags.
    private static let setupCompleteKey    = "AlakazamPortal_SetupComplete"
    private static let consentAnalyticsKey = "AlakazamPortal_ConsentAnalytics"
    private static let consentTrainingKey  = "AlakazamPortal_ConsentTraining"
    private static let consentCloudKey     = "AlakazamPortal_ConsentCloud"

    // MARK: - API key (Keychain)

    /// The stored secret key, or `nil` if none is set.
    public static func getApiKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = withUnsafeMutablePointer(to: &item) { SecItemCopyMatching(query as CFDictionary, $0) }
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    /// Store (or replace) the secret key in the Keychain.
    @discardableResult
    public static func setApiKey(_ apiKey: String) -> Bool {
        let account = keychainAccount
        let service = keychainService
        // Delete any existing item first, then add fresh (upsert).
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(apiKey.utf8)
        // Device-only: an encrypted device backup can't restore a live `sk_` key onto another device.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// Remove the stored secret key.
    public static func clearApiKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// `true` if a secret key is stored.
    public static var hasApiKey: Bool { getApiKey() != nil }

    // MARK: - Setup + consent (UserDefaults)

    /// `true` once first-time setup has been completed.
    public static var isSetupComplete: Bool {
        get { UserDefaults.standard.bool(forKey: setupCompleteKey) }
        set { UserDefaults.standard.set(newValue, forKey: setupCompleteKey) }
    }

    public static var shareUsageAnalytics: Bool {
        get { UserDefaults.standard.bool(forKey: consentAnalyticsKey) }
        set { UserDefaults.standard.set(newValue, forKey: consentAnalyticsKey) }
    }

    public static var shareDataForTraining: Bool {
        get { UserDefaults.standard.bool(forKey: consentTrainingKey) }
        set { UserDefaults.standard.set(newValue, forKey: consentTrainingKey) }
    }

    public static var storeCapturesOnline: Bool {
        get { UserDefaults.standard.bool(forKey: consentCloudKey) }
        set { UserDefaults.standard.set(newValue, forKey: consentCloudKey) }
    }
}
