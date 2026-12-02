import SwiftUI

enum ScoreFilter: String, CaseIterable, Identifiable {
    case all = "All", live = "Live", upcoming = "Upcoming", ended = "Final", starred = "Starred"
    var id: String { rawValue }
}

private enum HomePanel: Equatable {
    case match(Match)
    case list
}


/// One screen, no scrolling. Cards expand in place into full detail.
struct ScoresView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var ex = ExpandController<HomePanel>()
    @State private var filter: ScoreFilter = .all
    @State private var showSettings = false
    @State private var showCalendar = false
    @State private var heroIndex = 0

    private func matches(for f: ScoreFilter) -> [Match] {
        switch f {
        case .all: return store.matches
        case .live: return store.matches.filter { $0.state == .live }
        case .upcoming: return store.matches.filter { $0.state == .upcoming }
        case .ended: return store.matches.filter { $0.state == .finished }
        case .starred: return store.matches.filter { store.involvesFavorite($0) }
        }
    }

    private var visible: [Match] { matches(for: filter) }
    private var liveCount: Int { store.matches.filter { $0.state == .live }.count }

    private var featured: [Match] {
        let live = store.matches.filter { $0.state == .live }
        let fav = store.matches.filter { store.involvesFavorite($0) && $0.state != .live }
        let soon = store.matches.filter { $0.state == .upcoming && !store.involvesFavorite($0) }
        let rest = store.matches.filter { $0.state == .finished && !store.involvesFavorite($0) }
        return Array((live + fav + soon + rest).prefix(5))
    }

    /// The grid never reacts to swiping the hero: it only leaves out the first featured game.
    private var gridMatches: [Match] { visible.filter { $0.id != featured.first?.id } }
    private var gridKey: String { gridMatches.map(\.id).joined(separator: ",") + "|" + filter.rawValue }

    private var groups: [(String, [Match])] {
        var order: [String] = []
        var dict: [String: [Match]] = [:]
        for m in visible {
            if dict[m.group] == nil { order.append(m.group) }
            dict[m.group, default: []].append(m)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: store.sport)
                VStack(spacing: 12) {
                    VStack(spacing: 12) {
                        TopBand(title: "Scores") {
                            BandButton(icon: "slider.horizontal.3") { showSettings = true }
                        } extra: {
                            SportPicker(selection: Binding(get: { store.sport }, set: { _ in }), onChange: { s in
                                Sfx.play(.app); Haptic.tap(); filter = .all; heroIndex = 0; ex.close(animated: false); store.select(s)
                            }, inset: 0)
                        }
                        controls
                    }
                    .closesPanel(ex.isOpen) { ex.close() }
                    ExpandHost(ex: ex, title: { panelTitle($0) }, trailing: { trailing($0) }) {
                        homeBody
                    } detail: { panelContent($0) }
                }
                .padding(.bottom, 74)
                .animation(.easeInOut(duration: 0.3), value: store.sport)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Match.self) { MatchDetailView(match: $0) }
            .navigationDestination(for: TeamInfo.self) { TeamView(team: $0) }
            .navigationDestination(for: PlayerInfo.self) { PlayerView(player: $0) }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showCalendar) { CalendarSheet().environmentObject(store) }
        }
    }

    // MARK: Controls

    private func stepDay(_ n: Int) {
        guard let d = Calendar.current.date(byAdding: .day, value: n, to: store.date) else { return }
        Haptic.tap(); Sfx.play(.app); ex.close(animated: false); store.select(date: d)
    }

    private var dayLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(store.date) { return "Today" }
        if cal.isDateInTomorrow(store.date) { return "Tomorrow" }
        if cal.isDateInYesterday(store.date) { return "Yesterday" }
        return store.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private var controls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                Button { stepDay(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 13, weight: .heavy)).frame(width: 34, height: 38) }
                Button { Haptic.tap(); showCalendar = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar").font(.system(size: 12, weight: .bold)).foregroundStyle(Neon.cyan)
                        Text(dayLabel.uppercased()).font(NF.title(16, .heavy)).tracking(0.8).lineLimit(1)
                    }
                    .padding(.horizontal, 4).frame(height: 38)
                }
                Button { stepDay(1) } label: { Image(systemName: "chevron.right").font(.system(size: 13, weight: .heavy)).frame(width: 34, height: 38) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            if liveCount > 0 {
                Button { Haptic.tap(); withAnimation(.snappy(duration: 0.2)) { filter = filter == .live ? .all : .live } } label: {
                    HStack(spacing: 5) {
                        Circle().fill(Neon.loss).frame(width: 7, height: 7)
                        Text("\(liveCount) LIVE").font(NF.title(15, .heavy)).tracking(0.8)
                    }
                    .padding(.horizontal, 12).frame(height: 38)
                    .foregroundStyle(filter == .live ? Neon.black : .white)
                    .background(filter == .live ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                }
                .buttonStyle(PressStyle())
            }
            Menu {
                ForEach(ScoreFilter.allCases) { f in
                    Button { Haptic.tap(); withAnimation(.snappy(duration: 0.2)) { filter = f } } label: {
                        Label("\(f.rawValue)  ·  \(matches(for: f).count)", systemImage: filter == f ? "checkmark" : "circle")
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 12, weight: .heavy))
                    Text(filter == .all ? "\(visible.count)" : filter.rawValue.uppercased()).font(NF.title(15, .heavy)).tracking(0.6)
                }
                .padding(.horizontal, 12).frame(height: 38)
                .foregroundStyle(filter == .all ? Color.white : Neon.black)
                .background(filter == .all ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Neon.cyan), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    // MARK: Home: hero + jumbo cards, always fits one screen

    @ViewBuilder private var homeBody: some View {
        if store.loading && store.matches.isEmpty {
            VStack(spacing: 10) { SkeletonCard(height: 170); SkeletonCard(height: 96); SkeletonCard(height: 96) }.padding(.horizontal, 16)
        } else if store.matches.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: store.sport.isTennis ? "tennisball.fill" : "sportscourt").font(.system(size: 44)).foregroundStyle(.white.opacity(0.35))
                Text("No games on this day").font(NF.body(16, .medium)).foregroundStyle(Neon.textDim)
                if store.sport.isTennis && !store.nextEvents.isEmpty {
                    VStack(spacing: 8) {
                        Text("NEXT ON THE \(store.sport.title) TOUR").font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.textFaint)
                        ForEach(store.nextEvents) { e in
                            HStack {
                                Text(e.name).font(NF.body(15, .heavy)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(e.range).font(NF.label(13, .medium)).foregroundStyle(Neon.textDim)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .glassTile(radius: 16)
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 6)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 10) {
                if !featured.isEmpty { heroCard(height: 176) }
                Group {
                    if gridMatches.isEmpty {
                        Text(emptyText).font(NF.body(15, .medium)).foregroundStyle(Neon.textDim).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        FitGrid(items: gridMatches, tile: { m, _ in
                            Button { ex.open(.match(m), frameID: m.id) } label: { GameCard(match: m) }
                                .buttonStyle(PressStyle())
                                .reportFrame(m.id)
                        }, onMore: { ex.open(.list, frameID: "more") })
                    }
                }
                .id(gridKey)
                .transition(.opacity)
            }
            .padding(.horizontal, 16)
            .animation(.snappy(duration: 0.22), value: gridKey)
        }
    }

    private func heroCard(height: CGFloat) -> some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(featured.enumerated()), id: \.element.id) { i, f in
                        Button { ex.open(.match(f), frameID: "hero") } label: { HeroCard(match: f) }
                            .buttonStyle(PressStyle())
                            .containerRelativeFrame(.horizontal)
                            .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding(get: { heroIndex as Int? }, set: { if let v = $0, v != heroIndex { heroIndex = v } }))
            .frame(height: height - 14)
            .reportFrame("hero")
            if featured.count > 1 {
                HStack(spacing: 5) {
                    ForEach(featured.indices, id: \.self) { i in
                        Capsule().fill(i == heroIndex ? Neon.cyan : Color.white.opacity(0.22)).frame(width: i == heroIndex ? 16 : 5, height: 4)
                    }
                }
                .frame(height: 8)
                .animation(.easeInOut(duration: 0.2), value: heroIndex)
            }
        }
        .frame(height: height)
    }

    private var emptyText: String {
        switch filter {
        case .live: return "Nothing live right now"
        case .starred: return "None of your starred games or teams play today"
        default: return "No games on this day"
        }
    }

    // MARK: Panel content

    private func panelTitle(_ p: HomePanel) -> String {
        switch p {
        case .match(let m): return m.group
        case .list: return "All games · \(visible.count)"
        }
    }

    private func trailing(_ p: HomePanel) -> AnyView {
        if case .match(let m) = p {
            return AnyView(Button { store.toggle(m) } label: {
                Image(systemName: store.isFavorite(m) ? "star.fill" : "star").font(.system(size: 15, weight: .bold))
                    .foregroundStyle(store.isFavorite(m) ? Neon.cyan : .white)
                    .frame(width: 38, height: 38).background(Color.white.opacity(0.10), in: Circle())
            }.buttonStyle(PressStyle()))
        }
        return AnyView(Color.clear.frame(width: 38, height: 38))
    }

    @ViewBuilder private func panelContent(_ p: HomePanel) -> some View {
        switch p {
        case .match(let m):
            MatchDetailView(match: m, embedded: true).id(m.id)
        case .list:
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(groups, id: \.0) { name, list in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(name.uppercased()).font(NF.label(11, .heavy)).tracking(1.5).foregroundStyle(Neon.textDim).padding(.horizontal, 6)
                            VStack(spacing: 0) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { idx, m in
                                    Button { ex.swap(.match(m)) } label: { MatchRow(match: m) }
                                        .buttonStyle(PressStyle())
                                    if idx < list.count - 1 { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, 76) }
                                }
                            }
                            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 10)
            }
            .scrollIndicators(.hidden)
        }
    }
}

