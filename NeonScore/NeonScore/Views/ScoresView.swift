import SwiftUI

enum ScoreFilter: String, CaseIterable, Identifiable {
    case all = "All", live = "Live", upcoming = "Upcoming", ended = "Final", starred = "Starred"
    var id: String { rawValue }
}

private enum HomePanel: Equatable {
    case match(Match)
    case list
}

private struct FramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

extension View {
    fileprivate func reportFrame(_ id: String) -> some View {
        background(GeometryReader { g in Color.clear.preference(key: FramesKey.self, value: [id: g.frame(in: .named("homeArea"))]) })
    }
}

/// One screen, no scrolling. Cards expand in place into full detail.
struct ScoresView: View {
    @EnvironmentObject var store: AppStore
    @State private var filter: ScoreFilter = .all
    @State private var showSettings = false
    @State private var showCalendar = false
    @State private var heroIndex = 0
    @State private var panel: HomePanel?
    @State private var panelFrom: CGRect = .zero
    @State private var expanded = false
    @State private var showContent = false
    @State private var frames: [String: CGRect] = [:]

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

    /// Changes only when the set of games on screen changes (new day, sport, filter, hero) - never on a score tick.
    private var gridKey: String { store.matches.map(\.id).joined(separator: ",") + "|" + filter.rawValue + "|" + (hero?.id ?? "") }

