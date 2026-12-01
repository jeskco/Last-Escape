import SwiftUI

/// Finds a Kalshi prop's player in ESPN's database once, then remembers the photo and recent games.
actor PlayerCache {
    static let shared = PlayerCache()

    struct Entry {
        var info: PlayerInfo?
        var labels: [String] = []
        var rows: [GameLogRow] = []
    }

    private var cache: [String: Entry] = [:]
    private var inflight: [String: Task<Entry, Never>] = [:]

    func entry(name: String, sport: Sport) async -> Entry {
        let key = "\(sport.rawValue)|\(name.lowercased())"
        if let hit = cache[key] { return hit }
        if let running = inflight[key] { return await running.value }
        let task = Task<Entry, Never> {
            do {
                let list = try await ESPNService.shared.searchPlayers(name)
                let lower = name.lowercased()
                guard let info = list.first(where: { $0.sport == sport && $0.name.lowercased() == lower })
                        ?? list.first(where: { $0.sport == sport }) else { return Entry() }
                if let log = try? await ESPNService.shared.recentGames(info) {
                    return Entry(info: info, labels: log.labels, rows: log.rows)
                }
                return Entry(info: info)
            } catch {
                return Entry(info: nil, labels: [], rows: [])
            }
        }
        inflight[key] = task
        let result = await task.value
        inflight[key] = nil
        if result.info != nil { cache[key] = result }      // don't remember failures
        return result
    }
}

/// Round player photo for any name Kalshi gives us.
struct PlayerAvatar: View {
    let name: String
    let sport: Sport
    var size: CGFloat = 48
    @State private var info: PlayerInfo?

    var body: some View {
        Headshot(url: info?.headshot, name: name, size: size)
            .task(id: name) { info = await PlayerCache.shared.entry(name: name, sport: sport).info }
    }
}
