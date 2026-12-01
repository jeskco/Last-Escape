import SwiftUI

struct RootView: View {
    @State private var tab = 0
    @ObservedObject private var theme = ThemeStore.shared
    private let items: [(String, String)] = [
        ("Scores", "bolt.fill"), ("Favorites", "star.fill"), ("Standings", "list.number"),
        ("News", "newspaper.fill"), ("Parlay", "ticket.fill"), ("Search", "magnifyingglass")
    ]

    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()
            // Only the visible tab is alive: hidden tabs no longer burn CPU, memory or animations.
            page(tab)
                .id("\(tab)-\(theme.version)")
                .environment(\.tabActive, true)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.16), value: tab)
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) {
            FloatingTabBar(tab: tab, items: items) { i in
                tab = i
            }
            .id(theme.version)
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

/// Floating tab bar. No resting bubble: the active tab is just lit (cyan icon + label, glowing beam on the bar's edge).
/// Press and slide a finger across and a glass lens appears over the icons and text, only while you drag.
struct FloatingTabBar: View {
    let tab: Int
    let items: [(String, String)]
    var onSelect: (Int) -> Void
    @State private var hover: Int?
    @GestureState private var touching = false
    private let pad: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let slot = (geo.size.width - pad * 2) / CGFloat(items.count)
            let shown = hover ?? tab
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(0..<items.count, id: \.self) { i in
                        let on = shown == i
                        VStack(spacing: 4) {
                            Image(systemName: items[i].1).font(.system(size: 20, weight: on ? .bold : .medium))
                                .shadow(color: on ? Neon.cyan.opacity(0.9) : .clear, radius: 7)
                                .scaleEffect(on ? 1.15 : 1)
                            Text(items[i].0.uppercased()).font(NF.label(8.5, .heavy)).tracking(0.9).lineLimit(1).minimumScaleFactor(0.7)
                                .opacity(on ? 1 : 0.55)
                        }
                        .foregroundStyle(on ? Neon.cyan : Color.white.opacity(0.5))
                        .frame(width: slot, height: 60)
                    }
                }
                .padding(.horizontal, pad)
                // beam on the top edge marks the active tab (a line, not a bubble)
                Capsule().fill(Neon.cyan)
                    .frame(width: slot * 0.42, height: 3)
                    .shadow(color: Neon.cyan, radius: 6)
                    .offset(x: pad + slot * CGFloat(shown) + slot * 0.29, y: 0)
                // glass lens, drawn above icons and labels, only while sliding
                if touching {
                    Capsule().fill(Color.white.opacity(0.10))
                        .overlay(Capsule().strokeBorder(LinearGradient(colors: [Color.white.opacity(0.7), Neon.cyan.opacity(0.4)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2))
                        .shadow(color: Neon.cyan.opacity(0.4), radius: 10)
                        .frame(width: slot + 6, height: 56)
                        .offset(x: pad + slot * CGFloat(shown) - 3, y: 2)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, st, _ in st = true }
                    .onChanged { v in
                        let i = index(v.location.x, slot: slot)
                        if hover != i { hover = i; Haptic.tap() }
                    }
                    .onEnded { v in
                        let i = index(v.location.x, slot: slot)
                        hover = nil
                        if i != tab { Sfx.play(.app); onSelect(i) }
                    }
            )
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: shown)
            .animation(.spring(response: 0.28, dampingFraction: 0.78), value: touching)
        }
        .frame(height: 60)
        .background {
            let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Neon.black.opacity(0.6))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private func index(_ x: CGFloat, slot: CGFloat) -> Int {
        min(items.count - 1, max(0, Int((x - pad) / slot)))
    }
}

