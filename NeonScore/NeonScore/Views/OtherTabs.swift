import SwiftUI

/// Screen title block: small gradient eyebrow, big scoreboard-style title, dim subtitle.
struct ScreenTitle: View {
    var eyebrow: String = "NeonScore"
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !eyebrow.isEmpty { Text(eyebrow.uppercased()).font(NF.label(11, .heavy)).tracking(3.2).foregroundStyle(Neon.gradient) }
            Text(title.uppercased()).font(NF.title(eyebrow.isEmpty ? 34 : 40, .black)).tracking(1).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.top, eyebrow.isEmpty ? 0 : -2)
            if let subtitle {
                Text(subtitle).font(NF.label(14, .semibold)).foregroundStyle(Neon.textDim).lineLimit(1).padding(.top, 1)
            }
        }
    }
}

/// Header used at the top of every tab.
struct ScreenHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        HStack {
            ScreenTitle(title: title, subtitle: subtitle)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
    }
}


/// Shared page scaffold: background, cardless band, body that fits the screen, panel that grows from a card.
private let bottomClear: CGFloat = 74

// MARK: Favorites
private enum FavPanel: Equatable {
    case match(Match)
    case team(TeamInfo)
    case list
}

struct FavoritesView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var ex = ExpandController<FavPanel>()
    @State private var games: [Match] = []
    @State private var loading = false

    private var followedTeams: [TeamInfo] {
        store.favoriteTeams.compactMap { store.teamDirectory[$0] }.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground()
                VStack(spacing: 12) {
                    VStack(spacing: 10) {
                        TopBand(title: "Favorites", subtitle: "\(store.favoriteTeams.count) teams · \(store.favoriteMatches.count) starred games") { EmptyView() } extra: { teamsStrip }
                    }
                    .closesPanel(ex.isOpen) { ex.close() }
                    ExpandHost(ex: ex, title: { title($0) }, trailing: { _ in AnyView(Color.clear.frame(width: 38, height: 38)) }) {
                        body0
                    } detail: { detail($0) }
                }
                .padding(.bottom, bottomClear)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Match.self) { MatchDetailView(match: $0) }
            .navigationDestination(for: TeamInfo.self) { TeamView(team: $0) }
            .navigationDestination(for: PlayerInfo.self) { PlayerView(player: $0) }
            .task { await store.loadTeamDirectory() }
            .task(id: store.favoriteTeams.count + store.favoriteMatches.count) { await reload() }
        }
    }

    @ViewBuilder private var teamsStrip: some View {
        if !followedTeams.isEmpty {
            let shown = Array(followedTeams.prefix(6))
            HStack(spacing: 0) {
                ForEach(shown) { t in
                    Button { ex.open(.team(t), frameID: "team-\(t.id)") } label: {
                        LogoView(url: t.logo, fallback: t.short, size: 46, sport: t.sport, teamId: t.teamId)
                            .frame(maxWidth: .infinity).frame(height: 54)
                    }
                    .buttonStyle(PressStyle())
                    .reportFrame("team-\(t.id)")
                }
            }
            .padding(.top, 4)
        }
    }

    @ViewBuilder private var body0: some View {
        if store.favoriteTeams.isEmpty && store.favoriteMatches.isEmpty {
            EmptyNote(icon: "star.circle.fill", text: "Star games or follow teams in Search\nand they show up here.")
        } else if loading && games.isEmpty {
            VStack(spacing: 10) { SkeletonCard(height: 96); SkeletonCard(height: 96) }.padding(.horizontal, 16)
        } else if games.isEmpty {
            EmptyNote(icon: "calendar.badge.clock", text: "None of your favorites play today.")
        } else {
            FitGrid(items: games, tile: { m, _ in
                Button { ex.open(.match(m), frameID: "fav-\(m.id)") } label: { GameCard(match: m) }
                    .buttonStyle(PressStyle()).reportFrame("fav-\(m.id)")
            }, onMore: { ex.open(.list, frameID: "more") })
            .padding(.horizontal, 16)
            .id(games.map(\.id).joined())
            .transition(.opacity)
        }
    }

    private func title(_ p: FavPanel) -> String {
        switch p {
        case .match(let m): return m.group
        case .team(let t): return t.name
        case .list: return "Favorite games · \(games.count)"
        }
    }

    @ViewBuilder private func detail(_ p: FavPanel) -> some View {
        switch p {
        case .match(let m): MatchDetailView(match: m, embedded: true).id(m.id)
        case .team(let t): TeamView(team: t, embedded: true).id(t.id)
        case .list:
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(games.enumerated()), id: \.element.id) { i, m in
                        Button { ex.swap(.match(m)) } label: { MatchRow(match: m) }.buttonStyle(PressStyle())
                        if i < games.count - 1 { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, 76) }
                    }
                }
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(10)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func reload() async {
        loading = true
        var found: [Match] = []
        await withTaskGroup(of: [Match].self) { group in
            for sport in Sport.allCases {
                group.addTask { (try? await ESPNService.shared.scoreboard(sport, date: Date())) ?? [] }
            }
            for await list in group { found += list.filter { store.involvesFavorite($0) } }
        }
        for (k, snap) in store.favoriteMatchSnapshots where !found.contains(where: { store.key($0) == k }) { found.append(snap) }
        withAnimation(.snappy(duration: 0.2)) { games = AppStore.sorted(found) }
        loading = false
    }
}