    private var hero: Match? { featured.indices.contains(heroIndex) ? featured[heroIndex] : featured.first }
    private var gridMatches: [Match] { visible.filter { $0.id != hero?.id } }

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
                    VStack(spacing: 2) {
                        header
                        SportPicker(selection: Binding(get: { store.sport }, set: { _ in }), onChange: { s in
                            Sfx.play(.app); Haptic.tap(); filter = .all; heroIndex = 0; close(animated: false); store.select(s)
                        }, inset: 0)
                    }
                    .padding(.horizontal, 20)
                    .background(alignment: .top) {
                        // blends into the screen: no card, just a soft fade behind the top band
                        LinearGradient(colors: [Neon.black.opacity(0.78), Neon.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
                            .padding(.horizontal, -20).padding(.bottom, -14).ignoresSafeArea(edges: .top)
                    }
                    controls
                    ZStack {
                        homeBody
                            .opacity(panel == nil ? 1 : (expanded ? 0 : 1))
                            .animation(.easeInOut(duration: 0.25), value: expanded)
                        if panel != nil { panelView }
                    }
                    .coordinateSpace(name: "homeArea")
                    .onPreferenceChange(FramesKey.self) { frames = $0 }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var header: some View {
        HStack(alignment: .center) {
            ScreenTitle(eyebrow: "", title: "Scores")
            Spacer()
            Button { Haptic.tap(); showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(.white.opacity(0.9))
                    .frame(width: 40, height: 40)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
            }
            .buttonStyle(PressStyle())
        }
    }

    // MARK: Controls

    private func stepDay(_ n: Int) {
        guard let d = Calendar.current.date(byAdding: .day, value: n, to: store.date) else { return }
        Haptic.tap(); Sfx.play(.app); close(animated: false); store.select(date: d)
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
                Button { Haptic.tap(); withAnimation(.easeInOut(duration: 0.25)) { filter = filter == .live ? .all : .live } } label: {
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
                    Button { Haptic.tap(); withAnimation(.easeInOut(duration: 0.25)) { filter = f } } label: {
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

    private let cardH: CGFloat = 96
    private let gap: CGFloat = 10

    @ViewBuilder private var homeBody: some View {
        if store.loading && store.matches.isEmpty {
            VStack(spacing: 10) { SkeletonCard(height: 170); SkeletonCard(height: 96); SkeletonCard(height: 96) }.padding(.horizontal, 16)
        } else if store.matches.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "sportscourt").font(.system(size: 44)).foregroundStyle(.white.opacity(0.35))
                Text("No games on this day").font(NF.body(16, .medium)).foregroundStyle(Neon.textDim)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            GeometryReader { geo in
                let heroH: CGFloat = 176
                let free = geo.size.height - (hero == nil ? 0 : heroH + gap)
                let rows = max(1, Int((free + gap) / (cardH + gap)))
                let cap = rows * 2
                let all = gridMatches
                let shown = all.count > cap ? Array(all.prefix(cap - 1)) : all
                let more = all.count - shown.count
                VStack(spacing: gap) {
                    if let h = hero { heroCard(h, height: heroH) }
                    Group {
                        if visible.isEmpty || (all.isEmpty && hero != nil && filter != .all && !visible.contains(where: { $0.id == hero?.id })) {
                            Text(emptyText).font(NF.body(15, .medium)).foregroundStyle(Neon.textDim).frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            let cells: [GridCell] = shown.map { .game($0) } + (more > 0 ? [.more(more)] : [])
                            let chunks = stride(from: 0, to: cells.count, by: 2).map { Array(cells[$0..<min($0 + 2, cells.count)]) }
                            VStack(spacing: gap) {
                                ForEach(Array(chunks.enumerated()), id: \.offset) { r, pair in
                                    HStack(spacing: gap) {
                                        ForEach(Array(pair.enumerated()), id: \.element.id) { c, cell in
                                            cellView(cell).riseIn(r * 2 + c)
                                        }
                                        if pair.count == 1 { Color.clear.frame(maxWidth: .infinity) }
                                    }
                                    .frame(height: cardH)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .id(gridKey)
                    .transition(.opacity)
                }
                .padding(.horizontal, 16)
                .animation(.easeInOut(duration: 0.28), value: gridKey)
            }
        }
    }

    private enum GridCell: Identifiable {
        case game(Match), more(Int)
        var id: String { switch self { case .game(let m): return m.id; case .more: return "more" } }
    }

    @ViewBuilder private func cellView(_ cell: GridCell) -> some View {
        switch cell {
        case .game(let m):
            Button { open(.match(m), frameID: m.id) } label: { GameCard(match: m) }
                .buttonStyle(PressStyle())
                .reportFrame(m.id)
                .transition(.opacity)
        case .more(let n):
            Button { open(.list, frameID: "more") } label: {
                VStack(spacing: 4) {
                    Image(systemName: "square.grid.2x2.fill").font(.system(size: 26, weight: .semibold)).foregroundStyle(Neon.cyan)
                    Text("+\(n) MORE").font(NF.title(17, .heavy)).tracking(1)
                    Text("tap to open all").font(NF.label(10.5, .medium)).foregroundStyle(Neon.textFaint)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .glassTile()
            }
            .buttonStyle(PressStyle())
            .reportFrame("more")
        }
    }

    private func heroCard(_ m: Match, height: CGFloat) -> some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(featured.enumerated()), id: \.element.id) { i, f in
                        Button { open(.match(f), frameID: "hero") } label: { HeroCard(match: f) }
                            .buttonStyle(PressStyle())
                            .containerRelativeFrame(.horizontal)
                            .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding(get: { heroIndex as Int? }, set: { if let v = $0 { heroIndex = v } }))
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

    // MARK: Expand in place

    private func open(_ p: HomePanel, frameID: String) {
        Haptic.tap(); Sfx.play(.app)
        panelFrom = frames[frameID] ?? CGRect(x: 16, y: 0, width: 160, height: cardH)
        panel = p
        expanded = false; showContent = false
        AmbientPlayer.shared.setActive(false)
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { expanded = true }
        }
        // heavy detail content only appears once the card has finished growing
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) {
            if panel != nil && expanded { withAnimation(.easeOut(duration: 0.22)) { showContent = true } }
        }
    }

    private func close(animated: Bool = true) {
        guard panel != nil else { return }
        if !animated { panel = nil; expanded = false; showContent = false; resumeAmbient(); return }
        Haptic.tap()
        withAnimation(.easeIn(duration: 0.12)) { showContent = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.9)) { expanded = false }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !expanded { panel = nil; resumeAmbient() } }
    }

    private func resumeAmbient() {
        if UserDefaults.standard.object(forKey: "bgVideo") as? Bool ?? true { AmbientPlayer.shared.setActive(true) }
    }

    private var panelView: some View {
        GeometryReader { geo in
            let target = CGRect(x: 12, y: 0, width: geo.size.width - 24, height: geo.size.height)
            let r = expanded ? target : panelFrom
            let shape = RoundedRectangle(cornerRadius: expanded ? 30 : 22, style: .continuous)
            ZStack(alignment: .top) {
                shape.fill(Neon.surface.opacity(0.97))
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .top, endPoint: .bottom))
                VStack(spacing: 0) {
                    HStack {
                        Button { close() } label: {
                            Image(systemName: "chevron.down").font(.system(size: 15, weight: .heavy))
                                .frame(width: 38, height: 38).background(Color.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(PressStyle())
                        Spacer()
                        Text(panelTitle.uppercased()).font(NF.label(12, .heavy)).tracking(1.6).foregroundStyle(Neon.textDim).lineLimit(1)
                        Spacer()
                        if case .match(let m) = panel {
                            Button { store.toggle(m) } label: {
                                Image(systemName: store.isFavorite(m) ? "star.fill" : "star").font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(store.isFavorite(m) ? Neon.cyan : .white)
                                    .frame(width: 38, height: 38).background(Color.white.opacity(0.10), in: Circle())
                            }
                            .buttonStyle(PressStyle())
                        } else { Color.clear.frame(width: 38, height: 38) }
                    }
                    .padding(.horizontal, 10).padding(.top, 10)
                    if showContent { panelContent.transition(.opacity) }
                    else { Spacer(minLength: 0) }
                }
                .opacity(expanded ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: expanded)
            }
            .frame(width: r.width, height: r.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .position(x: r.midX, y: r.midY)
        }
    }

    private var panelTitle: String {
        switch panel {
        case .match(let m): return m.group
        case .list: return "All games · \(visible.count)"
        case nil: return ""
        }
    }

    @ViewBuilder private var panelContent: some View {
        switch panel {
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
                                    Button { withAnimation(.easeInOut(duration: 0.25)) { panel = .match(m) } } label: { MatchRow(match: m) }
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
        case nil: EmptyView()
        }
    }
}

extension View {
    /// Frosted glass tile used by the home cards.
    func glassTile(radius: CGFloat = 22) -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack {
                shape.fill(Neon.surface.opacity(0.72))
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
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
