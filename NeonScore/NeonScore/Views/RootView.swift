import SwiftUI

struct RootView: View {
    @State private var tab = 0
    @State private var visited: Set<Int> = [0]
    private let items: [(String, String)] = [
        ("Scores", "bolt.fill"), ("Favorites", "star.fill"), ("Standings", "list.number"),
        ("News", "newspaper.fill"), ("Parlay", "ticket.fill"), ("Search", "magnifyingglass")
    ]

    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()
            ForEach(0..<items.count, id: \.self) { i in
                if visited.contains(i) {
                    page(i)
                        .environment(\.tabActive, tab == i)
                        .opacity(tab == i ? 1 : 0)
                        .offset(x: tab == i ? 0 : (i < tab ? -22 : 22))
                        .allowsHitTesting(tab == i)
                        .accessibilityHidden(tab != i)
                }
            }
        }
        .animation(.easeOut(duration: 0.24), value: tab)
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FloatingTabBar(tab: tab, items: items) { i in
                visited.insert(i)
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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Sport.allCases) { sport in
                    let on = selection == sport
                    Button {
                        selection = sport
                        onChange(sport)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: sport.symbol).font(.system(size: 13, weight: .bold))
                            Text(sport.title.uppercased()).font(NF.title(17, .heavy)).tracking(1)
                        }
                        .padding(.horizontal, 15).padding(.vertical, 8)
                        .foregroundStyle(on ? Color.black : Color.white.opacity(0.9))
                        .background {
                            ZStack {
                                Capsule().fill(Color.white.opacity(0.07))
                                Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 1)
                                if on {
                                    Capsule().fill(Neon.gradient)
                                        .shadow(color: Neon.cyan.opacity(0.35), radius: 9)
                                        .matchedGeometryEffect(id: "sportPill", in: ns)
                                }
                            }
                        }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: selection)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}
