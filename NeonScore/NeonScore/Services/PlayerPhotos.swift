import SwiftUI

/// Finds a working photo for a player: ESPN's image server by athlete id first, then the player's Wikipedia portrait.
actor PlayerPhotos {
    static let shared = PlayerPhotos()
    private var found: [String: URL] = [:]
    private var missed: Set<String> = []

    func url(name: String, espnId: String?, sport: Sport) async -> URL? {
        let key = "\(sport.rawValue)|\(name.lowercased())|\(espnId ?? "")"
        if let hit = found[key] { return hit }
        if missed.contains(key) { return nil }
        if let id = espnId, !id.isEmpty, id.allSatisfy(\.isNumber), let u = PlayerInfo.headshotURL(sport, id), await Self.imageExists(u) {
            found[key] = u; return u
        }
        if let w = await wikipedia(name) { found[key] = w; return w }
        missed.insert(key)
        return nil
    }

    func wikipedia(_ name: String) async -> URL? {
        let key = "wiki|" + name.lowercased()
        if let hit = found[key] { return hit }
        if missed.contains(key) { return nil }
        let title = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_")
        guard let enc = title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://en.wikipedia.org/api/rest_v1/page/summary/\(enc)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("NeonScore/1.0 (iOS scores app)", forHTTPHeaderField: "User-Agent")
        if let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (obj["type"] as? String) == "standard" {
            let desc = ((obj["description"] as? String) ?? "").lowercased()
            let ok = ["player", "tennis", "athlete", "baseball", "basketball", "football", "hockey"].contains { desc.contains($0) }
            if ok, let s = (obj["thumbnail"] as? [String: Any])?["source"] as? String, let u = URL(string: s) {
                found[key] = u; return u
            }
        }
        missed.insert(key)
        return nil
    }

    private static func imageExists(_ url: URL) async -> Bool {
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 6
        guard let (_, resp) = try? await URLSession.shared.data(for: req), let h = resp as? HTTPURLResponse else { return false }
        return h.statusCode == 200 && (h.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased().contains("image")
    }
}

/// A tennis player's round photo with their country flag on the corner.
struct PlayerPhoto: View {
    let name: String
    var id: String? = nil
    let sport: Sport
    var size: CGFloat = 44
    var flag: URL? = nil
    @State private var url: URL?

    var body: some View {
        Headshot(url: url, name: name, size: size)
            .overlay(alignment: .bottomTrailing) {
                if let flag {
                    AsyncImage(url: flag) { ph in
                        if let img = ph.image { img.resizable().scaledToFill() } else { Color.clear }
                    }
                    .frame(width: size * 0.38, height: size * 0.27)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.black.opacity(0.4), lineWidth: 0.5))
                    .offset(x: size * 0.05, y: size * 0.04)
                }
            }
            .task(id: name + (id ?? "")) { url = await PlayerPhotos.shared.url(name: name, espnId: id, sport: sport) }
    }
}

/// Used by `Headshot` when its image fails to load.
struct WikiPhoto: View {
    let name: String
    let initials: String
    var size: CGFloat
    @State private var url: URL?
    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { ph in
                    if let img = ph.image { img.resizable().scaledToFill() } else { initialsView }
                }
            } else { initialsView }
        }
        .task(id: name) { url = await PlayerPhotos.shared.wikipedia(name) }
    }
    private var initialsView: some View {
        Text(initials).font(NF.label(size * 0.34, .heavy)).foregroundStyle(Neon.cyan)
    }
}
