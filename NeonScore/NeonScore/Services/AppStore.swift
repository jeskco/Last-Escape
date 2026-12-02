import Foundation
import SwiftUI
import BackgroundTasks

@MainActor
final class AppStore: ObservableObject {
    @Published var sport: Sport = .nba
    @Published var date: Date = Date()
    @Published var matches: [Match] = []
    @Published var nextEvents: [CalendarEvent] = []
    @Published var loading = false
    /// True while a different day is loading and the previous day is still on screen.
    @Published var switching = false
    @Published var usingDemo = false
    @Published var teamDirectory: [String: TeamInfo] = [:]     // "sport:teamId" -> team

    @Published var favoriteTeams: Set<String> = [] { didSet { save() } }       // "sport:teamId"
    @Published var favoriteMatches: Set<String> = [] { didSet { save() } }     // "sport:matchId"
    @Published var favoriteMatchSnapshots: [String: Match] = [:] { didSet { saveSnapshots() } }

    static let shared = AppStore()

    private var cache: [String: [Match]] = [:]
    private func cacheKey(_ s: Sport, _ d: Date) -> String { "\(s.rawValue)|\(Int(Calendar.current.startOfDay(for: d).timeIntervalSince1970))" }
    private var timer: Timer?
    private let defaults = UserDefaults.standard

    init() {
        favoriteTeams = Set(defaults.stringArray(forKey: "favTeams") ?? [])
        favoriteMatches = Set(defaults.stringArray(forKey: "favMatches") ?? [])
        if let data = defaults.data(forKey: "favSnapshots"),
           let decoded = try? JSONDecoder().decode([String: Match].self, from: data) {
            favoriteMatchSnapshots = decoded
        }
        Task { await load() }
        timer = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                await self.pollFavorites()
                guard Calendar.current.isDateInToday(self.date) else { return }
                await self.load(silent: true)
            }
        }
    }

    /// Loads every team once so Favorites can show followed teams with logos and names.
    func loadTeamDirectory() async {
        guard teamDirectory.isEmpty else { return }
        var all: [String: TeamInfo] = [:]
        for sport in Sport.allCases where sport.hasTeams {
            for t in (try? await ESPNService.shared.teams(sport)) ?? [] { all[t.id] = t }
        }
        teamDirectory = all
    }

    private func saveSnapshots() {
        if let data = try? JSONEncoder().encode(favoriteMatchSnapshots) { defaults.set(data, forKey: "favSnapshots") }
    }

    /// Refreshes every starred game, updates its Live Activity and sends score notifications.
    func pollFavorites() async {
        for (key, old) in favoriteMatchSnapshots {
            guard old.state != .finished || old.start.map({ Date().timeIntervalSince($0) < 6 * 3600 }) == true else { continue }
            guard let fresh = try? await ESPNService.shared.refreshed(old) else { continue }
            favoriteMatchSnapshots[key] = fresh
            if old.state != .live && fresh.state == .live { Sfx.play(.start) }
            else if old.state != .finished && fresh.state == .finished { Sfx.play(.buzzer) }
            else if old.home.score != fresh.home.score || old.away.score != fresh.away.score { Sfx.score(fresh.sport); Haptic.success() }
            await LiveActivityManager.shared.update(fresh)
            Notifier.notifyChange(old: old, new: fresh)
        }
    }

    private func save() {
        defaults.set(Array(favoriteTeams), forKey: "favTeams")
        defaults.set(Array(favoriteMatches), forKey: "favMatches")
    }

    func load(silent: Bool = false) async {
        if !silent { loading = true }
        defer { loading = false; switching = false }
        let requested = sport, day = date
        do {
            let result = try await ESPNService.shared.scoreboard(requested, date: day)
            guard requested == sport, Calendar.current.isDate(day, inSameDayAs: date) else { return }
            let sorted = Self.sorted(result)
            cache[cacheKey(requested, day)] = sorted
            withAnimation(.easeInOut(duration: 0.3)) { matches = sorted }
            usingDemo = false
            if requested.isTennis && sorted.isEmpty {
                let next = await ESPNService.shared.upcomingEvents(requested)
                if requested == sport { nextEvents = next }
            } else if !nextEvents.isEmpty { nextEvents = [] }
        } catch {
            guard requested == sport else { return }
            matches = Self.sorted(DemoData.matches(for: requested, date: day))
            usingDemo = true
        }
    }

    static func sorted(_ list: [Match]) -> [Match] {
        list.sorted {
            if $0.state != $1.state { return $0.state.rawValue < $1.state.rawValue }
            return ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture)
        }
    }

    /// Switching sport or day shows the cached list instantly (if any) and refreshes quietly behind it.
    func select(_ s: Sport) {
        sport = s
        let hit = cache[cacheKey(s, date)]
        matches = hit ?? []
        Task { await load(silent: hit != nil) }
    }
    func select(date d: Date) {
        date = d
        let hit = cache[cacheKey(sport, d)]
        // Keep the old day on screen (dimmed) until the new one is ready, then crossfade.
        withAnimation(.easeInOut(duration: 0.25)) { if let hit { matches = hit } else { switching = true } }
        Task { await load(silent: true) }
    }

    // MARK: Favorites
    func key(_ m: Match) -> String { "\(m.sport.rawValue):\(m.id)" }
    func isFavorite(_ m: Match) -> Bool { favoriteMatches.contains(key(m)) }
    func toggle(_ m: Match) {
        let k = key(m)
        if favoriteMatches.contains(k) {
            favoriteMatches.remove(k); favoriteMatchSnapshots[k] = nil
            LiveActivityManager.shared.stop(m.id); Notifier.cancelStart(m)
        } else {
            favoriteMatches.insert(k); favoriteMatchSnapshots[k] = m
            Sfx.play(.star); Haptic.success()
            Notifier.requestAuthorization()
            if m.state != .finished { Task { await LiveActivityManager.shared.start(m) } }
            Notifier.scheduleStart(m)
        }
    }
    func isFavorite(_ t: TeamInfo) -> Bool { favoriteTeams.contains(t.id) }
    func toggle(_ t: TeamInfo) {
        if favoriteTeams.contains(t.id) { favoriteTeams.remove(t.id) } else { favoriteTeams.insert(t.id); Sfx.play(.star); Haptic.success() }
    }
    func involvesFavorite(_ m: Match) -> Bool {
        favoriteTeams.contains("\(m.sport.rawValue):\(m.home.id)") || favoriteTeams.contains("\(m.sport.rawValue):\(m.away.id)") || isFavorite(m)
    }
}
