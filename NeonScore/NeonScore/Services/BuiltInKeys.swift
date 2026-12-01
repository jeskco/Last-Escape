import Foundation

/// Optional key shipped inside the app bundle as ai_key.txt (added to the IPA after the build, never committed).
enum BuiltInKeys {
    static var gemini: String {
        guard let url = Bundle.main.url(forResource: "ai_key", withExtension: "txt"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
