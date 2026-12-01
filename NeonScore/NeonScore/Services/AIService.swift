import Foundation
import Security

/// Tiny secret store: Keychain first, UserDefaults as a fallback for sideloaded builds where the keychain is unavailable.
enum Secrets {
    static func set(_ value: String, for key: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        UserDefaults.standard.removeObject(forKey: "secret_" + key)
        guard !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            UserDefaults.standard.set(value, forKey: "secret_" + key)
        }
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, let s = String(data: d, encoding: .utf8) {
            return s
        }
        return UserDefaults.standard.string(forKey: "secret_" + key)
    }
}

enum AIError: LocalizedError {
    case noKey, http(Int, String), empty, failed(String)
    var errorDescription: String? {
        switch self {
        case .noKey: return "The AI key is missing. Add one in the Parlay tab (key icon)."
        case .http(let code, let msg): return code == 401 ? "The API key was rejected. Check it and try again." : "AI request failed (\(code)). \(msg)"
        case .empty: return "The AI returned an empty answer."
        case .failed(let log): return "The AI couldn't answer.\n" + log
        }
    }
}

/// Runs the parlay analyst on Claude. The key ships inside the app (ai_key.txt); a key pasted in the app overrides it.
enum AIService {
    static let keyName = "anthropicKey"
    static var key: String {
        let saved = (Secrets.get(keyName) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.isEmpty ? BuiltInKeys.claude : saved
    }
    static var hasKey: Bool { !key.isEmpty }
    static var model: String { UserDefaults.standard.string(forKey: "aiModel") ?? "claude-sonnet-5-5" }

    static func ask(system: String, prompt: String, maxTokens: Int = 700) async throws -> String {
        guard hasKey, let url = URL(string: "https://api.anthropic.com/v1/messages") else { throw AIError.noKey }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": model, "max_tokens": maxTokens, "system": system,
            "messages": [["role": "user", "content": prompt]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = JSON(try? JSONSerialization.jsonObject(with: data))
        guard code == 200 else { throw AIError.http(code, json["error"]["message"].string ?? "") }
        // Skip any "thinking" blocks; keep only the text.
        let text = json["content"].array.compactMap { $0["text"].string }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AIError.empty }
        return text
    }
}
