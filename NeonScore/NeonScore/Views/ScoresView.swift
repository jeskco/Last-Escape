import SwiftUI

enum ScoreFilter: String, CaseIterable, Identifiable {
    case all = "All", live = "Live", upcoming = "Upcoming", ended = "Final", starred = "Starred"
    var id: String { rawValue }
}

struct ScoresView: View {
    @EnvironmentObject var store: AppStore
    @State private var filter: ScoreFilter = .all
    @State private var showSettings = false
    @State private var showCalendar = false
    @State private var featuredID: String?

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
        let day = store.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return day
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: store.sport)
                ScrollView {
                    VStack(spacing: 16) {
                        header
                        SportPicker(selection: Binding(get: { store.sport }, set: { _ in })) { s in
                            Sfx.play(.app); Haptic.tap(); filter = .all; store.select(s)
                        }
                        controls
                        if !featured.isEmpty {
                            featuredSection.transition(.opacity)
                        }
                        if store.usingDemo {
                            Label("Can't reach live scores — showing demo data", systemImage: "wifi.exclamationmark")
                                .font(NF.label(13, .semibold)).foregroundStyle(Neon.magenta)
                        }
                        content
                            .opacity(store.switching ? 0.35 : 1)
                            .animation(.easeInOut(duration: 0.25), value: store.switching)
                            .animation(.easeInOut(duration: 0.28), value: filter)
                    }
                    .animation(.easeInOut(duration: 0.3), value: store.matches.map(\.id))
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
            .sheet(isPresented: $showCalendar) { CalendarSheet().environmentObject(store) }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            ScreenTitle(eyebrow: "", title: "Scores", subtitle: subtitle)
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
        .padding(.horizontal, 20)
    }

    // MARK: One slim control row: day stepper + live shortcut + filter menu

    private func stepDay(_ n: Int) {
        guard let d = Calendar.current.date(byAdding: .day, value: n, to: store.date) else { return }
        Haptic.tap(); Sfx.play(.app); store.select(date: d)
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

    // MARK: Featured: slim cards, the next one peeks in

    private var featuredSection: some View {
        VStack(spacing: 6) {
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
                                .id(m.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $featuredID)
                HStack(spacing: 5) {
                    ForEach(featured) { m in
                        Capsule().fill(m.id == (featuredID ?? featured.first?.id) ? Neon.cyan : Color.white.opacity(0.22))
                            .frame(width: m.id == (featuredID ?? featured.first?.id) ? 16 : 5, height: 4)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: featuredID)
            }
        }
    }

    @ViewBuilder private var content: some View {
        if store.loading && store.matches.isEmpty {
            SkeletonList(count: 6, height: 70)
        } else if visible.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "sportscourt").font(.system(size: 40)).foregroundStyle(.white.opacity(0.35))
                Text(emptyText).font(NF.body(16, .medium)).foregroundStyle(Neon.textDim)
            }
            .padding(.top, 40)
        } else {
            ForEach(groups, id: \.0) { name, list in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(name.uppercased()).font(NF.label(12, .heavy)).tracking(1.6).foregroundStyle(Neon.textDim)
                        Spacer()
                        Text("\(list.count)").font(NF.label(12, .bold)).foregroundStyle(Neon.textFaint)
                    }
                    .padding(.horizontal, 6)
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { idx, match in
                            NavigationLink(value: match) { MatchRow(match: match) }
                                .buttonStyle(PressStyle())
                            if idx < list.count - 1 {
                                Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, 76)
                            }
                        }
                    }
                    .background(.ultraThinMaterial.opacity(0.55), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .background(Neon.surface.opacity(0.45), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                    .fadeIn(0)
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
        HStack(spacing: 6) {
            ForEach(ScoreFilter.allCases) { f in
                let on = selection == f
                Button { Haptic.tap(); withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { selection = f } } label: {
                    VStack(spacing: 0) {
                        Text(f.rawValue.uppercased()).font(NF.title(14, .heavy)).tracking(0.4)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(count(f))").font(NF.label(11, .bold)).opacity(on ? 0.7 : 0.5)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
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

// MARK: - Featured card (slim)

struct FeaturedCard: View {
    let match: Match

    private var awayColor: Color { Color.team(match.away.colorHex, fallback: Neon.cyan) }
    private var homeColor: Color { Color.team(match.home.colorHex, fallback: Neon.magenta) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        HStack(spacing: 0) {
            team(match.away)
            center.frame(maxWidth: .infinity)
            team(match.home)
        }
        .padding(.horizontal, 12).padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Neon.surface.opacity(0.45))
                shape.fill(LinearGradient(colors: [awayColor.opacity(0.22), .clear, homeColor.opacity(0.22)], startPoint: .leading, endPoint: .trailing))
            }
        )
        .overlay(shape.strokeBorder(match.state == .live ? AnyShapeStyle(Neon.cyan.opacity(0.8)) : AnyShapeStyle(Color.white.opacity(0.14)), lineWidth: match.state == .live ? 1.4 : 1))
    }

    private func team(_ s: Side) -> some View {
        VStack(spacing: 5) {
            LogoView(side: s, sport: match.sport, size: 46)
            Text(match.sport.isTennis ? s.name : s.short).font(NF.title(17, .heavy)).tracking(0.5).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(width: 78)
    }

    @ViewBuilder private var center: some View {
        VStack(spacing: 3) {
            if match.state == .live { LivePill(text: match.statusText.uppercased()) }
            else {
                Text(match.state == .upcoming ? "UP NEXT" : match.statusText.uppercased())
                    .font(NF.label(10.5, .heavy)).tracking(1.4).foregroundStyle(Neon.textFaint)
            }
            if match.state == .upcoming {
                Text(match.start.map { $0.formatted(.dateTime.hour().minute()) } ?? "TBD")
                    .font(NF.display(30, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack(spacing: 6) {
                    Text(match.away.score).frame(maxWidth: .infinity, alignment: .trailing)
                    Text("–").foregroundStyle(Neon.textFaint)
                    Text(match.home.score).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(NF.display(32, .black)).lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            }
        }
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