/// Sport navigation: bare glass logos on a hairline, a glowing marker slides under the active one. Not buttons-in-boxes.
struct SportPicker: View {
    @Binding var selection: Sport
    var onChange: (Sport) -> Void
    var inset: CGFloat = 16
    @Namespace private var ns

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Sport.allCases) { sport in
                    let on = selection == sport
                    LeagueLogo(sport: sport, tint: on ? Neon.cyan : .white)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .scaleEffect(on ? 1.12 : 0.92)
                        .opacity(on ? 1 : 0.55)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard selection != sport else { return }
                            selection = sport
                            onChange(sport)
                        }
                        .accessibilityLabel(sport.fullName)
                        .accessibilityAddTraits(.isButton)
                }
            }
            ZStack {
                Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
                HStack(spacing: 0) {
                    ForEach(Sport.allCases) { sport in
                        ZStack {
                            if selection == sport {
                                Capsule().fill(Neon.cyan).frame(width: 34, height: 3)
                                    .shadow(color: Neon.cyan, radius: 6)
                                    .matchedGeometryEffect(id: "sportMarker", in: ns)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(height: 3)
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: selection)
        .padding(.horizontal, inset)
    }
}

/// Official league mark, turned into a translucent single-tone "glass" logo so it blends into the background.
struct LeagueLogo: View {
    let sport: Sport
    var tint: Color = .white
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .colorMultiply(tint).opacity(0.88)
            } else {
                Image(systemName: sport.symbol).font(.system(size: 22, weight: .bold)).foregroundStyle(tint.opacity(0.85))
            }
        }
        .task(id: sport) { image = await LeagueLogoStore.shared.image(for: sport) }
    }
}

actor LeagueLogoStore {
    static let shared = LeagueLogoStore()
    private var memory: [Sport: UIImage] = [:]

    private func candidates(_ s: Sport) -> [String] {
        switch s {
        case .nba: return ["https://a.espncdn.com/i/teamlogos/leagues/500/nba.png"]
        case .nfl: return ["https://a.espncdn.com/i/teamlogos/leagues/500/nfl.png"]
        case .mlb: return ["https://a.espncdn.com/i/teamlogos/leagues/500/mlb.png"]
        case .nhl: return ["https://a.espncdn.com/i/teamlogos/leagues/500/nhl.png"]
        case .atp: return ["https://upload.wikimedia.org/wikipedia/en/thumb/3/3f/ATP_Tour_logo.svg/640px-ATP_Tour_logo.svg.png",
                           "https://en.wikipedia.org/wiki/Special:FilePath/ATP_Tour_logo.svg?width=640",
                           "https://a.espncdn.com/i/teamlogos/leagues/500/atp.png"]
        case .wta: return ["https://en.wikipedia.org/wiki/Special:FilePath/WTA_Tour_logo.svg?width=640",
                           "https://en.wikipedia.org/wiki/Special:FilePath/WTA_logo.svg?width=640",
                           "https://commons.wikimedia.org/wiki/Special:FilePath/WTA_Tour_logo.svg?width=640",
                           "https://a.espncdn.com/i/teamlogos/leagues/500/wta.png"]
        }
    }

    private func file(_ s: Sport) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("league-\(s.rawValue).png")
    }

    func image(for s: Sport) async -> UIImage? {
        if let m = memory[s] { return m }
        if let d = try? Data(contentsOf: file(s)), let img = UIImage(data: d) { memory[s] = img; return img }
        for c in candidates(s) {
            guard let url = URL(string: c) else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = 12
            req.setValue("NeonScore/2.0", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let raw = UIImage(data: data), let glass = Self.glassify(raw) else { continue }
            if let png = glass.pngData() { try? png.write(to: file(s)) }
            memory[s] = glass
            return glass
        }
        return nil
    }

    /// Flatten the logo to a soft light monochrome while keeping its shape and transparency.
    private static func glassify(_ img: UIImage) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        let maxSide: CGFloat = 220
        let scale = min(1, maxSide / CGFloat(max(cg.width, cg.height)))
        let w = max(1, Int(CGFloat(cg.width) * scale)), h = max(1, Int(CGFloat(cg.height) * scale))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: px.count, by: 4) {
            let a = Double(px[i + 3]) / 255
            if a == 0 { continue }
            let r = Double(px[i]) / 255 / a, g = Double(px[i + 1]) / 255 / a, b = Double(px[i + 2]) / 255 / a
            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            let v = min(1, 0.55 + luma * 0.45)          // lift dark logos so they read on dark glass
            let out = UInt8(min(255, v * a * 255))
            px[i] = out; px[i + 1] = out; px[i + 2] = out
        }
        guard let outCG = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCG)
    }
}