// MARK: - Jumbo cards

struct GameCard: View {
    let match: Match
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                switch match.state {
                case .live:
                    Circle().fill(Neon.loss).frame(width: 6, height: 6)
                    Text(match.statusText.uppercased()).foregroundStyle(Neon.loss)
                case .upcoming:
                    Text((match.start.map { $0.formatted(.dateTime.hour().minute()) } ?? match.statusText).uppercased()).foregroundStyle(Neon.cyan)
                case .finished:
                    Text(match.statusText.uppercased()).foregroundStyle(Neon.textDim)
                }
                Spacer(minLength: 0)
            }
            .font(NF.label(11, .heavy)).tracking(0.8).lineLimit(1)
            row(match.away)
            row(match.home)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassTile()
    }

    private func row(_ s: Side) -> some View {
        let dim = match.state == .finished && !s.winner
        return HStack(spacing: 8) {
            LogoView(side: s, sport: match.sport, size: 28)
            Text(match.sport.isTennis ? (s.name.split(separator: " ").last.map(String.init) ?? s.name) : s.short)
                .font(NF.title(19, .heavy)).tracking(0.4).lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(dim ? Neon.textDim : .white)
            Spacer(minLength: 2)
            if !s.score.isEmpty {
                Text(match.sport.isTennis ? (s.lines.last ?? s.score) : s.score).font(NF.display(24, .black)).lineLimit(1)
                    .foregroundStyle(s.winner || match.state == .live ? Neon.cyan : (dim ? Neon.textDim : .white))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: s.score)
            }
        }
    }
}

