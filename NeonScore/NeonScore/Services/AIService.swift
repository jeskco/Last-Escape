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
        case .noKey: return "Add an AI key (Gemini is free) to get written analysis."
        case .http(let code, let msg): return code == 401 ? "The API key was rejected. Check it and try again." : "AI request failed (\(code)). \(msg)"
        case .empty: return "The AI returned an empty answer."
        case .failed(let log): return "Gemini couldn't answer.\n" + log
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

    /// Tried in order; a model Google has retired (404) just moves on to the next one.
    private static var geminiModels: [String] {
        var list = ["gemini-3.8-flash", "gemini-flash-latest", "gemini-2.5-flash"]
        if let custom = UserDefaults.standard.string(forKey: "geminiModel"), !custom.isEmpty { list.insert(custom, at: 0) }
        return list
    }

    private static func askGemini(system: String, prompt: String, maxTokens: Int) async throws -> String {
        var log: [String] = []
        for model in geminiModels {
            guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent") else { continue }
            // First try with light "thinking" so 3.x models answer fast; if the model rejects the setting, retry plain.
            let thinking: [String: Any]? = model.contains("2.5") ? ["thinkingBudget": 0] : (model.contains("3") ? ["thinkingLevel": "low"] : nil)
            for useThinking in (thinking == nil ? [false] : [true, false]) {
                var cfg: [String: Any] = ["maxOutputTokens": max(maxTokens, 4096), "temperature": 0.6]
                if useThinking, let thinking { cfg["thinkingConfig"] = thinking }
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.timeoutInterval = 30
                req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
                req.setValue("application/json", forHTTPHeaderField: "content-type")
                let body: [String: Any] = [
                    "systemInstruction": ["parts": [["text": system]]],
                    "contents": [["role": "user", "parts": [["text": prompt]]]],
                    "generationConfig": cfg
                ]
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
                do {
                    let (data, resp) = try await URLSession.shared.data(for: req)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    let json = JSON(try? JSONSerialization.jsonObject(with: data))
                    let msg = json["error"]["message"].string ?? ""
                    if code == 200 {
                        let text = json["candidates"][0]["content"]["parts"].array.compactMap { $0["text"].string }.joined()
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !text.isEmpty { return text }
                        let why = json["candidates"][0]["finishReason"].string ?? json["promptFeedback"]["blockReason"].string ?? "no text"
                        log.append("\(model): empty answer (\(why))")
                        break
                    }
                    let keyProblem = (code == 400 || code == 403) && msg.lowercased().contains("key")
                    if keyProblem { throw AIError.http(401, msg) }
                    log.append("\(model): \(code) \(String(msg.prefix(140)))")
                    if code == 429 { throw AIError.failed(log.joined(separator: "\n")) }
                    if code != 400 { break }       // 400 may just be the thinking setting: retry plain; anything else: next model
                } catch let e as AIError {
                    throw e
                } catch {
                    log.append("\(model): \((error as NSError).localizedDescription)")
                    break
                }
            }
        }
        throw AIError.failed(log.joined(separator: "\n"))
    }
}