// MARK: Standings
private enum StandPanel: Equatable {
    case full
    case team(TeamInfo)
    case player(PlayerInfo)
}

struct StandingsView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var ex = ExpandController<StandPanel>()
    @State private var sport: Sport = .nba
    @State private var groups: [StandingGroup] = []
    @State private var loading = true
    @State private var failed = false
    @State private var groupIndex = 0
    private static var memo: [Sport: [StandingGroup]] = [:]
    private var cache: [Sport: [StandingGroup]] { get { Self.memo } nonmutating set { Self.memo = newValue } }

    private var group: StandingGroup? { groups.indices.contains(groupIndex) ? groups[groupIndex] : nil }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: sport)
                VStack(spacing: 12) {
                    TopBand(title: "Standings", subtitle: sport.fullName) {
                        if groups.count > 1 && !usesSegments { groupMenu }
                    } extra: {
                        SportPicker(selection: $sport, onChange: { s in
                            Sfx.play(.app); Haptic.tap(); ex.close(animated: false)
                            withAnimation(.snappy(duration: 0.2)) { groups = cache[s] ?? []; groupIndex = 0; failed = false }
                            Task { await load() }
                        }, inset: 0)
                    }
                    .closesPanel(ex.isOpen) { ex.close() }
                    ExpandHost(ex: ex, title: { title($0) }, trailing: { _ in AnyView(Color.clear.frame(width: 38, height: 38)) }) {
                        tile
                    } detail: { detail($0) }
                }
                .padding(.bottom, bottomClear)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Match.self) { MatchDetailView(match: $0) }
            .navigationDestination(for: TeamInfo.self) { TeamView(team: $0) }
            .navigationDestination(for: PlayerInfo.self) { PlayerView(player: $0) }
            .task { await load() }
        }
    }

    private var groupMenu: some View {
        Menu {
            ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                Button { Haptic.tap(); withAnimation(.snappy(duration: 0.2)) { groupIndex = i } } label: {
                    Label(shortGroup(g.name), systemImage: i == groupIndex ? "checkmark" : "circle")
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(shortGroup(group?.name ?? "GROUP").uppercased()).font(NF.title(14, .heavy)).tracking(0.6).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .heavy))
            }
            .padding(.horizontal, 12).frame(height: 38).foregroundStyle(.white)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        }
    }

    // MARK: Home tile: team sports show the whole table at once; tennis shows what fits

    private func shortGroup(_ n: String) -> String {
        let l = n.lowercased()
        if l.contains("american football") { return "AFC" }
        if l.contains("national football") { return "NFC" }
        if l.hasPrefix("american") { return "AL" }
        if l.hasPrefix("national") { return "NL" }
        if l.contains("east") && !l.contains("south") && !l.contains("north") { return "East" }
        if l.contains("west") && !l.contains("south") && !l.contains("north") { return "West" }
        let cleaned = n.replacingOccurrences(of: " Conference", with: "").replacingOccurrences(of: " Division", with: "").replacingOccurrences(of: " League", with: "")
        return cleaned
    }

    private var usesSegments: Bool { !sport.isTennis && groups.count > 1 && groups.count <= 4 }

    @ViewBuilder private var segments: some View {
        HStack(spacing: 8) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                let on = groupIndex == i
                Button { Haptic.tap(); Sfx.play(.app); withAnimation(.snappy(duration: 0.2)) { groupIndex = i } } label: {
                    Text(shortGroup(g.name).uppercased()).font(NF.title(17, .heavy)).tracking(1).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).frame(height: 38)
                        .foregroundStyle(on ? Neon.black : Color.white.opacity(0.85))
                        .background(on ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var tile: some View {
        if loading && groups.isEmpty {
            SkeletonCard(height: 300).padding(.horizontal, 16)
        } else if let g = group {
            VStack(spacing: 10) {
                if usesSegments { segments }
                GeometryReader { geo in
                    let showAll = !sport.isTennis
                    let chrome: CGFloat = 40
                    let avail = geo.size.height - chrome - 12
                    let rowH: CGFloat = showAll ? max(26, min(52, avail / CGFloat(max(1, g.rows.count)))) : 44
                    let fit = showAll ? g.rows.count : max(3, Int(avail / rowH))
                    let more = g.rows.count - fit
                    let shownRows = more > 0 ? Array(g.rows.prefix(fit - 1)) : g.rows
                    let cols = showAll ? 4 : 4
                    VStack(spacing: 0) {
                        headerRow(g, limit: cols)
                        ForEach(Array(shownRows.enumerated()), id: \.element.id) { i, r in
                            Button { open(r) } label: { rowView(r, index: i, total: g.rows.count, cols: cols, rowH: rowH) }
                                .buttonStyle(PressStyle())
                                .reportFrame("row-\(r.id)")
                                .frame(height: rowH)
                        }
                        if more > 0 {
                            Button { Haptic.tap(); ex.open(.full, frameID: "tile") } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.grid.2x2.fill").foregroundStyle(Neon.cyan)
                                    Text("FULL TABLE · +\(g.rows.count - shownRows.count) MORE").font(NF.title(15, .heavy)).tracking(1)
                                }
                                .frame(maxWidth: .infinity).frame(height: rowH)
                            }
                            .buttonStyle(PressStyle())
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6).padding(.vertical, 6)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .glassTile(radius: 24)
                    .reportFrame("tile")
                }
                .padding(.horizontal, 16)
            }
            .id("\(sport.rawValue)-\(groupIndex)")
            .transition(.opacity)
        } else {
            EmptyNote(icon: "list.number", text: failed ? "Couldn't load standings." : "No standings available.")
        }
    }

    private func open(_ r: StandingRow) {
        if sport.hasTeams { ex.open(.team(TeamInfo(sport: sport, teamId: r.id, name: r.name, short: r.short, logo: r.logo)), frameID: "row-\(r.id)") }
        else { ex.open(.player(PlayerInfo(sport: sport, playerId: r.id, name: r.name)), frameID: "row-\(r.id)") }
    }

    private func title(_ p: StandPanel) -> String {
        switch p {
        case .full: return group?.name ?? "Standings"
        case .team(let t): return t.name
        case .player(let p): return p.name
        }
    }

    @ViewBuilder private func detail(_ p: StandPanel) -> some View {
        switch p {
        case .team(let t): TeamView(team: t, embedded: true).id(t.id)
        case .player(let pl): PlayerView(player: pl, embedded: true).id(pl.id)
        case .full:
            if let g = group {
                ScrollView {
                    VStack(spacing: 0) {
                        headerRow(g, limit: 6)
                        ForEach(Array(g.rows.enumerated()), id: \.element.id) { i, r in
                            Button {
                                if sport.hasTeams { ex.swap(.team(TeamInfo(sport: sport, teamId: r.id, name: r.name, short: r.short, logo: r.logo))) }
                                else { ex.swap(.player(PlayerInfo(sport: sport, playerId: r.id, name: r.name))) }
                            } label: { rowView(r, index: i, total: g.rows.count, cols: 6).frame(height: 44) }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func colW(_ g: StandingGroup, _ cols: Int) -> CGFloat { min(g.columns.count, cols) >= 5 ? 38 : 48 }

    private func headerRow(_ g: StandingGroup, limit: Int) -> some View {
        let w = colW(g, limit)
        return HStack(spacing: 8) {
            Text("#").frame(width: 24, alignment: .center)
            Color.clear.frame(width: 28, height: 1)
            Text(sport.isTennis ? "PLAYER" : "TEAM").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(g.columns.prefix(limit)), id: \.self) { Text($0).lineLimit(1).fixedSize().frame(width: w, alignment: .trailing) }
        }
        .font(NF.label(11, .heavy)).tracking(0.8).foregroundStyle(Neon.cyan)
        .padding(.horizontal, 8).frame(height: 34)
    }

    private func zoneColor(index: Int, total: Int) -> Color? {
        if sport == .nba && total >= 14 {
            if index < 6 { return Neon.cyan }
            if index < 10 { return Neon.gold }
            return nil
        }
        return index == 0 ? Neon.gold : nil
    }

    private func rowView(_ r: StandingRow, index: Int, total: Int, cols: Int, rowH: CGFloat = 44) -> some View {
        let k = min(1, max(0.8, rowH / 40))
        let fav = store.favoriteTeams.contains("\(sport.rawValue):\(r.id)")
        let zone = zoneColor(index: index, total: total)
        let g = group
        let w = g.map { colW($0, cols) } ?? 44
        return HStack(spacing: 8) {
            Text("\(r.rank)").font(NF.title(20 * k, .heavy)).foregroundStyle(zone ?? Neon.textDim).frame(width: 24, alignment: .center)
            LogoView(url: r.logo, fallback: r.short, size: max(18, min(28, rowH - 12)), sport: sport.hasTeams ? sport : nil, teamId: r.id)
            HStack(spacing: 5) {
                Text(sport.isTennis ? r.name : (r.short.isEmpty ? r.name : r.short)).font(NF.body(16 * k, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                if fav { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Neon.cyan) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(r.values.prefix(cols).enumerated()), id: \.offset) { i, v in
                Text(v).font(NF.label(14 * k, i == 0 ? .heavy : .semibold))
                    .foregroundStyle(i == 0 ? Color.white : Color.white.opacity(0.78))
                    .frame(width: w, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(fav ? Neon.cyan.opacity(0.12) : (index % 2 == 1 ? Color.white.opacity(0.04) : Color.clear), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .leading) { if let zone { Capsule().fill(zone).frame(width: 3).padding(.vertical, 8) } }
        .contentShape(Rectangle())
    }

    private func load() async {
        let requested = sport
        if groups.isEmpty { loading = true }
        failed = false
        do {
            let g = try await ESPNService.shared.standings(requested)
            cache[requested] = g
            if requested == sport { withAnimation(.snappy(duration: 0.2)) { groups = g; if !groups.indices.contains(groupIndex) { groupIndex = 0 } } }
        } catch {
            if requested == sport && groups.isEmpty { failed = true }
        }
        loading = false
    }
}

// MARK: News
private enum NewsPanel: Equatable {
    case article(Article)
    case list
}

struct NewsView: View {
    @StateObject private var ex = ExpandController<NewsPanel>()
    @State private var sport: Sport = .nba
    @State private var articles: [Article] = []
    @State private var loading = true
    @State private var previewOn = false
    private static var memo: [Sport: [Article]] = [:]
    private var cache: [Sport: [Article]] { get { Self.memo } nonmutating set { Self.memo = newValue } }
    @Environment(\.tabActive) private var tabActive

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: sport)
                VStack(spacing: 12) {
                    TopBand(title: "News", subtitle: "Top stories · \(sport.title)") { EmptyView() } extra: {
                        SportPicker(selection: $sport, onChange: { s in
                            Sfx.play(.app); Haptic.tap(); previewOn = false; ex.close(animated: false)
                            withAnimation(.snappy(duration: 0.2)) { articles = cache[s] ?? [] }
                            Task { await load() }
                        }, inset: 0)
                    }
                    .closesPanel(ex.isOpen) { ex.close() }
                    ExpandHost(ex: ex, title: { p in if case .article(let a) = p { return a.sport?.title ?? "News" } else { return "All stories · \(articles.count)" } },
                               trailing: { p in
                        if case .article(let a) = p, let link = a.link {
                            return AnyView(ShareLink(item: link) {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 15, weight: .bold)).foregroundStyle(Neon.cyan)
                                    .frame(width: 38, height: 38).background(Color.white.opacity(0.10), in: Circle())
                            })
                        }
                        return AnyView(Color.clear.frame(width: 38, height: 38))
                    }) { feed } detail: { detail($0) }
                }
                .padding(.bottom, bottomClear)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Article.self) { ArticleView(article: $0) }
            .task { await load() }
            .onAppear { if !articles.isEmpty { withAnimation(.easeIn(duration: 0.6).delay(0.5)) { previewOn = true } } }
            .onDisappear { previewOn = false }
        }
    }

    @ViewBuilder private var feed: some View {
        if loading && articles.isEmpty {
            VStack(spacing: 10) { SkeletonCard(height: 190); SkeletonCard(height: 100) }.padding(.horizontal, 16)
        } else if articles.isEmpty {
            EmptyNote(icon: "newspaper", text: "No news right now.")
        } else {
            VStack(spacing: 10) {
                if let first = articles.first {
                    Button { ex.open(.article(first), frameID: "hero") } label: { hero(first) }
                        .buttonStyle(PressStyle()).reportFrame("hero")
                }
                FitGrid(items: Array(articles.dropFirst()), cardH: 118, tile: { a, _ in
                    Button { ex.open(.article(a), frameID: "n-\(a.id)") } label: { storyTile(a) }
                        .buttonStyle(PressStyle()).reportFrame("n-\(a.id)")
                }, onMore: { ex.open(.list, frameID: "more") })
                .id(articles.first?.id ?? "")
            }
            .padding(.horizontal, 16)
            .transition(.opacity)
        }
    }

    @ViewBuilder private func detail(_ p: NewsPanel) -> some View {
        switch p {
        case .article(let a): ArticleView(article: a, embedded: true).id(a.id)
        case .list:
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(articles) { a in
                        Button { ex.swap(.article(a)) } label: { compact(a) }.buttonStyle(PressStyle())
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func playBadge(_ size: CGFloat) -> some View {
        Image(systemName: "play.fill").font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Neon.magenta.opacity(0.9), in: Circle())
            .shadow(color: Neon.magenta.opacity(0.6), radius: 8)
    }

    private func hero(_ a: Article) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Color.clear
            .frame(height: 190)
            .overlay { RemoteImage(url: a.image) }
            .overlay {
                if a.isVideo, previewOn, tabActive, !ex.isOpen, let v = a.videoURL { MutedPreview(url: v).transition(.opacity) }
            }
            .overlay { LinearGradient(colors: [.clear, Color.black.opacity(0.9)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(a.isVideo ? "WATCH" : "TOP STORY").font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.black)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Neon.cyan, in: Capsule())
                    Text(a.headline).font(NF.title(26, .black)).tracking(0.3).multilineTextAlignment(.leading)
                        .lineLimit(3).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            }
            .overlay(alignment: .topTrailing) { if a.isVideo { playBadge(40).padding(12) } }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.16)))
    }

    /// Jumbo photo tile: the picture is pinned to the card's exact size, headline and badge sit inside it.
    private func storyTile(_ a: Article) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return GeometryReader { g in
            ZStack(alignment: .bottomLeading) {
                Neon.surfaceHigh
                RemoteImage(url: a.image).frame(width: g.size.width, height: g.size.height).clipped()
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.9)], startPoint: .center, endPoint: .bottom)
                Text(a.headline).font(NF.body(13.5, .heavy)).lineLimit(3).multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.85).padding(.horizontal, 10).padding(.bottom, 9)
                    .frame(width: g.size.width, alignment: .leading)
                if a.isVideo {
                    Image(systemName: "play.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(Neon.magenta.opacity(0.9), in: Circle())
                        .position(x: g.size.width - 20, y: 20)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.14)))
    }

    private func compact(_ a: Article) -> some View {
        HStack(spacing: 12) {
            Color.clear.frame(width: 104, height: 78)
                .overlay { RemoteImage(url: a.image) }
                .overlay { if a.isVideo { playBadge(30) } }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(a.headline).font(NF.body(15, .bold)).multilineTextAlignment(.leading).lineLimit(3)
                if let d = a.published { Text(d.formatted(.relative(presentation: .named))).font(NF.label(12, .semibold)).foregroundStyle(Neon.magenta) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func load() async {
        let requested = sport
        if articles.isEmpty { loading = true }
        let result = (try? await ESPNService.shared.news(requested)) ?? []
        if !result.isEmpty { cache[requested] = result }
        if requested == sport && !result.isEmpty { withAnimation(.snappy(duration: 0.2)) { articles = result } }
        loading = false
        try? await Task.sleep(nanoseconds: 700_000_000)
        withAnimation(.easeIn(duration: 0.6)) { previewOn = !articles.isEmpty }
    }
}

// MARK: Search (teams + players)
private enum SearchPanel: Equatable {
    case team(TeamInfo)
    case player(PlayerInfo)
    case allTeams
    case allPlayers
}

struct SearchView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var ex = ExpandController<SearchPanel>()
    @State private var query = ""
    @State private var mode = 0                      // 0 = teams, 1 = players
    @State private var sportFilter: Sport? = nil
    @State private var playerResults: [PlayerInfo] = []
    @State private var searching = false
    @State private var searchFailed = false
    @AppStorage("recentPlayers") private var recentData = ""
    @FocusState private var focused: Bool
    @Namespace private var ns

    private var filtered: [TeamInfo] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.teamDirectory.values
            .filter { sportFilter == nil || $0.sport == sportFilter }
            .filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.short.lowercased().contains(q) }
            .sorted { $0.name < $1.name }
    }

    private var recents: [PlayerInfo] {
        guard let data = recentData.data(using: .utf8), let list = try? JSONDecoder().decode([PlayerInfo].self, from: data) else { return [] }
        return list
    }

    private var shownPlayers: [PlayerInfo] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let base = q.count < 2 ? recents : playerResults
        return base.filter { sportFilter == nil || $0.sport == sportFilter }
    }

    private func remember(_ p: PlayerInfo) {
        var list = recents.filter { $0.id != p.id }
        list.insert(p, at: 0)
        if let data = try? JSONEncoder().encode(Array(list.prefix(12))), let text = String(data: data, encoding: .utf8) { recentData = text }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: sportFilter)
                VStack(spacing: 12) {
                    TopBand(title: "Search", subtitle: mode == 0 ? "\(store.teamDirectory.count) teams" : "Players across every league") { filterMenu } extra: {
                        VStack(spacing: 8) { searchField; modeSwitch }.padding(.top, 4)
                    }
                    .closesPanel(ex.isOpen) { focused = false; ex.close() }
                    ExpandHost(ex: ex, title: { p in
                        switch p {
                        case .team(let t): return t.name
                        case .player(let pl): return pl.name
                        case .allTeams: return "All teams · \(filtered.count)"
                        case .allPlayers: return "All players · \(shownPlayers.count)"
                        }
                    }, trailing: { p in
                        if case .team(let t) = p {
                            return AnyView(Button { store.toggle(t) } label: {
                                Image(systemName: store.isFavorite(t) ? "star.fill" : "star").font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(store.isFavorite(t) ? Neon.cyan : .white)
                                    .frame(width: 38, height: 38).background(Color.white.opacity(0.10), in: Circle())
                            }.buttonStyle(PressStyle()))
                        }
                        return AnyView(Color.clear.frame(width: 38, height: 38))
                    }) { results } detail: { detail($0) }
                }
                .padding(.bottom, bottomClear)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Match.self) { MatchDetailView(match: $0) }
            .navigationDestination(for: TeamInfo.self) { TeamView(team: $0) }
            .navigationDestination(for: PlayerInfo.self) { PlayerView(player: $0) }
            .task { await store.loadTeamDirectory() }
            .task(id: query) { await runPlayerSearch() }
        }
    }

    private func runPlayerSearch() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { playerResults = []; searching = false; searchFailed = false; return }
        try? await Task.sleep(nanoseconds: 350_000_000)        // debounce typing
        if Task.isCancelled { return }
        searching = true; searchFailed = false
        do {
            let found = try await ESPNService.shared.searchPlayers(q)
            if !Task.isCancelled { playerResults = found }
        } catch {
            if !Task.isCancelled { playerResults = []; searchFailed = true }
        }
        if !Task.isCancelled { searching = false }
    }

    private var filterMenu: some View {
        Menu {
            Button { Haptic.tap(); sportFilter = nil } label: { Label("All sports", systemImage: sportFilter == nil ? "checkmark" : "circle") }
            ForEach(Sport.allCases.filter { mode == 1 || $0.hasTeams }) { s in
                Button { Haptic.tap(); sportFilter = s } label: { Label(s.title, systemImage: sportFilter == s ? "checkmark" : "circle") }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease").font(.system(size: 12, weight: .heavy))
                Text((sportFilter?.title ?? "ALL").uppercased()).font(NF.title(15, .heavy)).tracking(0.6)
            }
            .padding(.horizontal, 12).frame(height: 38)
            .foregroundStyle(sportFilter == nil ? Color.white : Neon.black)
            .background(sportFilter == nil ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Neon.cyan), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        }
    }

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            ForEach(Array(["TEAMS", "PLAYERS"].enumerated()), id: \.offset) { i, title in
                Button { Haptic.tap(); withAnimation(.snappy(duration: 0.2)) { mode = i; if i == 0, let f = sportFilter, !f.hasTeams { sportFilter = nil } } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: i == 0 ? "shield.lefthalf.filled" : "person.fill").font(.system(size: 12, weight: .bold))
                        Text(title).font(NF.title(15, .heavy)).tracking(1)
                    }
                    .foregroundStyle(mode == i ? Color.black : Color.white.opacity(0.8))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background { if mode == i { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "smode", in: ns) } }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Neon.cyan)
            TextField(mode == 0 ? "Search teams" : "Search any player — try \"Curry\"", text: $query)
                .font(NF.body(16, .medium)).focused($focused)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Neon.textFaint) }
            }
        }
        .padding(.horizontal, 14).frame(height: 42)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(focused ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.16)), lineWidth: 1.2))
    }

    // MARK: Results (fit the screen)

    @ViewBuilder private var results: some View {
        if mode == 0 {
            if store.teamDirectory.isEmpty { ProgressView().tint(Neon.cyan).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if filtered.isEmpty { EmptyNote(icon: "magnifyingglass", text: "No teams match.") }
            else {
                FitGrid(items: filtered, columns: 3, cardH: 112, tile: { t, _ in
                    Button { focused = false; ex.open(.team(t), frameID: "t-\(t.id)") } label: { teamTile(t) }
                        .buttonStyle(PressStyle()).reportFrame("t-\(t.id)")
                }, onMore: { focused = false; ex.open(.allTeams, frameID: "more") })
                .padding(.horizontal, 16)
                .id("teams|\(query)|\(sportFilter?.rawValue ?? "")")
                .transition(.opacity)
            }
        } else {
            let q = query.trimmingCharacters(in: .whitespaces)
            if q.count < 2 && shownPlayers.isEmpty {
                EmptyNote(icon: "person.crop.circle.badge.magnifyingglass", text: "Type a player's name to see bio,\nseason stats and game log.")
            } else if searching && shownPlayers.isEmpty {
                ProgressView().tint(Neon.cyan).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shownPlayers.isEmpty {
                EmptyNote(icon: "person.slash", text: searchFailed ? "Couldn't reach the player database." : "No players found for “\(q)”.")
            } else {
                FitGrid(items: shownPlayers, cardH: 96, tile: { p, _ in
                    Button { focused = false; remember(p); ex.open(.player(p), frameID: "p-\(p.id)") } label: { playerTile(p) }
                        .buttonStyle(PressStyle()).reportFrame("p-\(p.id)")
                }, onMore: { focused = false; ex.open(.allPlayers, frameID: "more") })
                .padding(.horizontal, 16)
                .id("players|\(q)|\(sportFilter?.rawValue ?? "")|\(shownPlayers.count)")
                .transition(.opacity)
            }
        }
    }

    private func teamTile(_ t: TeamInfo) -> some View {
        let following = store.isFavorite(t)
        return VStack(spacing: 6) {
            LogoView(url: t.logo, fallback: t.short, size: 48, sport: t.sport, teamId: t.teamId)
            Text(t.name).font(NF.label(12, .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
            Text(t.sport.title).font(NF.label(9.5, .heavy)).tracking(1).foregroundStyle(t.sport.accent)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassTile()
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Neon.cyan.opacity(following ? 0.8 : 0), lineWidth: 1.4))
        .overlay(alignment: .topTrailing) {
            if following { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Neon.cyan).padding(8) }
        }
    }

    private func playerTile(_ p: PlayerInfo) -> some View {
        HStack(spacing: 10) {
            Headshot(url: p.headshot, name: p.name, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(NF.body(15, .heavy)).lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.8)
                Text(p.sport.title).font(NF.label(10.5, .heavy)).tracking(0.8).foregroundStyle(p.sport.accent)
                if let sub = p.subtitle, !sub.isEmpty { Text(sub).font(NF.label(11, .medium)).foregroundStyle(Neon.textDim).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassTile()
    }

    @ViewBuilder private func detail(_ p: SearchPanel) -> some View {
        switch p {
        case .team(let t): TeamView(team: t, embedded: true).id(t.id)
        case .player(let pl): PlayerView(player: pl, embedded: true).id(pl.id)
        case .allTeams:
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(filtered) { t in
                        Button { ex.swap(.team(t)) } label: { teamTile(t).frame(height: 112) }.buttonStyle(PressStyle())
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.hidden)
        case .allPlayers:
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    ForEach(shownPlayers) { pl in
                        Button { remember(pl); ex.swap(.player(pl)) } label: { playerTile(pl).frame(height: 84) }.buttonStyle(PressStyle())
                    }
                }
                .padding(10)
            }
            .scrollIndicators(.hidden)
        }
    }
}
