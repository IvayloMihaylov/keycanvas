import AppKit
import Security

// ─────────────────────────────────────────────────────────────────────────────
//  Settings.swift — what the Settings window saves.
//  Choices are kept in the app's preferences. The two API keys are kept in the
//  Mac's Keychain, never in a file.
// ─────────────────────────────────────────────────────────────────────────────

enum AIProvider: String, CaseIterable {
    case gemini
    case openai

    var label: String { self == .gemini ? "Google Gemini" : "OpenAI" }
    /// Used until a different model name is typed into Settings.
    var defaultModel: String { self == .gemini ? Config.aiGeminiModel : Config.aiOpenAIModel }
}

final class AppSettings {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard
    private let service = Bundle.main.bundleIdentifier ?? "local.keycanvas.app"
    private let account = "api-keys"
    private var cachedKeys: [String: String]?
    /// Set when the Keychain refuses; shown in the Settings window.
    private(set) var keyProblem: String?

    // MARK: Choices

    /// The AI that is asked first. The other one is the backup.
    var first: AIProvider {
        get { AIProvider(rawValue: defaults.string(forKey: "ai.first") ?? "") ?? Config.aiFirst }
        set { defaults.set(newValue.rawValue, forKey: "ai.first") }
    }

    func model(_ provider: AIProvider) -> String {
        let saved = (defaults.string(forKey: "ai.model.\(provider.rawValue)") ?? "").trimmingCharacters(in: .whitespaces)
        return saved.isEmpty ? provider.defaultModel : saved
    }

    func setModel(_ provider: AIProvider, _ name: String) {
        defaults.set(name.trimmingCharacters(in: .whitespaces), forKey: "ai.model.\(provider.rawValue)")
    }

    /// Optional words from you that steer what the AI draws.
    var direction: String {
        get { defaults.string(forKey: "ai.direction") ?? "" }
        set { defaults.set(String(newValue.prefix(600)), forKey: "ai.direction") }
    }

    /// true = a small picture of the canvas is sent, so the AI can see what it has drawn.
    var sendPicture: Bool {
        get { defaults.object(forKey: "ai.sendPicture") == nil ? true : defaults.bool(forKey: "ai.sendPicture") }
        set { defaults.set(newValue, forKey: "ai.sendPicture") }
    }

    /// true = the AI's title and one-line note appear on the canvas for a few seconds.
    var showNotes: Bool {
        get { defaults.object(forKey: "ai.showNotes") == nil ? true : defaults.bool(forKey: "ai.showNotes") }
        set { defaults.set(newValue, forKey: "ai.showNotes") }
    }

    /// How long one AI "piece" lasts before the AI is asked for the next one.
    var pieceSeconds: Int {
        get {
            let saved = defaults.integer(forKey: "ai.pieceSeconds")
            return saved >= 30 ? min(saved, 900) : Config.aiPieceSeconds
        }
        set { defaults.set(newValue, forKey: "ai.pieceSeconds") }
    }

    // MARK: Keys

    /// The AIs that have a key, in the order they will be tried.
    var order: [AIProvider] {
        let wanted: [AIProvider] = first == .openai ? [.openai, .gemini] : [.gemini, .openai]
        return wanted.filter { !key($0).isEmpty }
    }

    func key(_ provider: AIProvider) -> String {
        loadKeys()[provider.rawValue] ?? ""
    }

    /// Saves both keys (an empty string removes that key). Returns false if the Keychain refused.
    @discardableResult
    func setKeys(gemini: String, openai: String) -> Bool {
        var keys: [String: String] = [:]
        if !gemini.isEmpty { keys[AIProvider.gemini.rawValue] = gemini }
        if !openai.isEmpty { keys[AIProvider.openai.rawValue] = openai }
        return saveKeys(keys)
    }

    /// Only used by the automatic tests: keeps the keys in a file instead of the Keychain.
    private var testFile: URL? {
        guard let path = ProcessInfo.processInfo.environment["KEYCANVAS_KEYS_FILE"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    private func loadKeys() -> [String: String] {
        if let cached = cachedKeys { return cached }
        var found: [String: String] = [:]
        if let file = testFile {
            if let data = try? Data(contentsOf: file),
               let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                found = parsed
            }
        } else {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            if status == errSecSuccess, let data = item as? Data,
               let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: String] {
                found = parsed
            } else if status != errSecItemNotFound, status != errSecSuccess {
                keyProblem = "The Mac's Keychain did not allow access to the saved keys (code \(status)). Enter them again."
                return found            // not remembered, so it is tried again next time
            }
        }
        keyProblem = nil
        cachedKeys = found
        return found
    }

    private func saveKeys(_ keys: [String: String]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: keys) else { return false }
        if let file = testFile {
            do {
                try data.write(to: file, options: .atomic)
            } catch {
                keyProblem = "Could not save the keys."
                return false
            }
        } else {
            let match: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
            ]
            var status: OSStatus
            if keys.isEmpty {
                status = SecItemDelete(match as CFDictionary)
                if status == errSecItemNotFound { status = errSecSuccess }
            } else {
                status = SecItemUpdate(match as CFDictionary, [kSecValueData as String: data] as CFDictionary)
                if status == errSecItemNotFound {
                    var add = match
                    add[kSecValueData as String] = data
                    add[kSecAttrLabel as String] = "KeyCanvas API keys"
                    status = SecItemAdd(add as CFDictionary, nil)
                }
            }
            if status != errSecSuccess {
                keyProblem = "The Mac's Keychain refused to save the keys (code \(status))."
                return false
            }
        }
        keyProblem = nil
        cachedKeys = keys
        return true
    }
}
