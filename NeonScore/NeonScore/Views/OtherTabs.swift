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

// MARK: Favorites
struct FavoritesView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var live = LiveActivityManager.shared
    @State private var games: [Match] = []
    @State private var loading = false

    private var followedTeams: [TeamInfo] {
        store.favoriteTeams.compactMap { store.teamDirectory[$0] }.sorted { $0.name < $1.name }
    }
    private var liveGames: [Match] { games.filter { $0.state == .live } }
    private var upcomingGames: [Match] { games.filter { $0.state == .upcoming } }
    private var finishedGames: [Match] { games.filter { $0.state == .finished } }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground()
                ScrollView {
                    VStack(spacing: 18) {
                        ScreenHeader(title: "Favorites", subtitle: "\(store.favoriteTeams.count) teams · \(store.favoriteMatches.count) starred games")
                        if store.favoriteTeams.isEmpty && store.favoriteMatches.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "star.circle.fill").font(.system(size: 54)).foregroundStyle(Neon.gradientDiag)
                                Text("Star games or follow teams in Search\nand they show up here.")
                                    .font(NF.body(16)).multilineTextAlignment(.center).foregroundStyle(Neon.textDim)
                            }.padding(.top, 70)
                        } else {
                            if !followedTeams.isEmpty { teamsRow }
                            if !live.status.isEmpty {
                                Label(live.status, systemImage: "rectangle.badge.person.crop")
                                    .font(NF.label(13, .semibold)).foregroundStyle(Neon.textDim)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
                            }
                            if loading && games.isEmpty {
                                SkeletonList(count: 3, height: 96)
                            } else {
                                section("Live now", liveGames)
                                section("Coming up", upcomingGames)
                                section("Final", finishedGames)
                                if games.isEmpty {
                                    Text("None of your favorites play today.").font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 30)
                                }
                            }
                        }
                    }
                    .containerRelativeFrame(.horizontal).padding(.vertical, 10).padding(.bottom, 30)
                }
                .contentMargins(.bottom, 100, for: .scrollContent)
                .refreshable { await reload() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Match.self) { MatchDetailView(match: $0) }
            .navigationDestination(for: TeamInfo.self) { TeamView(team: $0) }
            .navigationDestination(for: PlayerInfo.self) { PlayerView(player: $0) }
            .task { await store.loadTeamDirectory() }
            .task(id: store.favoriteTeams.count + store.favoriteMatches.count) { await reload() }
        }
    }

    private var teamsRow: some View {
        VStack(spacing: 10) {
            SectionTitle(text: "Following").padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(followedTeams) { t in
                        NavigationLink(value: t) {
                            VStack(spacing: 6) {
                                LogoView(url: t.logo, fallback: t.short, size: 52, sport: t.sport, teamId: t.teamId)
                                    .padding(10)
                                    .background(Color.white.opacity(0.07), in: Circle())
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14)))
                                Text(t.short).font(NF.label(12, .heavy)).foregroundStyle(Neon.textDim)
                            }
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ list: [Match]) -> some View {
        if !list.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(text: title, trailing: "\(list.count)")
                ForEach(list) { m in
                    NavigationLink(value: m) { MatchRow(match: m).neonCard(padding: 0) }.buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 16)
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
        games = AppStore.sorted(found)
        loading = false
    }
}

