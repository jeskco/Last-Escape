import SwiftUI
import Charts

enum DetailTab: String, CaseIterable, Identifiable {
    case overview = "Overview", stats = "Stats", players = "Players", plays = "Plays"
    var id: String { rawValue }
}

struct MatchDetailView: View {
    @EnvironmentObject var store: AppStore
    let initialMatch: Match
    var embedded = false
    @State private var live: Match?
    @State private var detail: MatchDetail?
    @State private var tab: DetailTab = .overview
    @State private var failed = false
    @State private var loading = true
    @State private var lastKey = ""
    @Namespace private var tabNS
    private var match: Match { live ?? initialMatch }

    init(match: Match, embedded: Bool = false) {
        self.initialMatch = match
        self.embedded = embedded
    }

    private var awayColor: Color { Color.team(match.away.colorHex, fallback: Neon.cyan) }
    private var homeColor: Color { Color.team(match.home.colorHex, fallback: Neon.magenta) }

    var body: some View {
        ZStack {
            if !embedded { NeonBackground(sport: match.sport) }
            ScrollView {
                VStack(spacing: 18) {
                    MatchHero(match: match)
                    tabBar
                    if loading { SkeletonList(count: 3, height: 120) }
                    else {
                        Group {
                            switch tab {
                            case .overview: overview
                            case .stats: stats
                            case .players: players
                            case .plays: plays
                            }
                        }
                        .id(tab)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                }
                .animation(.smooth(duration: 0.28), value: tab)
                .animation(.smooth(duration: 0.3), value: loading)
                .padding(.vertical, 10)
                .padding(.bottom, 30)
            }
            .contentMargins(.bottom, embedded ? 16 : 100, for: .scrollContent)
            .refreshable { await load() }
        }
        .navigationTitle(embedded ? "" : match.group)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embedded { ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    ShareLink(item: shareText) { Image(systemName: "square.and.arrow.up").foregroundStyle(Neon.cyan) }
                    Button { store.toggle(match) } label: {
                        Image(systemName: store.isFavorite(match) ? "star.fill" : "star").foregroundStyle(Neon.magenta)
                    }
                }
            } }
        }
        .task {
            await load()
            // Keep a live game moving without pulling to refresh.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard match.state == .live else { continue }
                await load()
            }
        }
    }

    private var shareText: String {
        match.state == .upcoming
            ? "\(match.away.name) at \(match.home.name) — \(match.statusText)"
            : "\(match.away.name) \(match.away.score) – \(match.home.score) \(match.home.name) (\(match.statusText))"
    }

    private func load() async {
        if let fresh = try? await ESPNService.shared.refreshed(match) {
            let key = "\(fresh.away.score)-\(fresh.home.score)-\(fresh.state.rawValue)"
            if !lastKey.isEmpty, key != lastKey, fresh.state == .live { Sfx.score(fresh.sport); Haptic.success() }
            lastKey = key
            withAnimation(.snappy) { live = fresh }
        }
        do { detail = try await ESPNService.shared.detail(for: match); failed = false }
        catch { failed = true }
        loading = false
    }

    // MARK: Tab bar

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(DetailTab.allCases) { t in
                Button {
                    Haptic.tap()
                    withAnimation(.snappy) { tab = t }
                } label: {
                    Text(t.rawValue.uppercased())
                        .font(NF.label(13, .heavy)).tracking(0.8)
                        .foregroundStyle(tab == t ? Color.black : Color.white.opacity(0.8))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background {
                            if tab == t {
                                Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "tabbg", in: tabNS)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10)))
        .padding(.horizontal, 16)
    }

    // MARK: Overview

    private var leaderRows: [LeaderRow] {
        if let rows = detail?.leaders, !rows.isEmpty { return rows }
        let away = match.away.leaders ?? [], home = match.home.leaders ?? []
        guard !away.isEmpty || !home.isEmpty else { return [] }
        var labels: [String] = []
        for l in away + home where !labels.contains(l.label) { labels.append(l.label) }
        return labels.map { lab in
            LeaderRow(id: lab, label: lab, away: away.first { $0.label == lab }, home: home.first { $0.label == lab })
        }
    }

    private var infoTiles: [(String, String, String)] {
        var out: [(String, String, String)] = []
        if let s = match.start { out.append(("calendar", "DATE", s.formatted(date: .abbreviated, time: .shortened))) }
        if let v = detail?.venue ?? match.venue, !v.isEmpty { out.append(("mappin.and.ellipse", "VENUE", v)) }
        if let b = match.broadcast, !b.isEmpty { out.append(("tv", "WATCH", b)) }
        if let o = detail?.odds ?? match.odds, !o.isEmpty { out.append(("chart.line.uptrend.xyaxis", "LINE", o)) }
        if let ou = detail?.overUnder, !ou.isEmpty { out.append(("plusminus", "OVER/UNDER", ou)) }
        if let a = detail?.attendance, !a.isEmpty { out.append(("person.3.fill", "ATTENDANCE", a)) }
        if let sr = detail?.series ?? match.note, !sr.isEmpty { out.append(("flag.checkered", "SERIES", sr)) }
        return out
    }

    private var overview: some View {
        VStack(spacing: 18) {
            if let wp = detail?.winProb, wp.count > 3 { winProbCard(wp) }
            if !leaderRows.isEmpty { leadersCard }
            if let form = detail?.form, !form.isEmpty { formCard(form) }
            infoGrid
            if let inj = detail?.injuries, !inj.isEmpty { injuriesCard(inj) }
            if let title = detail?.recapTitle, !title.isEmpty { recapCard(title) }
            if failed { Text("Detailed stats aren't available for this game yet.").font(NF.body(14)).foregroundStyle(Neon.textDim) }
        }
        .padding(.horizontal, 16)
    }

    private func winProbCard(_ points: [Double]) -> some View {
        let last = points.last ?? 0.5
        let homePct = Int((last * 100).rounded())
        return VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Win probability")
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(100 - homePct)%").font(NF.display(34, .black)).foregroundStyle(awayColor)
                    Text(match.away.short).font(NF.label(12, .bold)).foregroundStyle(Neon.textDim)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(homePct)%").font(NF.display(34, .black)).foregroundStyle(homeColor)
                    Text(match.home.short).font(NF.label(12, .bold)).foregroundStyle(Neon.textDim)
                }
            }
            Chart {
                ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                    AreaMark(x: .value("Play", i), yStart: .value("Mid", 0.5), yEnd: .value("Home", p))
                        .foregroundStyle(LinearGradient(colors: [homeColor.opacity(0.55), awayColor.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Play", i), y: .value("Home", p))
                        .foregroundStyle(Neon.cyan)
                        .interpolationMethod(.monotone)
                }
                RuleMark(y: .value("Even", 0.5)).foregroundStyle(Color.white.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .chartYScale(domain: 0...1)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 120)
        }
        .neonCard()
    }

    private var leadersCard: some View {
        VStack(spacing: 14) {
            SectionTitle(text: "Top performers")
            ForEach(leaderRows) { row in
                HStack(alignment: .center, spacing: 6) {
                    leaderCell(row.away, leading: true)
                    Text(row.label.uppercased()).font(NF.label(11, .heavy)).tracking(0.8)
                        .foregroundStyle(Neon.textFaint).frame(width: 58).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                    leaderCell(row.home, leading: false)
                }
            }
        }
        .neonCard()
    }

    @ViewBuilder private func leaderCell(_ stat: LeaderStat?, leading: Bool) -> some View {
        if let stat {
            if let pid = stat.athleteId {
                NavigationLink(value: PlayerInfo(sport: match.sport, playerId: pid, name: stat.name, headshot: stat.headshot)) {
                    leaderBody(stat, leading: leading)
                }
                .buttonStyle(PressStyle())
            } else {
                leaderBody(stat, leading: leading)
            }
        } else {
            Color.clear.frame(maxWidth: .infinity, minHeight: 38)
        }
    }

    private func leaderBody(_ stat: LeaderStat, leading: Bool) -> some View {
        HStack(spacing: 8) {
            if leading { Headshot(url: stat.headshot, name: stat.name, size: 38) }
            VStack(alignment: leading ? .leading : .trailing, spacing: 0) {
                Text(stat.value).font(NF.display(20, .black)).lineLimit(1).minimumScaleFactor(0.6)
                Text(stat.name).font(NF.label(12, .semibold)).foregroundStyle(Neon.textDim).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
            if !leading { Headshot(url: stat.headshot, name: stat.name, size: 38) }
        }
        .frame(maxWidth: .infinity)
    }

    private func formCard(_ groups: [FormGroup]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Last 5 games")
            ForEach(groups) { g in
                HStack(spacing: 12) {
                    Text(g.team).font(NF.label(14, .heavy)).frame(width: 48, alignment: .leading)
                    HStack(spacing: 7) {
                        ForEach(g.results) { r in
                            let win = r.result.uppercased().hasPrefix("W")
                            let loss = r.result.uppercased().hasPrefix("L")
                            Text(r.result.isEmpty ? "–" : String(r.result.prefix(1)).uppercased())
                                .font(NF.label(13, .heavy))
                                .foregroundStyle(Color.black)
                                .frame(width: 30, height: 30)
                                .background(win ? Neon.win : (loss ? Neon.loss : Neon.textDim), in: Circle())
                        }
                    }
                    Spacer()
                }
            }
        }
        .neonCard()
    }

    private var infoGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(infoTiles.enumerated()), id: \.offset) { _, tile in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: tile.0).font(.system(size: 15, weight: .bold)).foregroundStyle(Neon.cyan).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tile.1).font(NF.label(10, .heavy)).tracking(1).foregroundStyle(Neon.textFaint)
                        Text(tile.2).font(NF.body(14, .semibold)).lineLimit(3).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .neonCard(padding: 12)
            }
        }
    }

    private func injuriesCard(_ groups: [InjuryGroup]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: "Injury report")
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 6) {
                    Text(g.team).font(NF.label(13, .heavy)).foregroundStyle(Neon.cyan)
                    ForEach(g.items) { i in
                        injuryRow(i)
                    }
                }
            }
        }
        .neonCard()
    }

    @ViewBuilder private func injuryRow(_ i: InjuryItem) -> some View {
        let content = HStack(spacing: 8) {
            Text(i.name).font(NF.body(14, .semibold)).lineLimit(1)
            if !i.pos.isEmpty { Text(i.pos).font(NF.label(11, .bold)).foregroundStyle(Neon.textFaint) }
            Spacer()
            Text(i.status.uppercased()).font(NF.label(11, .heavy))
                .foregroundStyle(i.status.lowercased().contains("out") ? Neon.loss : Neon.gold)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Color.white.opacity(0.07), in: Capsule())
        }
        if let pid = i.athleteId, !pid.isEmpty {
            NavigationLink(value: PlayerInfo(sport: match.sport, playerId: pid, name: i.name)) { content }.buttonStyle(.plain)
        } else { content }
    }

    private func recapCard(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Recap")
            Text(title).font(NF.display(24, .heavy))
            if let text = detail?.recapText, !text.isEmpty {
                Text(text).font(NF.body(14, .regular)).foregroundStyle(Neon.textDim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard()
    }

    // MARK: Stats

    private var stats: some View {
        VStack(spacing: 10) {
            if let list = detail?.stats, !list.isEmpty {
                ForEach(list) { s in
                    VStack(spacing: 8) {
                        HStack {
                            Text(s.away).font(NF.display(22, .heavy)).foregroundStyle(awayColor)
                            Spacer()
                            Text(s.label.uppercased()).font(NF.label(11, .heavy)).tracking(0.8).foregroundStyle(Neon.textDim)
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Spacer()
                            Text(s.home).font(NF.display(22, .heavy)).foregroundStyle(homeColor)
                        }
                        bar(s)
                    }
                    .neonCard(padding: 12)
                }
            } else { empty("No team stats yet") }
        }
        .padding(.horizontal, 16)
    }

    private func bar(_ s: StatLine) -> some View {
        let a = Double(s.away.filter { "0123456789.".contains($0) }) ?? 0
        let h = Double(s.home.filter { "0123456789.".contains($0) }) ?? 0
        let total = max(a + h, 0.0001)
        return GeometryReader { g in
            HStack(spacing: 3) {
                Capsule().fill(awayColor).frame(width: max(5, (g.size.width - 3) * a / total))
                Capsule().fill(homeColor).frame(width: max(5, (g.size.width - 3) * h / total))
            }
        }
        .frame(height: 6)
    }

    // MARK: Players

    private var players: some View {
        VStack(spacing: 14) {
            if let tables = detail?.players, !tables.isEmpty {
                ForEach(tables) { t in
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(text: t.title)
                        ScrollView(.horizontal, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 0) {
                                row(["PLAYER"] + t.labels, header: true, zebra: false)
                                ForEach(Array(t.rows.enumerated()), id: \.offset) { i, r in
                                    row(r, header: false, zebra: i % 2 == 1, link: playerLink(t, i, r))
                                }
                            }
                        }
                    }
                    .neonCard()
                }
            } else { empty("No player stats yet") }
        }
        .padding(.horizontal, 16)
    }

    private func playerLink(_ t: PlayerTable, _ index: Int, _ cells: [String]) -> PlayerInfo? {
        guard index < t.ids.count, !t.ids[index].isEmpty, let name = cells.first else { return nil }
        return PlayerInfo(sport: match.sport, playerId: t.ids[index], name: name)
    }

    @ViewBuilder private func row(_ cells: [String], header: Bool, zebra: Bool, link: PlayerInfo? = nil) -> some View {
        let content = rowContent(cells, header: header, zebra: zebra)
        if let link {
            NavigationLink(value: link) { content }.buttonStyle(.plain)
        } else { content }
    }

    private func rowContent(_ cells: [String], header: Bool, zebra: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                Text(c).font(header ? NF.label(11, .heavy) : NF.label(14, i == 0 ? .semibold : .medium))
                    .foregroundStyle(header ? Neon.cyan : .white)
                    .frame(width: i == 0 ? 130 : 46, alignment: i == 0 ? .leading : .trailing)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 6).padding(.horizontal, 6)
        .background(zebra ? Color.white.opacity(0.04) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: Plays

    private var plays: some View {
        VStack(spacing: 0) {
            if let list = detail?.plays, !list.isEmpty {
                ForEach(Array(list.enumerated()), id: \.element.id) { idx, p in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Circle().fill(p.scoring ? Neon.magenta : Neon.cyan).frame(width: 10, height: 10)
                                .shadow(color: (p.scoring ? Neon.magenta : Neon.cyan).opacity(0.7), radius: 5)
                            if idx < list.count - 1 {
                                Rectangle().fill(Color.white.opacity(0.12)).frame(width: 2).frame(maxHeight: .infinity)
                            }
                        }
                        .frame(width: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(p.time.uppercased()).font(NF.label(12, .heavy)).tracking(0.6)
                                .foregroundStyle(p.scoring ? Neon.magenta : Neon.cyan)
                            Text(p.text).font(NF.body(14, .medium)).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.bottom, 16)
                        Spacer(minLength: 0)
                    }
                }
            } else { empty("No play-by-play yet") }
        }
        .padding(.horizontal, 22)
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 30)
    }
}

