import SwiftUI

struct RootView: View {
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            ScoresView().tabItem { Label("Scores", systemImage: "bolt.fill") }.tag(0)
            FavoritesView().tabItem { Label("Favorites", systemImage: "star.fill") }.tag(1)
            StandingsView().tabItem { Label("Standings", systemImage: "list.number") }.tag(2)
            NewsView().tabItem { Label("News", systemImage: "newspaper.fill") }.tag(3)
            SearchView().tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(4)
        }
        .onChange(of: tab) { _, _ in Sfx.play(.tick); Haptic.tap() }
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
