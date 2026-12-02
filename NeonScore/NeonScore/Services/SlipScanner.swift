import SwiftUI
import UIKit

/// One pick read off a photo of a bet slip.
struct SlipPick: Identifiable, Hashable {
    let id = UUID()
    var sport: String
    var game: String
    var label: String
    var stat: String
    var odds: String?
    var chance: Double
    var oddsKnown: Bool

    /// Builds a slip leg that never touches Kalshi (one-time use).
    func makeLeg() -> ParlayLeg {
        let key = String(game.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(24))
        let gameKey = key.isEmpty ? "SLIP" : key
        let tick = "IMG-" + String(id.uuidString.prefix(8)) + (stat.isEmpty ? "" : "-" + stat)
        let note = oddsKnown ? "From your slip photo · odds \(odds ?? "")" : "From your slip photo · chance estimated by AI"
        return ParlayLeg(ticker: tick, eventTicker: "IMG-" + gameKey, eventTitle: game.isEmpty ? "Imported pick" : game,
                         marketTitle: note, pickLabel: label, yes: true, sport: sport,
                         entryProb: chance, entryCost: chance, probNow: chance, status: "active", result: nil, custom: true)
    }
}

enum SlipScanner {
    struct Result { var picks: [SlipPick]; var stake: Double? }

    private static let system = """
    You read photos and screenshots of sports bet slips and parlays (any sportsbook or prediction market). Extract EVERY individual pick (leg). \
    Reply with ONLY compact JSON, no markdown, in exactly this shape:
    {"stake":number or null,"legs":[{"sport":"nba"|"nfl"|"mlb"|"nhl"|"atp"|"wta"|"other","game":"Away vs Home or empty","label":"short pick text","stat":"PTS"|"REB"|"AST"|"3PT"|"G"|"","odds":"-110" or null,"chance":0.0-1.0}]}
    Rules: for player props write label as "Player Name: Over 24.5 Points" (or Under, or "25+ Points"). For team picks write e.g. "Lakers -3.5", "Celtics ML", "Over 221.5 total". \
    Use "stat" only for player props. "odds" is the American odds for that single leg exactly as printed, or null if not shown. \
    "chance" is your honest estimate (0 to 1) that the leg hits, using the odds if shown (convert them) or general knowledge otherwise. \
    Never invent legs that are not on the slip. If the image is not a bet slip, return {"stake":null,"legs":[]}.
    """

    static func scan(_ image: UIImage) async throws -> Result {
        guard let jpeg = prepared(image) else { throw AIError.failed("Couldn't read that photo.") }
        let text = try await AIService.askVision(system: system, prompt: "Extract every pick from this slip.", jpeg: jpeg, maxTokens: 1500)
        guard let s = text.firstIndex(of: "{"), let e = text.lastIndex(of: "}"),
              let data = String(text[s...e]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError.empty }
        let stake = (obj["stake"] as? Double) ?? (obj["stake"] as? Int).map(Double.init)
        let raw = (obj["legs"] as? [[String: Any]]) ?? []
        let picks: [SlipPick] = raw.compactMap { d in
            guard let label = (d["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
            var sport = ((d["sport"] as? String) ?? "other").lowercased()
            if Sport(rawValue: sport) == nil { sport = "other" }
            let odds = (d["odds"] as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            let fromOdds = odds.flatMap(implied)
            let est = (d["chance"] as? Double) ?? (d["chance"] as? Int).map(Double.init) ?? 0.5
            let chance = min(0.97, max(0.03, fromOdds ?? est))
            let stat = ((d["stat"] as? String) ?? "").uppercased()
            return SlipPick(sport: sport, game: (d["game"] as? String) ?? "", label: label,
                            stat: ["PTS", "REB", "AST", "3PT", "G"].contains(stat) ? stat : "",
                            odds: odds, chance: chance, oddsKnown: fromOdds != nil)
        }
        return Result(picks: picks, stake: stake)
    }

    /// American odds ("-110", "+150") to implied probability.
    static func implied(_ s: String) -> Double? {
        let t = s.replacingOccurrences(of: "−", with: "-").filter { "+-0123456789".contains($0) }
        guard let v = Double(t), abs(v) >= 100 else { return nil }
        return v < 0 ? -v / (-v + 100) : 100 / (v + 100)
    }

    /// Shrinks the photo so the upload is small and fast.
    private static func prepared(_ img: UIImage) -> Data? {
        let maxSide: CGFloat = 1600
        let scale = min(1, maxSide / max(img.size.width, img.size.height))
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        let out = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        return out.jpegData(compressionQuality: 0.75)
    }
}

extension AIService {
    /// Same as `ask`, with one image attached.
    static func askVision(system: String, prompt: String, jpeg: Data, maxTokens: Int = 1200) async throws -> String {
        guard hasKey, let url = URL(string: "https://api.anthropic.com/v1/messages") else { throw AIError.noKey }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let content: [[String: Any]] = [
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]],
            ["type": "text", "text": prompt]
        ]
        let body: [String: Any] = ["model": model, "max_tokens": maxTokens, "system": system,
                                   "messages": [["role": "user", "content": content]]]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = JSON(try? JSONSerialization.jsonObject(with: data))
        guard code == 200 else { throw AIError.http(code, json["error"]["message"].string ?? "") }
        let text = json["content"].array.compactMap { $0["text"].string }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AIError.empty }
        return text
    }
}
