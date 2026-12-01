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
    case noKey, http(Int, String), empty
    var errorDescription: String? {
        switch self {
        case .noKey: return "Add an AI key (Gemini is free) to get written analysis."
        case .http(let code, let msg): return code == 401 ? "The API key was rejected. Check it and try again." : "AI request failed (\(code)). \(msg)"
        case .empty: return "The AI returned an empty answer."
        }
    }
}

enum AIProvider: String, CaseIterable, Identifiable {
    case gemini, claude
    var id: String { rawValue }
    var title: String { self == .gemini ? "Gemini (free)" : "Claude" }
    var keyName: String { self == .gemini ? "geminiKey" : "anthropicKey" }
    var placeholder: String { self == .gemini ? "AIza… or AQ.…" : "sk-ant-…" }
    var help: String {
        self == .gemini
            ? "Free key from aistudio.google.com → Get API key. No card needed."
            : "Paid key from console.anthropic.com → API Keys."
    }
}

/// Runs the parlay analyst on the provider the user picked, with their own key stored on this device.
enum AIService {
    static var provider: AIProvider {
        get { AIProvider(rawValue: UserDefaults.standard.string(forKey: "aiProvider") ?? "") ?? .gemini }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "aiProvider") }
    }
    static func key(for p: AIProvider) -> String {
        let saved = (Secrets.get(p.keyName) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !saved.isEmpty { return saved }
        return p == .gemini ? BuiltInKeys.gemini : ""
    }
    static var key: String { key(for: provider) }
    static var hasKey: Bool { !key.isEmpty }
    static var claudeModel: String { UserDefaults.standard.string(forKey: "aiModel") ?? "claude-sonnet-5-5" }
    static var geminiModel: String { UserDefaults.standard.string(forKey: "geminiModel") ?? "gemini-2.5-flash" }

    static func ask(system: String, prompt: String, maxTokens: Int = 700) async throws -> String {
        guard hasKey else { throw AIError.noKey }
        return provider == .gemini
            ? try await askGemini(system: system, prompt: prompt, maxTokens: maxTokens)
            : try await askClaude(system: system, prompt: prompt, maxTokens: maxTokens)
    }

    private static func askClaude(system: String, prompt: String, maxTokens: Int) async throws -> String {
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else { throw AIError.noKey }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": claudeModel, "max_tokens": maxTokens, "system": system,
            "messages": [["role": "user", "content": prompt]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = JSON(try? JSONSerialization.jsonObject(with: data))
        guard code == 200 else { throw AIError.http(code, json["error"]["message"].string ?? "") }
        let text = json["content"].array.compactMap { $0["text"].string }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AIError.empty }
        return text
    }

    private static func askGemini(system: String, prompt: String, maxTokens: Int) async throws -> String {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(geminiModel):generateContent") else { throw AIError.noKey }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": ["maxOutputTokens": max(maxTokens, 900), "temperature": 0.6,
                                 "thinkingConfig": ["thinkingBudget": 0]]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = JSON(try? JSONSerialization.jsonObject(with: data))
        guard code == 200 else {
            let c = (code == 400 || code == 403) && (json["error"]["message"].string ?? "").lowercased().contains("key") ? 401 : code
            throw AIError.http(c, json["error"]["message"].string ?? "")
        }
        let text = json["candidates"][0]["content"]["parts"].array.compactMap { $0["text"].string }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AIError.empty }
        return text
    }
}
