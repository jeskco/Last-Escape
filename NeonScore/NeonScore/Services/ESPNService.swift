import Foundation

enum ESPNError: Error { case badResponse }

/// Thin client for ESPN's public (unofficial) JSON feeds.
struct ESPNService {
    static let shared = ESPNService()
    private let base = "https://site.api.espn.com/apis"
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private func fetch(_ urlString: String) async throws -> JSON {
        guard let url = URL(string: urlString) else { throw ESPNError.badResponse }
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) else { throw ESPNError.badResponse }
        return JSON(obj)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    func scoreboard(_ sport: Sport, date: Date) async throws -> [Match] {
        let day = Self.dayFormatter.string(from: date)
        let json = try await fetch("\(base)/site/v2/sports/\(sport.path)/scoreboard?dates=\(day)&limit=200")
        return MatchParser.scoreboard(json, sport: sport)
    }

    /// Fresh copy of one game (score, clock, field situation) from the scoreboard.
    func refreshed(_ match: Match) async throws -> Match? {
        let list = try await scoreboard(match.sport, date: match.start ?? Date())
        return list.first { $0.id == match.id }
    }

    func detail(for match: Match) async throws -> MatchDetail {
        let json = try await fetch("\(base)/site/v2/sports/\(match.sport.path)/summary?event=\(match.id)")
        var d = MatchDetail()

        // Team stats (home/away aligned by team id, falling back to order).
        let teams = json["boxscore"]["teams"].array
        if teams.count >= 2 {
            func stats(_ t: JSON) -> [(String, String)] {
                t["statistics"].array.compactMap { s in
                    guard let label = s["label"].string ?? s["name"].string,
                          let value = s["displayValue"].string else { return nil }
                    return (label, value)
                }
            }
            let homeTeam = teams.first { $0["homeAway"].string == "home" } ?? teams[1]
            let awayTeam = teams.first { $0["homeAway"].string == "away" } ?? teams[0]
            let home = stats(homeTeam), away = Dictionary(stats(awayTeam), uniquingKeysWith: { a, _ in a })
            d.stats = home.map { StatLine(label: $0.0, home: $0.1, away: away[$0.0] ?? "—") }
        }

        // Player tables.
        for teamBlock in json["boxscore"]["players"].array {
            let teamName = teamBlock["team"]["displayName"].string ?? ""
            for stat in teamBlock["statistics"].array {
                let labels = stat["labels"].array.compactMap { $0.string }
                let rows: [[String]] = stat["athletes"].array.compactMap { a in
                    guard let name = a["athlete"]["displayName"].string else { return nil }
                    return [name] + a["stats"].array.map { $0.string ?? "" }
                }
                guard !labels.isEmpty, !rows.isEmpty else { continue }
                let kind = stat["name"].string ?? stat["type"].string ?? ""
                d.players.append(PlayerTable(title: kind.isEmpty ? teamName : "\(teamName) · \(kind.capitalized)",
                                             labels: labels, rows: rows))
            }
        }

        // Key plays.
        let scoring = json["scoringPlays"].array
        let source = scoring.isEmpty ? Array(json["plays"].array.suffix(60).reversed()) : scoring
        d.plays = source.compactMap { p in
            guard let text = p["text"].string ?? p["shortText"].string else { return nil }
            let clock = p["clock"]["displayValue"].string ?? ""
            let period = p["period"]["displayValue"].string ?? p["period"]["number"].string ?? ""
            let time = [period, clock].filter { !$0.isEmpty }.joined(separator: " ")
            return PlayItem(time: time, text: text, scoring: p["scoringPlay"].bool ?? !scoring.isEmpty)
        }

        let pick = json["pickcenter"][0]
        d.odds = pick["details"].string
        d.overUnder = pick["overUnder"].string
        d.venue = json["gameInfo"]["venue"]["fullName"].string
        d.attendance = json["gameInfo"]["attendance"].string

        // Win probability (home team's chance after each play), thinned to at most ~120 points.
        var wp = json["winprobability"].array.compactMap { $0["homeWinPercentage"].double }
        if let top = wp.max(), top > 1.0 { wp = wp.map { $0 / 100 } }
        if wp.count > 120 {
            let step = Double(wp.count) / 120
            wp = (0..<120).map { wp[min(wp.count - 1, Int(Double($0) * step))] }
        }
        d.winProb = wp

        // Top performers, aligned by category so both teams share one row.
        var order: [String] = []
        var labels: [String: String] = [:]
        var byTeam: [String: [String: LeaderStat]] = [:]
        for t in json["leaders"].array {
            let tid = t["team"]["id"].string ?? ""
            for cat in t["leaders"].array {
                let key = cat["name"].string ?? cat["displayName"].string ?? ""
                let item = cat["leaders"][0]
                let who = item["athlete"]
                guard !key.isEmpty, let nm = who["displayName"].string ?? who["shortName"].string,
                      let value = item["displayValue"].string else { continue }
                if !order.contains(key) { order.append(key); labels[key] = cat["displayName"].string ?? key }
                let shot = who["headshot"]
                byTeam[tid, default: [:]][key] = LeaderStat(label: labels[key] ?? key, name: nm, value: value,
                                                            headshot: shot.url ?? shot["href"].url,
                                                            position: who["position"]["abbreviation"].string)
            }
        }
        d.leaders = order.map { LeaderRow(id: $0, label: labels[$0] ?? $0, away: byTeam[match.away.id]?[$0], home: byTeam[match.home.id]?[$0]) }

        d.injuries = json["injuries"].array.compactMap { g in
            let items: [InjuryItem] = Array(g["injuries"].array.prefix(8)).map { i in
                InjuryItem(name: i["athlete"]["displayName"].string ?? "—",
                           pos: i["athlete"]["position"]["abbreviation"].string ?? "",
                           status: i["status"].string ?? i["type"]["description"].string ?? "",
                           note: i["details"]["type"].string ?? i["shortComment"].string ?? "")
            }
            guard !items.isEmpty else { return nil }
            return InjuryGroup(id: g["team"]["id"].string ?? UUID().uuidString,
                               team: g["team"]["abbreviation"].string ?? g["team"]["displayName"].string ?? "", items: items)
        }

        d.form = json["lastFiveGames"].array.compactMap { g in
            let results: [FormResult] = g["events"].array.map { e in
                let text = [e["atVs"].string, e["opponent"]["abbreviation"].string, e["score"].string]
                    .compactMap { $0 }.joined(separator: " ")
                return FormResult(result: e["gameResult"].string ?? "", text: text)
            }
            guard !results.isEmpty else { return nil }
            return FormGroup(id: g["team"]["id"].string ?? UUID().uuidString,
                             team: g["team"]["abbreviation"].string ?? g["team"]["displayName"].string ?? "", results: results)
        }

        d.series = json["seasonseries"][0]["summary"].string
        d.recapTitle = json["article"]["headline"].string
        d.recapText = json["article"]["description"].string
        return d
    }

