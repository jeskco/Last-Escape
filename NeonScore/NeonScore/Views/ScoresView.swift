import SwiftUI

enum ScoreFilter: String, CaseIterable, Identifiable {
    case all = "All", live = "Live", upcoming = "Upcoming", ended = "Final", starred = "Starred"
    var id: String { rawValue }
}

struct ScoresView: View {
    @EnvironmentObject var store: AppStore
    @State private var filter: ScoreFilter = .all
    @State private var showSettings = false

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

    private var groups: [(String, [Match])] {
        var order: [String] = []
        var dict: [String: [Match]] = [:]
        for m in visible {
            if dict[m.group] == nil { order.append(m.group) }
            dict[m.group, default: []].append(m)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    private var featured: [Match] {
        let live = store.matches.filter { $0.state == .live }
        let fav = store.matches.filter { store.involvesFavorite($0) && $0.state != .live }
        let soon = store.matches.filter { $0.state == .upcoming && !store.involvesFavorite($0) }
        return Array((live + fav + soon).prefix(6))
    }

    private var subtitle: String {
        let day = Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return liveCount > 0 ? "\(day)  ·  \(liveCount) live now" : day
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: store.sport)
                ScrollView {
                    VStack(spacing: 12) {
                        header
                        SportPicker(selection: Binding(get: { store.sport }, set: { _ in })) { s in
                            Sfx.play(.app); Haptic.tap(); filter = .all; store.select(s)
                        }
                        if !featured.isEmpty {
                            featuredSection.transition(.opacity.combined(with: .offset(y: -8)))
                        }
                        DateStrip()
                        FilterBar(selection: $filter, count: { matches(for: $0).count })

                        if store.usingDemo {
                            Label("Can't reach live scores — showing demo data", systemImage: "wifi.exclamationmark")
                                .font(NF.label(13, .semibold)).foregroundStyle(Neon.magenta)
                        }
                        content
                            .animation(.smooth(duration: 0.28), value: filter)
                    }
                    .animation(.smooth(duration: 0.3), value: store.matches.map(\.id))
                    .animation(.smooth(duration: 0.3), value: store.sport)
                    .containerRelativeFrame(.horizontal)
                    .padding(.vertical, 10)
                    .padding(.bottom, 30)
                }
                .contentMargins(.bottom, 100, for: .scrollContent)
                .refreshable { await store.load() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Match.self) { MatchDetailView(match: $0) }
            .navigationDestination(for: TeamInfo.self) { TeamView(team: $0) }
            .navigationDestination(for: PlayerInfo.self) { PlayerView(player: $0) }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            ScreenTitle(eyebrow: "NeonScore", title: "Scores", subtitle: subtitle)
            Spacer()
            Button { Haptic.tap(); showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.08), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
            }
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, 20)
    }

    private var featuredSection: some View {
        VStack(spacing: 8) {
            SectionTitle(text: liveCount > 0 ? "Featured · live" : "Featured", trailing: "\(featured.count) games")
                .padding(.horizontal, 16)
            if featured.count == 1, let m = featured.first {
                NavigationLink(value: m) { FeaturedCard(match: m) }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(featured) { m in
                            NavigationLink(value: m) { FeaturedCard(match: m) }
                                .buttonStyle(PressStyle())
                                .padding(.horizontal, 16)
                                .containerRelativeFrame(.horizontal)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if store.loading && store.matches.isEmpty {
            SkeletonList(count: 6, height: 96)
        } else if visible.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "sportscourt").font(.system(size: 44)).foregroundStyle(Neon.gradientDiag)
                Text(emptyText).font(NF.body(16, .medium)).foregroundStyle(Neon.textDim)
            }
            .padding(.top, 50)
        } else {
            ForEach(groups, id: \.0) { name, list in
                VStack(spacing: 10) {
                    SectionTitle(text: name, trailing: "\(list.count) \(list.count == 1 ? "game" : "games")")
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, match in
                        NavigationLink(value: match) { MatchRow(match: match) }
                            .buttonStyle(PressStyle())
                            .appear(idx)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var emptyText: String {
        switch filter {
        case .live: return "Nothing live right now"
        case .starred: return "None of your starred games or teams play today"
        default: return "No games on this day"
        }
    }
}

// MARK: - Filter bar

struct FilterBar: View {
    @Binding var selection: ScoreFilter
    var count: (ScoreFilter) -> Int
    @Namespace private var ns

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ScoreFilter.allCases) { f in
                    let on = selection == f
                    Button { Haptic.tap(); withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { selection = f } } label: {
                        HStack(spacing: 6) {
                            Text(f.rawValue.uppercased()).font(NF.title(16, .heavy)).tracking(1)
                            Text("\(count(f))").font(NF.label(12, .bold))
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background((on ? Color.black.opacity(0.18) : Color.white.opacity(0.10)), in: Capsule())
                        }
                        .padding(.horizontal, 13).padding(.vertical, 7)
                        .foregroundStyle(on ? Color.black : Color.white.opacity(0.85))
                        .background {
                            ZStack {
                                Capsule().fill(Color.white.opacity(0.07))
                                if on { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "filterPill", in: ns) }
                            }
                        }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Date strip

struct DateStrip: View {
    @EnvironmentObject var store: AppStore
    @Namespace private var ns
    private let days: [Date] = (-3...6).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: Date()) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(days, id: \.self) { day in
                        let on = Calendar.current.isDate(day, inSameDayAs: store.date)
                        Button { Haptic.tap(); store.select(date: day) } label: {
                            VStack(spacing: 1) {
                                Text(Calendar.current.isDateInToday(day) ? "TODAY" : day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                                    .font(NF.label(11, .heavy)).tracking(0.6)
                                Text(day.formatted(.dateTime.day())).font(NF.display(24, .heavy))
                            }
                            .frame(width: 52, height: 50)
                            .foregroundStyle(on ? Neon.black : Color.white)
                            .background {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07))
                                    RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.10))
                                    if on {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Neon.gradientDiag)
                                            .matchedGeometryEffect(id: "dayPill", in: ns)
                                    }
                                }
                            }
                        }
                        .buttonStyle(PressStyle())
                        .id(day)
                    }
                }
                .animation(.spring(response: 0.38, dampingFraction: 0.82), value: store.date)
                .padding(.horizontal, 16)
            }
            .onAppear {
                if let today = days.first(where: { Calendar.current.isDateInToday($0) }) { proxy.scrollTo(today, anchor: .center) }
            }
        }
    }
}