// MARK: Standings
struct StandingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var sport: Sport = .nba
    @State private var groups: [StandingGroup] = []
    @State private var loading = true
    @State private var failed = false
    @State private var groupIndex = 0
    private static var store: [Sport: [StandingGroup]] = [:]
    private var cache: [Sport: [StandingGroup]] { get { Self.store } nonmutating set { Self.store = newValue } }
    @Namespace private var groupNS

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: sport)
                ScrollView {
                    VStack(spacing: 18) {
                        ScreenHeader(title: "Standings", subtitle: sport.fullName)
                        SportPicker(selection: $sport) { s in
                            Sfx.play(.app); Haptic.tap()
                            withAnimation(.smooth(duration: 0.3)) { groups = cache[s] ?? []; groupIndex = 0; failed = false }
                            Task { await load() }
                        }
                        if loading && groups.isEmpty { SkeletonList(count: 3, height: 220) }
                        else if groups.isEmpty {
                            Text(failed ? "Couldn't load standings." : "No standings available.")
                                .font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 50)
                        }
                        if groups.count > 1 { groupPicker }
                        if groups.indices.contains(groupIndex) {
                            groupCard(groups[groupIndex], index: 0).id("\(sport.rawValue)-\(groupIndex)")
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        }
                    }
                    .containerRelativeFrame(.horizontal).padding(.vertical, 10).padding(.bottom, 30)
                }
                .contentMargins(.bottom, 100, for: .scrollContent)
                .refreshable { await load() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Match.self) { MatchDetailView(match: $0) }
            .navigationDestination(for: TeamInfo.self) { TeamView(team: $0) }
            .navigationDestination(for: PlayerInfo.self) { PlayerView(player: $0) }
            .task { await load() }
        }
    }

    private var groupPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                    let on = groupIndex == i
                    Button { Haptic.tap(); Sfx.play(.app); withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { groupIndex = i } } label: {
                        Text(g.name.uppercased()).font(NF.title(16, .heavy)).tracking(1).lineLimit(1)
                            .padding(.horizontal, 13).padding(.vertical, 6)
                            .foregroundStyle(on ? Neon.black : Color.white.opacity(0.85))
                            .background {
                                ZStack {
                                    Capsule().fill(Color.white.opacity(0.07))
                                    if on { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "groupPill", in: groupNS) }
                                }
                            }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func groupCard(_ g: StandingGroup, index: Int) -> some View {
        let colW: CGFloat = g.columns.count >= 5 ? 40 : 50
        return VStack(alignment: .leading, spacing: 4) {
            SectionTitle(text: g.name, trailing: "\(g.rows.count) \(sport.isTennis ? "players" : "teams")")
                .padding(.bottom, 4)
            HStack(spacing: 8) {
                Text("#").frame(width: 24, alignment: .center)
                Color.clear.frame(width: 26, height: 1)
                Text(sport.isTennis ? "PLAYER" : "TEAM").lineLimit(1).fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(g.columns, id: \.self) { Text($0).lineLimit(1).fixedSize().frame(width: colW, alignment: .trailing) }
            }
            .font(NF.label(11, .heavy)).tracking(0.8).foregroundStyle(Neon.cyan)
            .padding(.horizontal, 8).padding(.bottom, 2)
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            ForEach(Array(g.rows.enumerated()), id: \.element.id) { idx, r in
                rowView(r, index: idx, total: g.rows.count, colW: colW)
                if sport == .nba && g.rows.count >= 14 && (idx == 5 || idx == 9) {
                    HStack(spacing: 8) {
                        Rectangle().fill((idx == 5 ? Neon.cyan : Neon.gold).opacity(0.5)).frame(height: 1)
                        Text(idx == 5 ? "PLAYOFFS" : "PLAY-IN").font(NF.label(10, .heavy)).tracking(1.2)
                            .foregroundStyle((idx == 5 ? Neon.cyan : Neon.gold).opacity(0.85))
                        Rectangle().fill((idx == 5 ? Neon.cyan : Neon.gold).opacity(0.5)).frame(height: 1)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 12)
        .padding(.horizontal, 16)
        .appear(index)
    }

    private func zoneColor(index: Int, total: Int) -> Color? {
        if sport == .nba && total >= 14 {
            if index < 6 { return Neon.cyan }
            if index < 10 { return Neon.gold }
            return nil
        }
        return index == 0 ? Neon.gold : nil
    }

    @ViewBuilder private func rowView(_ r: StandingRow, index: Int, total: Int, colW: CGFloat) -> some View {
        let fav = store.favoriteTeams.contains("\(sport.rawValue):\(r.id)")
        let zone = zoneColor(index: index, total: total)
        let content = HStack(spacing: 8) {
            Text("\(r.rank)").font(NF.title(20, .heavy))
                .foregroundStyle(zone ?? Neon.textDim)
                .frame(width: 24, alignment: .center)
            LogoView(url: r.logo, fallback: r.short, size: 26, sport: sport.hasTeams ? sport : nil, teamId: r.id)
            HStack(spacing: 5) {
                Text(sport.isTennis ? r.name : (r.short.isEmpty ? r.name : r.short)).font(NF.body(15, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                if fav { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(Neon.magenta) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(r.values.enumerated()), id: \.offset) { i, v in
                Text(v).font(NF.label(14, i == 0 ? .heavy : .semibold))
                    .foregroundStyle(i == 0 ? Color.white : Color.white.opacity(0.78))
                    .frame(width: colW, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(fav ? Neon.magenta.opacity(0.14) : (index % 2 == 1 ? Color.white.opacity(0.04) : Color.clear),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(alignment: .leading) {
            if let zone { Capsule().fill(zone).frame(width: 3).padding(.vertical, 6) }
        }
        .contentShape(Rectangle())
        if sport.hasTeams {
            NavigationLink(value: TeamInfo(sport: sport, teamId: r.id, name: r.name, short: r.short, logo: r.logo)) { content }
                .buttonStyle(PressStyle())
        } else {
            NavigationLink(value: PlayerInfo(sport: sport, playerId: r.id, name: r.name)) { content }
                .buttonStyle(PressStyle())
        }
    }

    private func load() async {
        let requested = sport
        if groups.isEmpty { loading = true }
        failed = false
        do {
            let g = try await ESPNService.shared.standings(requested)
            cache[requested] = g
            if requested == sport { withAnimation(.smooth(duration: 0.3)) { groups = g; if !groups.indices.contains(groupIndex) { groupIndex = 0 } } }
        } catch {
            if requested == sport && groups.isEmpty { failed = true }
        }
        loading = false
    }
}

// MARK: News
struct NewsView: View {
    @State private var sport: Sport = .nba
    @State private var articles: [Article] = []
    @State private var loading = true
    @State private var previewOn = false
    private static var store: [Sport: [Article]] = [:]
    private var cache: [Sport: [Article]] { get { Self.store } nonmutating set { Self.store = newValue } }
    @Environment(\.tabActive) private var tabActive

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: sport)
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "News", subtitle: "Top stories · \(sport.title)")
                        SportPicker(selection: $sport) { s in
                            Sfx.play(.app); Haptic.tap()
                            previewOn = false
                            withAnimation(.smooth(duration: 0.3)) { articles = cache[s] ?? [] }
                            Task { await load() }
                        }
                        if loading && articles.isEmpty { SkeletonCard(height: 250).padding(.horizontal, 16); SkeletonList(count: 3, height: 98) }
                        else if articles.isEmpty && !loading { Text("No news right now.").font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 50) }
                        if let first = articles.first {
                            NavigationLink(value: first) { hero(first) }.buttonStyle(PressStyle())
                        }
                        ForEach(Array(articles.dropFirst().enumerated()), id: \.element.id) { i, a in
                            NavigationLink(value: a) { compact(a) }.buttonStyle(PressStyle()).appear(i)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .containerRelativeFrame(.horizontal).padding(.vertical, 10).padding(.bottom, 30)
                }
                .contentMargins(.bottom, 100, for: .scrollContent)
                .refreshable { await load() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Article.self) { ArticleView(article: $0) }
            .task { await load() }
            .onAppear { if !articles.isEmpty { withAnimation(.easeIn(duration: 0.6).delay(0.5)) { previewOn = true } } }
            .onDisappear { previewOn = false }
        }
    }

    private func playBadge(_ size: CGFloat) -> some View {
        Image(systemName: "play.fill").font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Neon.magenta.opacity(0.9), in: Circle())
            .shadow(color: Neon.magenta.opacity(0.6), radius: 8)
    }

    // Width is fixed by the clear base view, so wide photos can never push the layout off screen.
    private func hero(_ a: Article) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Color.clear
            .frame(height: 215)
            .overlay { RemoteImage(url: a.image) }
            .overlay {
                if a.isVideo, previewOn, tabActive, let v = a.videoURL {
                    MutedPreview(url: v).transition(.opacity)
                }
            }
            .overlay {
                LinearGradient(colors: [.clear, Color.black.opacity(0.9)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(a.isVideo ? "WATCH" : "TOP STORY").font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.black)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Neon.cyan, in: Capsule())
                    Text(a.headline).font(NF.title(30, .black)).tracking(0.3).multilineTextAlignment(.leading)
                        .lineLimit(3).minimumScaleFactor(0.8)
                    if let d = a.published { Text(d.formatted(.relative(presentation: .named))).font(NF.label(12, .semibold)).foregroundStyle(Neon.magenta) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .overlay(alignment: .topTrailing) { if a.isVideo { playBadge(44).padding(14) } }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.14)))
            .shadow(color: Color.black.opacity(0.45), radius: 14, y: 6)
            .padding(.horizontal, 16)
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
        .neonCard(padding: 10)
        .padding(.horizontal, 16)
    }

    private func load() async {
        let requested = sport
        if articles.isEmpty { loading = true }
        let result = (try? await ESPNService.shared.news(requested)) ?? []
        if !result.isEmpty { cache[requested] = result }
        if requested == sport && !result.isEmpty { withAnimation(.smooth(duration: 0.3)) { articles = result } }
        loading = false
        try? await Task.sleep(nanoseconds: 700_000_000)
        withAnimation(.easeIn(duration: 0.6)) { previewOn = !articles.isEmpty }
    }
}

// MARK: Search (teams + players)
struct SearchView: View {
    @EnvironmentObject var store: AppStore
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
        playerResults.filter { sportFilter == nil || $0.sport == sportFilter }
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
                ScrollView {
                    VStack(spacing: 16) {
                        ScreenHeader(title: "Search", subtitle: mode == 0 ? "\(store.teamDirectory.count) teams" : "Players across NBA · NFL · MLB · NHL · Tennis")
                        modeSwitch
                        searchField
                        sportChips
                        Group { if mode == 0 { teamsGrid } else { playersList } }
                            .id(mode).transition(.opacity.combined(with: .offset(y: 8)))
                    }
                    .animation(.smooth(duration: 0.28), value: mode)
                    .containerRelativeFrame(.horizontal).padding(.vertical, 10).padding(.bottom, 30)
                }
                .contentMargins(.bottom, 100, for: .scrollContent)
                .scrollDismissesKeyboard(.immediately)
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

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            ForEach(Array(["TEAMS", "PLAYERS"].enumerated()), id: \.offset) { i, title in
                Button { Haptic.tap(); withAnimation(.snappy) { mode = i } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: i == 0 ? "shield.lefthalf.filled" : "person.fill").font(.system(size: 12, weight: .bold))
                        Text(title.uppercased()).font(NF.title(16, .heavy)).tracking(1)
                    }
                    .foregroundStyle(mode == i ? Color.black : Color.white.opacity(0.8))
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background {
                        if mode == i { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "smode", in: ns) }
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

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Neon.cyan)
            TextField(mode == 0 ? "Search teams across NBA, NFL, MLB, NHL" : "Search any player — try \"Curry\" or \"Mahomes\"", text: $query)
                .font(NF.body(16, .medium)).focused($focused)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Neon.textFaint) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Color.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(focused ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.14)), lineWidth: 1.2))
        .padding(.horizontal, 16)
    }

    private var sportChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("ALL", nil)
                ForEach(Sport.allCases.filter { mode == 1 || $0.hasTeams }) { s in chip(s.title, s) }
            }
            .padding(.horizontal, 16)
        }
    }

    private func chip(_ title: String, _ s: Sport?) -> some View {
        let on = sportFilter == s
        return Button { Haptic.tap(); withAnimation(.snappy) { sportFilter = s } } label: {
            Text(title.uppercased()).font(NF.title(16, .heavy)).tracking(1)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(on ? Color.black : Color.white.opacity(0.85))
                .background(on ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(Color.white.opacity(0.07)), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Teams

    @ViewBuilder private var teamsGrid: some View {
        if store.teamDirectory.isEmpty { ProgressView().tint(Neon.cyan).padding(.top, 50) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(filtered) { t in
                NavigationLink(value: t) { tile(t) }.buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 16)
    }

    private func tile(_ t: TeamInfo) -> some View {
        let following = store.isFavorite(t)
        return VStack(spacing: 8) {
            LogoView(url: t.logo, fallback: t.short, size: 58, sport: t.sport, teamId: t.teamId)
            Text(t.name).font(NF.label(13, .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                .frame(height: 34)
            Text(t.sport.title).font(NF.label(10, .heavy)).tracking(1).foregroundStyle(t.sport.accent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12).padding(.horizontal, 6)
        .background(Neon.surface.opacity(0.80), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(following ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.10)), lineWidth: following ? 1.4 : 1))
        .overlay(alignment: .topTrailing) {
            Button { store.toggle(t) } label: {
                Image(systemName: following ? "star.fill" : "star").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(following ? Neon.magenta : Neon.textFaint).padding(8)
            }
            .buttonStyle(.borderless)
        }
    }

    // MARK: Players

    @ViewBuilder private var playersList: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        VStack(spacing: 10) {
            if q.count < 2 {
                if recents.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.badge.magnifyingglass").font(.system(size: 46)).foregroundStyle(Neon.gradientDiag)
                        Text("Type a player's name to see bio, season stats and game log.")
                            .font(NF.body(15)).multilineTextAlignment(.center).foregroundStyle(Neon.textDim)
                    }
                    .padding(.top, 40).padding(.horizontal, 30)
                } else {
                    SectionTitle(text: "Recent", trailing: "Clear")
                        .onTapGesture { recentData = "" }
                    ForEach(Array(recents.enumerated()), id: \.element.id) { i, p in playerRow(p).appear(i) }
                }
            } else if searching && shownPlayers.isEmpty {
                ProgressView().tint(Neon.cyan).padding(.top, 40)
            } else if shownPlayers.isEmpty {
                Text(searchFailed ? "Couldn't reach the player database. Check your connection." : "No players found for “\(q)”.")
                    .font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 40)
            } else {
                SectionTitle(text: "Players", trailing: "\(shownPlayers.count) results")
                ForEach(Array(shownPlayers.enumerated()), id: \.element.id) { i, p in playerRow(p).appear(i) }
            }
        }
        .padding(.horizontal, 16)
    }

    private func playerRow(_ p: PlayerInfo) -> some View {
        NavigationLink(value: p) {
            HStack(spacing: 12) {
                Headshot(url: p.headshot, name: p.name, size: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(NF.body(16, .bold)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(p.sport.title).font(NF.label(11, .heavy)).tracking(0.8).foregroundStyle(p.sport.accent)
                        if let sub = p.subtitle, !sub.isEmpty {
                            Text(sub).font(NF.label(12, .medium)).foregroundStyle(Neon.textDim).lineLimit(1)
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Neon.textFaint)
            }
            .neonCard(padding: 10)
        }
        .buttonStyle(PressStyle())
        .simultaneousGesture(TapGesture().onEnded { remember(p) })
    }
}