    // MARK: Team pages

    func teamPage(_ team: TeamInfo) async throws -> TeamPage {
        var page = TeamPage()
        let info = try await fetch("\(base)/site/v2/sports/\(team.sport.path)/teams/\(team.teamId)")
        let t = info["team"]
        page.name = t["displayName"].string ?? team.name
        page.record = t["record"]["items"][0]["summary"].string ?? ""
        page.standing = t["standingSummary"].string ?? ""
        page.venue = t["franchise"]["venue"]["fullName"].string ?? ""
        page.colorHex = t["color"].string

        if let sched = try? await fetch("\(base)/site/v2/sports/\(team.sport.path)/teams/\(team.teamId)/schedule") {
            for event in sched["events"].array {
                if let m = MatchParser.parse(comp: event["competitions"][0], event: event, sport: team.sport, group: "Schedule") {
                    page.games.append(m)
                }
            }
        }

        if let roster = try? await fetch("\(base)/site/v2/sports/\(team.sport.path)/teams/\(team.teamId)/roster") {
            func player(_ a: JSON) -> RosterPlayer? {
                guard let name = a["displayName"].string ?? a["fullName"].string else { return nil }
                let bits = [a["displayHeight"].string, a["displayWeight"].string, a["age"].string.map { "\($0) yrs" }].compactMap { $0 }
                let shot = a["headshot"]
                return RosterPlayer(id: a["id"].string ?? name, name: name, jersey: a["jersey"].string ?? "",
                                    pos: a["position"]["abbreviation"].string ?? "",
                                    headshot: shot.url ?? shot["href"].url, detail: bits.joined(separator: " · "))
            }
            let entries = roster["athletes"].array
            if entries.first?["items"].exists == true {
                for group in entries {
                    let players = group["items"].array.compactMap { player($0) }
                    if !players.isEmpty { page.roster.append(RosterGroup(title: (group["position"].string ?? "Players").capitalized, players: players)) }
                }
            } else {
                let players = entries.compactMap { player($0) }
                if !players.isEmpty { page.roster.append(RosterGroup(title: "Roster", players: players)) }
            }
        }
        return page
    }