// MARK: - Hero header

struct MatchHero: View {
    let match: Match

    private var awayColor: Color { Color.team(match.away.colorHex, fallback: Neon.cyan) }
    private var homeColor: Color { Color.team(match.home.colorHex, fallback: Neon.magenta) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        VStack(spacing: 18) {
            if let note = match.note, !note.isEmpty {
                Text(note.uppercased()).font(NF.label(12, .heavy)).tracking(1).foregroundStyle(Neon.gold)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack(alignment: .top, spacing: 0) {
                teamColumn(match.away)
                scoreCluster.frame(maxWidth: .infinity).padding(.top, 4)
                teamColumn(match.home)
            }
            if match.sport.isTennis, !match.home.lines.isEmpty { tennisGrid }
            else if !match.home.lines.isEmpty, match.state != .upcoming { lineScore }
        }
        .padding(.horizontal, 14).padding(.vertical, 18)
        .background(
            ZStack {
                shape.fill(Neon.surface.opacity(0.88))
                shape.fill(LinearGradient(colors: [awayColor.opacity(0.40), .clear, homeColor.opacity(0.40)], startPoint: .leading, endPoint: .trailing))
                if let img = Art.backdrop(match.sport) {
                    GeometryReader { g in
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height).clipped().opacity(0.14)
                    }
                }
            }
            .clipShape(shape)
        )
        .overlay(shape.strokeBorder(match.state == .live ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.16)),
                                    lineWidth: match.state == .live ? 1.8 : 1))
        .shadow(color: match.state == .live ? Neon.magenta.opacity(0.32) : Color.black.opacity(0.45), radius: 18, y: 8)
        .padding(.horizontal, 16)
    }

    // Team column: logo + name, tapping opens the team page.
    private func teamColumn(_ s: Side) -> some View {
        let label = VStack(spacing: 8) {
            LogoView(side: s, sport: match.sport, size: 74)
                .shadow(color: Color.team(s.colorHex, fallback: Neon.cyan).opacity(0.55), radius: 14)
            Text(s.name).font(NF.label(15, .heavy)).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.75).frame(width: 96)
            if let r = s.record { Text(r).font(NF.label(12, .semibold)).foregroundStyle(Neon.textFaint) }
        }
        .frame(width: 98)
        return Group {
            if match.sport.isTennis {
                NavigationLink(value: PlayerInfo(sport: match.sport, playerId: s.id, name: s.name)) { label }
            } else {
                NavigationLink(value: TeamInfo(sport: match.sport, teamId: s.id, name: s.name, short: s.short, logo: s.logo)) { label }
            }
        }
        .buttonStyle(PressStyle())
    }

    // Score cluster: scores always sit side by side on one line and shrink to fit instead of wrapping.
    private var scoreCluster: some View {
        VStack(spacing: 8) {
            statusPill
            if match.state == .upcoming {
                Text(match.start.map { $0.formatted(.dateTime.hour().minute()) } ?? "TBD")
                    .font(NF.display(44, .black)).lineLimit(1).minimumScaleFactor(0.6)
                Text("KICKOFF").font(NF.label(11, .heavy)).tracking(2).foregroundStyle(Neon.textFaint)
            } else {
                HStack(spacing: 6) {
                    Text(match.away.score).foregroundStyle(scoreColor(match.away))
                        .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("–").foregroundStyle(Neon.textFaint)
                    Text(match.home.score).foregroundStyle(scoreColor(match.home))
                        .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(NF.display(58, .black))
            }
        }
    }

    private func scoreColor(_ s: Side) -> Color {
        if match.state == .finished { return s.winner ? .white : Neon.textDim }
        return .white
    }

    @ViewBuilder private var statusPill: some View {
        if match.state == .live { LivePill(text: match.statusText.uppercased()) }
        else {
            Text(match.statusText.uppercased()).font(NF.label(13, .heavy)).tracking(0.8)
                .foregroundStyle(match.state == .finished ? Neon.textDim : Neon.cyan)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: Capsule())
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func periodLabel(_ i: Int) -> String {
        switch match.sport {
        case .nba, .nfl: return i <= 4 ? "\(i)" : (i == 5 ? "OT" : "OT\(i - 4)")
        case .nhl: return i <= 3 ? "\(i)" : (i == 4 ? "OT" : (i == 5 ? "SO" : "\(i)"))
        default: return "\(i)"
        }
    }

    private var lineScore: some View {
        let n = max(match.away.lines.count, match.home.lines.count)
        return VStack(spacing: 6) {
            lineRow(label: "", cells: (1...max(n, 1)).map { periodLabel($0) }, total: "T", header: true, side: nil)
            lineRow(label: match.away.short, cells: padded(match.away.lines, n), total: match.away.score, header: false, side: match.away)
            lineRow(label: match.home.short, cells: padded(match.home.lines, n), total: match.home.score, header: false, side: match.home)
        }
        .padding(.horizontal, 8).padding(.vertical, 10)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func padded(_ a: [String], _ n: Int) -> [String] {
        a.count >= n ? a : a + Array(repeating: "–", count: n - a.count)
    }

    private func lineRow(label: String, cells: [String], total: String, header: Bool, side: Side?) -> some View {
        HStack(spacing: 0) {
            Text(label).font(NF.label(13, .heavy)).frame(width: 44, alignment: .leading)
            ForEach(Array(cells.enumerated()), id: \.offset) { _, c in
                Text(c).font(header ? NF.label(11, .heavy) : NF.label(15, .semibold))
                    .foregroundStyle(header ? Neon.textFaint : .white)
                    .frame(maxWidth: .infinity)
            }
            Text(total).font(header ? NF.label(11, .heavy) : NF.display(20, .black))
                .foregroundStyle(header ? Neon.textFaint : Neon.cyan)
                .frame(width: 42, alignment: .trailing).lineLimit(1)
        }
    }

    private var tennisGrid: some View {
        VStack(spacing: 8) {
            ForEach([match.away, match.home], id: \.id) { s in
                HStack {
                    Text(s.name).font(NF.label(14, s.winner ? .heavy : .medium)).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                    ForEach(Array(s.lines.enumerated()), id: \.offset) { _, l in
                        Text(l).font(NF.display(24, .heavy)).frame(width: 34)
                    }
                }
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
