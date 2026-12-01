import SwiftUI

struct RootView: View {
    @State private var tab = 0
    private let items: [(String, String)] = [
        ("Scores", "bolt.fill"), ("Favorites", "star.fill"), ("Standings", "list.number"),
        ("News", "newspaper.fill"), ("Parlay", "ticket.fill"), ("Search", "magnifyingglass")
    ]

    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()
            // Only the visible tab is alive: hidden tabs no longer burn CPU, memory or animations.
            page(tab)
                .id(tab)
                .environment(\.tabActive, true)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.24), value: tab)
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) {
            FloatingTabBar(tab: tab, items: items) { i in
                tab = i
            }
        }
    }

    @ViewBuilder private func page(_ i: Int) -> some View {
        switch i {
        case 0: ScoresView()
        case 1: FavoritesView()
        case 2: StandingsView()
        case 3: NewsView()
        case 4: ParlayView(active: tab == 4)
        default: SearchView()
        }
    }
}

struct FloatingTabBar: View {
    let tab: Int
    let items: [(String, String)]
    var onSelect: (Int) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<items.count, id: \.self) { i in
                let on = tab == i
                Button {
                    if tab != i { Sfx.play(.app); Haptic.tap(); onSelect(i) }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: items[i].1).font(.system(size: 17, weight: .bold))
                            .symbolEffect(.bounce, value: on)
                        Text(items[i].0.uppercased()).font(NF.label(9.5, .heavy)).tracking(0.5).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Neon.cyan : Color.white.opacity(0.55))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.10))
                                .matchedGeometryEffect(id: "tabPill", in: ns)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Neon.black.opacity(0.55))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
        .padding(.horizontal, 12).padding(.bottom, 4)
    }
}

struct SportPicker: View {
    @Binding var selection: Sport
    var onChange: (Sport) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Sport.allCases) { sport in
                let on = selection == sport
                Button {
                    selection = sport
                    onChange(sport)
                } label: {
                    LeagueLogo(sport: sport)
                    .frame(maxWidth: .infinity).frame(height: 46)
                    .foregroundStyle(on ? Neon.cyan : Color.white.opacity(0.85))
                    .opacity(on ? 1 : 0.72)
                    .background {
                        ZStack {
                            Capsule().fill(Color.white.opacity(0.07))
                            Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
                            if on {
                                Capsule().fill(Neon.cyan.opacity(0.16))
                                    .overlay(Capsule().strokeBorder(Neon.cyan, lineWidth: 1.4))
                                    .shadow(color: Neon.cyan.opacity(0.35), radius: 8)
                                    .matchedGeometryEffect(id: "sportPill", in: ns)
                            }
                        }
                    }
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(sport.fullName)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: selection)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }
}


/// The league's own logo (loaded once, cached); falls back to the sport symbol if it can't load.
struct LeagueLogo: View {
    let sport: Sport
    private var url: URL? {
        let key: String
        switch sport { case .nba: key = "nba"; case .nfl: key = "nfl"; case .mlb: key = "mlb"; case .nhl: key = "nhl"; case .atp: key = "atp"; case .wta: key = "wta" }
        return URL(string: "https://a.espncdn.com/i/teamlogos/leagues/500/\(key).png")
    }
    var body: some View {
        AsyncImage(url: url) { phase in
            if let img = phase.image {
                img.resizable().scaledToFit().padding(.vertical, 6).padding(.horizontal, 4)
            } else {
                ZStack {
                    Image(systemName: sport.symbol).font(.system(size: 20, weight: .bold))
                    if sport == .atp || sport == .wta {
                        Text(sport == .atp ? "♂" : "♀").font(.system(size: 11, weight: .heavy)).offset(x: 13, y: 10)
                    }
                }
            }
        }
    }
}