    func standings(_ sport: Sport) async throws -> [StandingGroup] {
        if sport.isTennis { return try await rankings(sport) }
        let json = try await fetch("\(base)/v2/sports/\(sport.path)/standings")
        let wanted: [(String, String)]
        switch sport {
        case .nba: wanted = [("wins", "W"), ("losses", "L"), ("winPercent", "PCT"), ("gamesBehind", "GB"), ("streak", "STRK")]
        case .nfl: wanted = [("wins", "W"), ("losses", "L"), ("ties", "T"), ("winPercent", "PCT"), ("pointDifferential", "DIFF")]
        case .mlb: wanted = [("wins", "W"), ("losses", "L"), ("winPercent", "PCT"), ("gamesBehind", "GB"), ("streak", "STRK")]
        default:   wanted = [("wins", "W"), ("losses", "L"), ("otLosses", "OTL"), ("points", "PTS"), ("streak", "STRK")]
        }
        var groups: [StandingGroup] = []
        func build(name: String, node: JSON) {
            let entries = node["standings"]["entries"].array
            guard !entries.isEmpty else { return }
            let present = wanted.filter { key, _ in entries.contains { e in e["stats"].array.contains { $0["name"].string == key } } }
            var rows: [(Double, StandingRow)] = entries.enumerated().map { i, e in
                let team = e["team"]
                var map: [String: String] = [:]
                var sortKey = 0.0
                for s in e["stats"].array {
                    if let n = s["name"].string { map[n] = s["displayValue"].string ?? "" }
                    if s["name"].string == "winPercent" || (sport == .nhl && s["name"].string == "points") {
                        sortKey = s["value"].double ?? sortKey
                    }
                }
                let name = team["displayName"].string ?? "—"
                return (sortKey, StandingRow(id: team["id"].string ?? "\(name)\(i)", rank: 0, name: name,
                                              short: team["abbreviation"].string ?? "",
                                              logo: team["logos"][0]["href"].url ?? team["logo"].url,
                                              values: present.map { map[$0.0] ?? "—" }))
            }
            rows.sort { $0.0 > $1.0 }
            let ranked = rows.enumerated().map { i, pair -> StandingRow in var r = pair.1; r.rank = i + 1; return r }
            groups.append(StandingGroup(name: name, columns: present.map { $0.1 }, rows: ranked))
        }
        let children = json["children"].array
        if children.isEmpty { build(name: sport.title, node: json) }
        for child in children {
            if child["children"].array.isEmpty {
                build(name: child["name"].string ?? "Standings", node: child)
            } else {
                for sub in child["children"].array {
                    build(name: sub["name"].string ?? "Standings", node: sub)
                }
            }
        }
        return groups
    }

    private func rankings(_ sport: Sport) async throws -> [StandingGroup] {
        let json = try await fetch("\(base)/site/v2/sports/\(sport.path)/rankings")
        var groups: [StandingGroup] = []
        for ranking in json["rankings"].array {
            let rows: [StandingRow] = ranking["ranks"].array.enumerated().map { i, r in
                let a = r["athlete"]
                return StandingRow(id: a["id"].string ?? "\(i)", rank: r["current"].int ?? i + 1,
                                   name: a["displayName"].string ?? "—", short: a["shortName"].string ?? "",
                                   logo: a["flag"]["href"].url,
                                   values: [r["points"].string ?? "—"])
            }
            if !rows.isEmpty {
                groups.append(StandingGroup(name: ranking["name"].string ?? "\(sport.title) Rankings", columns: ["PTS"], rows: rows))
            }
        }
        return groups
    }