struct HeroCard: View {
    let match: Match
    private var awayColor: Color { Color.team(match.away.colorHex, fallback: Neon.cyan) }
    private var homeColor: Color { Color.team(match.home.colorHex, fallback: Neon.magenta) }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(match.group.uppercased()).font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim).lineLimit(1)
                Spacer()
                if match.state == .live { LivePill(text: match.statusText.uppercased()) }
                else { Text(match.state == .upcoming ? "UP NEXT" : match.statusText.uppercased()).font(NF.label(11, .heavy)).tracking(1.2).foregroundStyle(Neon.textFaint) }
            }
            HStack(spacing: 0) {
                team(match.away)
                center.frame(maxWidth: .infinity)
                team(match.home)
            }
            if let o = match.odds, !o.isEmpty {
                Text(o).font(NF.label(11.5, .semibold)).foregroundStyle(Neon.textFaint).lineLimit(1)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            ZStack {
                shape.fill(Neon.surface.opacity(0.72))
                shape.fill(LinearGradient(colors: [awayColor.opacity(0.28), .clear, homeColor.opacity(0.28)], startPoint: .leading, endPoint: .trailing))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
            .strokeBorder(match.state == .live ? AnyShapeStyle(Neon.cyan.opacity(0.8)) : AnyShapeStyle(Color.white.opacity(0.15)), lineWidth: match.state == .live ? 1.4 : 1))
    }

    private func team(_ s: Side) -> some View {
        VStack(spacing: 4) {
            LogoView(side: s, sport: match.sport, size: 62)
            Text(match.sport.isTennis ? s.name : s.short).font(NF.title(20, .heavy)).tracking(0.5).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(width: 96)
    }

    @ViewBuilder private var center: some View {
        if match.state == .upcoming {
            Text(match.start.map { $0.formatted(.dateTime.hour().minute()) } ?? "TBD")
                .font(NF.display(40, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
        } else {
            HStack(spacing: 6) {
                Text(match.away.score).frame(maxWidth: .infinity, alignment: .trailing)
                Text("–").foregroundStyle(Neon.textFaint)
                Text(match.home.score).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(NF.display(44, .black)).lineLimit(1).minimumScaleFactor(0.5)
            .contentTransition(.numericText())
        }
    }
}

// MARK: - Calendar sheet

struct CalendarSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked = Date()

    var body: some View {
        VStack(spacing: 10) {
            DatePicker("", selection: $picked, displayedComponents: .date)
                .datePickerStyle(.graphical).tint(Neon.cyan).labelsHidden()
                .padding(.horizontal, 8)
            HStack(spacing: 10) {
                Button { picked = Date() } label: {
                    Text("TODAY").font(NF.title(17, .heavy)).tracking(1).foregroundStyle(Neon.cyan)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(Neon.cyan.opacity(0.14), in: Capsule())
                }
                Button { Haptic.tap(); store.select(date: picked); dismiss() } label: {
                    Text("GO").font(NF.title(17, .heavy)).tracking(1).foregroundStyle(Neon.black)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(Neon.cyan, in: Capsule())
                }
            }
            .buttonStyle(PressStyle())
            .padding(.horizontal, 16)
        }
        .padding(.top, 16).padding(.bottom, 10)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
        .preferredColorScheme(.dark)
        .onAppear { picked = store.date }
    }
}

// MARK: - Match row (flat; the group supplies the glass)

struct MatchRow: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("showOdds") private var showOdds = true
    let match: Match

    var body: some View {
        HStack(spacing: 10) {
            statusColumn.frame(width: 56)
            VStack(spacing: 10) {
                teamLine(match.away)
                teamLine(match.home)
            }
            Button { store.toggle(match) } label: {
                Image(systemName: store.isFavorite(match) ? "star.fill" : "star")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(store.isFavorite(match) ? Neon.cyan : Neon.textFaint)
                    .frame(width: 28, height: 40)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
        .overlay(alignment: .leading) {
            if match.state == .live { Capsule().fill(Neon.cyan).frame(width: 3, height: 34).padding(.leading, 4) }
        }
    }

    @ViewBuilder private var statusColumn: some View {
        VStack(spacing: 3) {
            switch match.state {
            case .live:
                Text("LIVE").font(NF.label(11, .heavy)).tracking(1.2).foregroundStyle(Neon.loss)
                Text(match.statusText).font(NF.label(12, .bold)).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            case .upcoming:
                Text(match.start.map { $0.formatted(.dateTime.hour().minute()) } ?? match.statusText)
                    .font(NF.display(18, .heavy)).foregroundStyle(Neon.cyan).lineLimit(1).minimumScaleFactor(0.7)
                if showOdds, let o = match.odds, !o.isEmpty {
                    Text(o).font(NF.label(10, .semibold)).foregroundStyle(Neon.textFaint).lineLimit(1).minimumScaleFactor(0.6)
                }
            case .finished:
                Text(match.statusText.uppercased()).font(NF.label(12, .heavy)).foregroundStyle(Neon.textDim)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            }
        }
    }

    private func teamLine(_ side: Side) -> some View {
        let dim = match.state == .finished && !side.winner
        return HStack(spacing: 10) {
            LogoView(side: side, sport: match.sport, size: 26)
            Text(side.name).font(NF.body(15, side.winner ? .bold : .semibold)).lineLimit(1)
                .foregroundStyle(dim ? Neon.textDim : .white)
            Spacer(minLength: 4)
            if match.sport.isTennis && !side.lines.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(side.lines.enumerated()), id: \.offset) { _, s in
                        Text(s).font(NF.display(19, .bold)).foregroundStyle(dim ? Neon.textDim : .white)
                    }
                }
                .fixedSize()
            } else if !side.score.isEmpty {
                Text(side.score).font(NF.display(24, .black)).lineLimit(1).fixedSize()
                    .foregroundStyle(side.winner || match.state == .live ? Neon.cyan : (dim ? Neon.textDim : .white))
                    .frame(minWidth: 30, alignment: .trailing)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: side.score)
            }
        }
    }
}