// MARK: - Featured card

struct FeaturedCard: View {
    let match: Match
    @State private var glow = false

    private var awayColor: Color { Color.team(match.away.colorHex, fallback: Neon.cyan) }
    private var homeColor: Color { Color.team(match.home.colorHex, fallback: Neon.magenta) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(spacing: 10) {
            HStack {
                Text(match.group.uppercased()).font(NF.label(12, .heavy)).tracking(1).foregroundStyle(Neon.textDim).lineLimit(1)
                Spacer()
                statusPill
            }
            HStack(alignment: .center, spacing: 0) {
                team(match.away)
                scoreBlock.frame(maxWidth: .infinity)
                team(match.home)
            }
            if let meta { Text(meta).font(NF.label(12, .semibold)).foregroundStyle(Neon.textFaint).lineLimit(1) }
        }
        .frame(maxWidth: .infinity)
        .padding(14)
        .background(
            ZStack {
                shape.fill(Neon.surface.opacity(0.86))
                shape.fill(LinearGradient(colors: [awayColor.opacity(0.34), .clear, homeColor.opacity(0.34)], startPoint: .leading, endPoint: .trailing))
                if let img = Art.backdrop(match.sport) {
                    GeometryReader { g in
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height).clipped().opacity(0.12)
                    }
                }
            }
            .clipShape(shape)
        )
        .overlay(shape.strokeBorder(match.state == .live ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.14)),
                                    lineWidth: match.state == .live ? 1.6 : 1))
        .shadow(color: match.state == .live ? Neon.magenta.opacity(glow ? 0.42 : 0.18) : Color.black.opacity(0.4), radius: 14, y: 6)
        .onAppear {
            if match.state == .live { withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { glow = true } }
        }
    }

    private var meta: String? {
        let bits = [match.odds, match.broadcast].compactMap { $0 }.filter { !$0.isEmpty }
        return bits.isEmpty ? nil : bits.joined(separator: "  ·  ")
    }

    @ViewBuilder private var statusPill: some View {
        if match.state == .live { LivePill(text: match.statusText.uppercased()) }
        else {
            Text(match.statusText.uppercased()).font(NF.label(12, .heavy)).tracking(0.8)
                .foregroundStyle(match.state == .finished ? Neon.textDim : Neon.cyan)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
    }

    private func team(_ s: Side) -> some View {
        VStack(spacing: 6) {
            LogoView(side: s, sport: match.sport, size: 52)
            Text(match.sport.isTennis ? s.name : s.short).font(NF.label(14, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            if let r = s.record { Text(r).font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1) }
        }
        .frame(width: 84)
    }

    @ViewBuilder private var scoreBlock: some View {
        if match.state == .upcoming {
            VStack(spacing: 2) {
                Text(match.start.map { $0.formatted(.dateTime.hour().minute()) } ?? "TBD")
                    .font(NF.display(34, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                Text("VS").font(NF.label(12, .heavy)).tracking(2).foregroundStyle(Neon.textFaint)
            }
        } else {
            HStack(spacing: 6) {
                Text(match.away.score).frame(maxWidth: .infinity, alignment: .trailing)
                Text("–").foregroundStyle(Neon.textFaint)
                Text(match.home.score).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(NF.display(42, .black)).lineLimit(1).minimumScaleFactor(0.5)
            .contentTransition(.numericText())
            .animation(.snappy, value: match.away.score + match.home.score)
        }
    }
}

// MARK: - Match row

struct MatchRow: View {
    @EnvironmentObject var store: AppStore
    @AppStorage("showOdds") private var showOdds = true
    let match: Match

    var body: some View {
        HStack(spacing: 0) {
            statusColumn.frame(width: 64)
            Rectangle().fill(Color.white.opacity(0.09)).frame(width: 1).padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 8) {
                teamLine(match.away)
                teamLine(match.home)
                if showOdds, let meta { Text(meta).font(NF.label(11, .semibold)).foregroundStyle(Neon.textFaint).lineLimit(1) }
            }
            .padding(.leading, 12)
            Button { store.toggle(match) } label: {
                Image(systemName: store.isFavorite(match) ? "star.fill" : "star")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(store.isFavorite(match) ? Neon.magenta : Neon.textFaint)
                    .frame(width: 32, height: 40)
            }
            .buttonStyle(.borderless)
        }
        .neonCard(highlight: match.state == .live, padding: 12, tint: match.state == .live ? match.sport.accent : nil)
    }

    private var meta: String? {
        let bits = [match.odds, match.broadcast].compactMap { $0 }.filter { !$0.isEmpty }
        return bits.isEmpty ? nil : bits.joined(separator: "  ·  ")
    }

    @ViewBuilder private var statusColumn: some View {
        VStack(spacing: 4) {
            switch match.state {
            case .live:
                LivePill(text: "LIVE")
                Text(match.statusText).font(NF.label(13, .bold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            case .upcoming:
                Text(match.start.map { $0.formatted(.dateTime.hour().minute()) } ?? match.statusText)
                    .font(NF.display(20, .heavy)).foregroundStyle(Neon.cyan).lineLimit(1).minimumScaleFactor(0.7)
                Text("SOON").font(NF.label(10, .heavy)).tracking(1.2).foregroundStyle(Neon.textFaint)
            case .finished:
                Text(match.statusText.uppercased()).font(NF.label(13, .heavy)).foregroundStyle(Neon.textDim)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            }
        }
        .padding(.trailing, 8)
    }

    private func teamLine(_ side: Side) -> some View {
        let dim = match.state == .finished && !side.winner
        return HStack(spacing: 10) {
            LogoView(side: side, sport: match.sport, size: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(side.name).font(NF.body(15, side.winner ? .bold : .semibold)).lineLimit(1)
                    .foregroundStyle(dim ? Neon.textDim : .white)
                if let r = side.record { Text(r).font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint) }
            }
            Spacer(minLength: 4)
            if match.sport.isTennis && !side.lines.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(side.lines.enumerated()), id: \.offset) { _, s in
                        Text(s).font(NF.display(20, .bold)).foregroundStyle(dim ? Neon.textDim : .white)
                    }
                }
                .fixedSize()
            } else if !side.score.isEmpty {
                Text(side.score).font(NF.display(28, .black)).lineLimit(1).fixedSize()
                    .foregroundStyle(side.winner || match.state == .live ? Neon.cyan : (dim ? Neon.textDim : .white))
                    .frame(minWidth: 36, alignment: .trailing)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: side.score)
            }
        }
    }
}