    func news(_ sport: Sport) async throws -> [Article] {
        let json = try await fetch("\(base)/site/v2/sports/\(sport.path)/news?limit=30")
        return json["articles"].array.compactMap { a in
            guard let headline = a["headline"].string else { return nil }
            return Article(id: a["id"].string ?? headline, headline: headline,
                           summary: a["description"].string ?? "",
                           image: a["images"][0]["url"].url,
                           link: a["links"]["web"]["href"].url,
                           published: MatchParser.parseDate(a["published"].string),
                           type: a["type"].string,
                           videoURL: Self.videoURL(in: a["video"][0]) ?? Self.videoURL(in: a),
                           apiURL: a["links"]["api"]["news"]["href"].url)
        }
    }

    /// Finds a playable stream (mp4 / m3u8) inside an ESPN video or article object.
    static func videoURL(in v: JSON) -> URL? {
        let candidates: [JSON] = [
            v["links"]["source"]["HD"]["href"], v["links"]["source"]["full"]["href"],
            v["links"]["source"]["href"], v["links"]["mobile"]["source"]["href"],
            v["links"]["mobile"]["href"], v["links"]["hls"]["href"], v["source"]["href"]
        ]
        for c in candidates {
            if let u = c.url, u.absoluteString.contains(".mp4") || u.absoluteString.contains(".m3u8") { return u }
        }
        return nil
    }

    /// Full story text, photos and video for the in-app reader.
    func articleContent(_ article: Article) async throws -> ArticleContent {
        let urlString = article.apiURL?.absoluteString ?? "https://content.core.api.espn.com/v1/sports/news/\(article.id)"
        let json = try await fetch(urlString)
        var item = json["headlines"][0]
        if !item.exists { item = json["articles"][0] }
        if !item.exists { item = json }

        var content = ArticleContent()
        content.byline = item["byline"].string

        var videos: [ArticleVideo] = []
        for v in item["video"].array {
            if let u = Self.videoURL(in: v) {
                videos.append(ArticleVideo(url: u, title: v["headline"].string ?? v["title"].string, poster: v["thumbnail"].url))
            }
        }
        if let u = article.videoURL, !videos.contains(where: { $0.url == u }) {
            videos.insert(ArticleVideo(url: u, title: article.headline, poster: article.image), at: 0)
        }
        content.videos = videos

        var blocks = HTMLText.blocks(from: item["story"].string ?? "")
        // Weave the article's extra photos between paragraphs.
        let photos: [(URL, String?)] = item["images"].array.dropFirst().compactMap { i in
            guard let u = i["url"].url else { return nil }
            return (u, i["caption"].string)
        }
        var out: [ArticleBlock] = []
        var photoIndex = 0
        var paragraphs = 0
        for b in blocks {
            out.append(b)
            if case .text = b {
                paragraphs += 1
                if paragraphs % 4 == 0, photoIndex < photos.count {
                    out.append(.image(1000 + photoIndex, photos[photoIndex].0, photos[photoIndex].1))
                    photoIndex += 1
                }
            }
        }
        blocks = out.enumerated().map { idx, b in
            switch b {
            case .text(_, let t): return .text(idx, t)
            case .heading(_, let t): return .heading(idx, t)
            case .quote(_, let t): return .quote(idx, t)
            case .image(_, let u, let c): return .image(idx, u, c)
            }
        }
        content.blocks = blocks
        return content
    }

    func teams(_ sport: Sport) async throws -> [TeamInfo] {
        guard sport.hasTeams else { return [] }
        let json = try await fetch("\(base)/site/v2/sports/\(sport.path)/teams?limit=100")
        return json["sports"][0]["leagues"][0]["teams"].array.compactMap { t in
            let team = t["team"]
            guard let id = team["id"].string, let name = team["displayName"].string else { return nil }
            return TeamInfo(sport: sport, teamId: id, name: name,
                            short: team["abbreviation"].string ?? "",
                            logo: team["logos"][0]["href"].url)
        }
    }
}
