import SwiftUI
import AVFoundation
import ImageIO
import UIKit

// MARK: - Palette

enum Neon {
    // Accents follow the favorite team picked in Settings (two colors). Neutral silver until a team is chosen.
    static var cyan: Color { ThemeStore.primary }
    static var magenta: Color { ThemeStore.secondary }
    static var violet: Color { ThemeStore.primary.opacity(0.85) }
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.29)
    static let win = Color(red: 0.22, green: 0.95, blue: 0.63)
    static let loss = Color(red: 1.0, green: 0.33, blue: 0.42)
    // Soft black
    static let black = Color(red: 0.055, green: 0.055, blue: 0.065)
    static let surface = Color(red: 0.105, green: 0.105, blue: 0.12)
    static let surfaceHigh = Color(red: 0.15, green: 0.15, blue: 0.17)
    static let textDim = Color.white.opacity(0.62)
    static let textFaint = Color.white.opacity(0.38)
    static var gradient: LinearGradient { LinearGradient(colors: [cyan, magenta], startPoint: .leading, endPoint: .trailing) }
    static var gradientDiag: LinearGradient { LinearGradient(colors: [cyan, magenta], startPoint: .topLeading, endPoint: .bottomTrailing) }
}

/// Holds the favorite-team accent pair. Changes are applied (and the UI rebuilt) when `apply()` runs.
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var version = 0

    private static let d = UserDefaults.standard
    static var primary: Color = load("themeP", fallback: Color(red: 0.86, green: 0.88, blue: 0.93), fromPrimary: nil)
    static var secondary: Color = load("themeS", fallback: Color(red: 0.55, green: 0.60, blue: 0.70), fromPrimary: nil)

    /// What is stored right now (may be newer than what is displayed until apply()).
    static var chosenName: String { d.string(forKey: "themeTeamName") ?? "" }
    static var chosenID: String { d.string(forKey: "themeTeamID") ?? "" }
    static func chosenColors() -> (Color, Color) {
        (load("themeP", fallback: Color(red: 0.86, green: 0.88, blue: 0.93), fromPrimary: nil),
         load("themeS", fallback: Color(red: 0.55, green: 0.60, blue: 0.70), fromPrimary: nil))
    }

    private static func load(_ key: String, fallback: Color, fromPrimary: Color?) -> Color {
        guard let hex = d.string(forKey: key), let c = bright(hex) else { return fallback }
        return c
    }

    /// Team colors are often near black: lift them so they read on the soft black UI.
    static func bright(_ hex: String?) -> Color? {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        var r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if lum < 0.42 {
            let t = min(1.0, (0.42 - lum) / (1 - lum) + 0.1)
            r += (1 - r) * t; g += (1 - g) * t; b += (1 - b) * t
        }
        return Color(red: r, green: g, blue: b)
    }

    func choose(_ t: TeamInfo?) {
        let d = UserDefaults.standard
        guard let t else {
            d.removeObject(forKey: "themeP"); d.removeObject(forKey: "themeS")
            d.removeObject(forKey: "themeTeamName"); d.removeObject(forKey: "themeTeamID"); return
        }
        let p = t.color ?? "ffffff"
        var s = t.alt ?? "ffffff"
        if s.lowercased() == p.lowercased() { s = "ffffff" }
        d.set(p, forKey: "themeP"); d.set(s, forKey: "themeS")
        d.set(t.name, forKey: "themeTeamName"); d.set(t.id, forKey: "themeTeamID")
    }

    func apply() {
        Self.primary = Self.load("themeP", fallback: Color(red: 0.86, green: 0.88, blue: 0.93), fromPrimary: nil)
        Self.secondary = Self.load("themeS", fallback: Color(red: 0.55, green: 0.60, blue: 0.70), fromPrimary: nil)
        version += 1
    }
}

// MARK: - Fonts (Barlow family bundled in the app)

enum NF {
    enum Family: String {
        case body = "Barlow"
        case condensed = "BarlowCondensed"
        case semi = "BarlowSemiCondensed"
    }

    static func font(_ family: Family, _ weight: Font.Weight, _ size: CGFloat) -> Font {
        let suffix: String
        if weight == .black { suffix = "Black" }
        else if weight == .heavy { suffix = "ExtraBold" }
        else if weight == .bold { suffix = "Bold" }
        else if weight == .semibold { suffix = "SemiBold" }
        else if weight == .medium { suffix = "Medium" }
        else { suffix = "Regular" }
        return Font.custom("\(family.rawValue)-\(suffix)", size: size)
    }

    /// Big condensed numbers and headlines.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font { font(.condensed, weight, size) }
    /// Labels, chips, table headers.
    static func label(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font { font(.semi, weight, size) }
    /// Screen titles and section headers (Big Shoulders Display - tall scoreboard lettering).
    static func title(_ size: CGFloat, _ weight: Font.Weight = .black) -> Font {
        let n = weight == .black ? "Black" : (weight == .bold ? "Bold" : "ExtraBold")
        return Font.custom("BigShouldersDisplay-\(n)", size: size)
    }
    /// Regular reading text.
    static func body(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { font(.body, weight, size) }
}

extension Color {
    init?(hex: String?) {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// Team colors from ESPN are often near-black; lift them so they glow on the dark UI.
    static func team(_ hex: String?, fallback: Color) -> Color {
        guard var h = hex?.trimmingCharacters(in: .whitespaces), !h.isEmpty else { return fallback }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return fallback }
        var r = Double((v >> 16) & 0xFF) / 255
        var g = Double((v >> 8) & 0xFF) / 255
        var b = Double(v & 0xFF) / 255
        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
        if lum < 0.30 {
            let t = min(1.0, (0.30 - lum) / (1 - lum) + 0.15)
            r += (1 - r) * t; g += (1 - g) * t; b += (1 - b) * t
        }
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Bundled art, logos, audio, video

enum Art {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>(); c.countLimit = 3; return c
    }()

    static func image(_ name: String, ext: String = "jpg") -> UIImage? {
        if let hit = cache.object(forKey: name as NSString) { return hit }
        guard let url = Bundle.main.url(forResource: name, withExtension: ext) else { return nil }
        // Decode once at screen size (the shipped art is 1290x2796) so it never re-decodes while scrolling.
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true,
                                     kCGImageSourceThumbnailMaxPixelSize: 1200]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: name as NSString)
        return img
    }

    static func backdrop(_ sport: Sport) -> UIImage? { image("bg_" + (sport.isTennis ? "tennis" : sport.rawValue)) }
}

enum LocalLogo {
    private static let cache = NSCache<NSString, UIImage>()

    /// Team logos are downloaded at build time and shipped inside the app (see scripts/fetch_logos.sh).
    static func image(sport: Sport, id: String, maxPixel: CGFloat) -> UIImage? {
        let key = "\(sport.rawValue)_\(id)_\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let base = "logo_\(sport.rawValue)_\(id)"
        guard let url = Bundle.main.url(forResource: base + "_dark", withExtension: "png")
                ?? Bundle.main.url(forResource: base, withExtension: "png"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: key)
        return img
    }

    static var bundledCount: Int {
        (Bundle.main.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("logo_") }.count
    }
}

final class AmbientPlayer {
    static let shared = AmbientPlayer()
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var theme = ""

    private init() {
        setTheme(UserDefaults.standard.string(forKey: "bgTheme") ?? "aurora")
    }

    /// "aurora" (cyan / magenta) or "ember" (orange / crimson); both are bundled loops.
    func setTheme(_ name: String) {
        guard name != theme else { return }
        let file = name == "ember" ? "aurora_ember" : "aurora"
        guard let url = Bundle.main.url(forResource: file, withExtension: "mp4") else { return }
        theme = name
        let wasPlaying = player.rate > 0
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.allowsExternalPlayback = false
        if wasPlaying { player.play() }
    }

    func setActive(_ on: Bool) {
        if on { player.play() } else { player.pause() }
    }
}

final class PlayerHostView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct AmbientVideoView: UIViewRepresentable {
    func makeUIView(context: Context) -> PlayerHostView {
        let view = PlayerHostView()
        view.playerLayer.player = AmbientPlayer.shared.player
        view.playerLayer.videoGravity = .resizeAspectFill
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ uiView: PlayerHostView, context: Context) {}
}

enum SfxName: String {
    case app, swish, start, buzzer, horn, crowd, star, whoosh
    var label: String {
        switch self {
        case .app: return "App tap"
        case .swish: return "Swish"
        case .start: return "Whistle"
        case .buzzer: return "Buzzer"
        case .horn: return "Horn"
        case .crowd: return "Crowd"
        case .star: return "Favorite"
        case .whoosh: return "Whoosh"
        }
    }
    /// Interface sounds (taps, browsing) have their own switch.
    var isInterface: Bool { self == .app || self == .whoosh || self == .star }
}

final class Sfx {
    static let shared = Sfx()
    private var players: [String: AVAudioPlayer] = [:]

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    static func play(_ name: SfxName) {
        let key = name.isInterface ? "uiSounds" : "sfx"
        let enabled = UserDefaults.standard.object(forKey: key) as? Bool ?? true
        guard enabled else { return }
        shared.fire(name)
    }

    /// Plays regardless of the settings switches (used by "Sound check").
    static func preview(_ name: SfxName) { shared.fire(name) }

    /// Sound for a scoring play: net swish for basketball, horn for hockey, crowd for everything else.
    static func score(_ sport: Sport) {
        switch sport {
        case .nba: play(.swish)
        case .nhl: play(.horn)
        default: play(.crowd)
        }
    }

    private func fire(_ name: SfxName) {
        let key = name.rawValue
        if players[key] == nil, let url = Bundle.main.url(forResource: "sfx_\(key)", withExtension: "wav") {
            players[key] = try? AVAudioPlayer(contentsOf: url)
            players[key]?.prepareToPlay()
        }
        guard let p = players[key] else { return }
        switch name {
        case .app, .whoosh: p.volume = 0.6
        case .star: p.volume = 0.7
        default: p.volume = 0.9
        }
        p.currentTime = 0
        p.play()
    }
}

enum Haptic {
    private static var enabled: Bool { UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true }
    static func tap() { if enabled { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func success() { if enabled { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
}

// MARK: - Tab activity (inactive tabs stop doing expensive work)

private struct TabActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var tabActive: Bool {
        get { self[TabActiveKey.self] }
        set { self[TabActiveKey.self] = newValue }
    }
}

// MARK: - Backgrounds & surfaces

struct NeonBackground: View {
    var sport: Sport? = nil
    @AppStorage("bgVideo2") private var bgVideo = false
    @AppStorage("bgTheme") private var bgTheme = "aurora"
    @Environment(\.scenePhase) private var phase
    @Environment(\.tabActive) private var tabActive

    var body: some View {
        ZStack {
            Neon.black
            if bgVideo && tabActive { AmbientVideoView().opacity(0.30) }
            // soft glow in the two team colors
            RadialGradient(colors: [Neon.cyan.opacity(0.20), .clear], center: .topLeading, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [Neon.magenta.opacity(0.14), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 460)
            if let sport, let img = Art.backdrop(sport) {
                GeometryReader { g in
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height).clipped().opacity(0.08)
                }
            }
            LinearGradient(colors: [Neon.black.opacity(0.5), Neon.black.opacity(0.1), Neon.black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .onAppear {
            AmbientPlayer.shared.setTheme(bgTheme)
            AmbientPlayer.shared.setActive(bgVideo && phase == .active)
        }
        .onChange(of: bgTheme) { _, t in AmbientPlayer.shared.setTheme(t) }
        .onChange(of: bgVideo) { _, on in AmbientPlayer.shared.setActive(on && phase == .active) }
        .onChange(of: phase) { _, p in AmbientPlayer.shared.setActive(bgVideo && p == .active) }
    }
}

struct NeonCard: ViewModifier {
    var highlight = false
    var padding: CGFloat = 14
    var tint: Color? = nil

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return content
            .padding(padding)
            .background(
                ZStack {
                    shape.fill(Neon.surface.opacity(0.80))
                    if let tint {
                        shape.fill(LinearGradient(colors: [tint.opacity(0.24), .clear], startPoint: .leading, endPoint: .trailing))
                    }
                }
            )
            .overlay(
                shape.strokeBorder(
                    highlight
                        ? AnyShapeStyle(Neon.gradient)
                        : AnyShapeStyle(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)], startPoint: .top, endPoint: .bottom)),
                    lineWidth: highlight ? 1.5 : 1)
            )
            .shadow(color: highlight ? Neon.magenta.opacity(0.28) : .clear, radius: highlight ? 14 : 0, y: 4)
    }
}

extension View {
    func neonCard(highlight: Bool = false, padding: CGFloat = 14, tint: Color? = nil) -> some View {
        modifier(NeonCard(highlight: highlight, padding: padding, tint: tint))
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

struct SectionTitle: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            Capsule().fill(Neon.gradient).frame(width: 3, height: 15)
            Text(text.uppercased()).font(NF.title(18, .heavy)).tracking(1.6).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
            Spacer()
            if let trailing { Text(trailing).font(NF.label(12, .semibold)).foregroundStyle(Neon.textFaint) }
        }
        .padding(.horizontal, 4)
    }
}

struct LivePill: View {
    @State private var on = false
    var text = "LIVE"
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Neon.magenta).frame(width: 7, height: 7).opacity(on ? 1 : 0.3)
            Text(text).font(NF.label(12, .heavy)).foregroundStyle(Neon.magenta).lineLimit(1)
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Neon.magenta.opacity(0.16), in: Capsule())
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever()) { on = true } }
    }
}

struct InfoChip: View {
    let icon: String
    let text: String
    var tint: Color = Neon.cyan
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(tint)
            Text(text).font(NF.label(12, .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Color.white.opacity(0.07), in: Capsule())
    }
}

struct LogoView: View {
    var url: URL?
    var fallback: String
    var size: CGFloat = 34
    var sport: Sport? = nil
    var teamId: String? = nil
    var playerSide: Side? = nil
    var playerSport: Sport? = nil

    init(url: URL?, fallback: String, size: CGFloat = 34, sport: Sport? = nil, teamId: String? = nil) {
        self.url = url; self.fallback = fallback; self.size = size; self.sport = sport; self.teamId = teamId
    }

    init(side: Side, sport: Sport, size: CGFloat = 34) {
        self.init(url: side.logo, fallback: side.short, size: size, sport: sport.hasTeams ? sport : nil, teamId: side.id)
        if sport.isTennis { playerSide = side; playerSport = sport }
    }

    var body: some View {
        Group {
            if let ps = playerSide, let psp = playerSport {
                PlayerPhoto(name: ps.name, id: ps.id, sport: psp, size: size, flag: ps.logo)
            } else if let sport, let teamId, let img = LocalLogo.image(sport: sport, id: teamId, maxPixel: size * 3) {
                Image(uiImage: img).resizable().scaledToFit()
            } else if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit()
                    default: placeholder
                    }
                }
            } else { placeholder }
        }
        .frame(width: size, height: size)
    }

    private var placeholder: some View {
        Circle().fill(Neon.surfaceHigh)
            .overlay(Text(String(fallback.prefix(3))).font(NF.label(size * 0.32, .heavy)).foregroundStyle(Neon.cyan))
    }
}

struct Headshot: View {
    let url: URL?
    let name: String
    var size: CGFloat = 40
    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else if phase.error != nil { WikiPhoto(name: name, initials: initialsText, size: size) }
                    else { initials }
                }
            } else { initials }
        }
        .frame(width: size, height: size)
        .background(Neon.surfaceHigh)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }
    private var initialsText: String { String(name.split(separator: " ").prefix(2).compactMap { $0.first }) }
    private var initials: some View {
        let parts = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return Text(String(parts)).font(NF.label(size * 0.34, .heavy)).foregroundStyle(Neon.cyan)
    }
}


// MARK: - Motion helpers

/// Fades and lifts a view in, staggered by its index in a list.
struct AppearModifier: ViewModifier {
    var index: Int
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 14)
            .scaleEffect(shown ? 1 : 0.985, anchor: .top)
            .onAppear {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86).delay(Double(min(index, 10)) * 0.03)) { shown = true }
            }
    }
}

/// Opacity-only entrance: nothing slides or jumps.
struct FadeInModifier: ViewModifier {
    var index: Int
    @State private var shown = false
    func body(content: Content) -> some View {
        content.opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.35).delay(Double(min(index, 8)) * 0.03)) { shown = true } }
    }
}
extension View { func fadeIn(_ i: Int = 0) -> some View { modifier(FadeInModifier(index: i)) } }

/// Gentle entrance: fades in while settling up a few points, staggered. GPU-only (opacity, offset, scale).
struct RiseInModifier: ViewModifier {
    var index: Int
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 10)
            .scaleEffect(shown ? 1 : 0.97)
            .onAppear { withAnimation(.spring(response: 0.34, dampingFraction: 0.86).delay(0.02 + Double(min(index, 9)) * 0.028)) { shown = true } }
    }
}
extension View { func riseIn(_ i: Int = 0) -> some View { modifier(RiseInModifier(index: i)) } }

struct Shimmer: ViewModifier {
    @State private var phase: CGFloat = -1
    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { g in
                    LinearGradient(colors: [.clear, Color.white.opacity(0.14), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.6)
                        .offset(x: phase * g.size.width * 1.6)
                }
                .clipped()
                .allowsHitTesting(false)
            )
            .onAppear { withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 } }
    }
}

extension View {
    func appear(_ index: Int = 0) -> some View { modifier(AppearModifier(index: index)) }
    func shimmer() -> some View { modifier(Shimmer()) }
}

/// Placeholder card shown while a list loads.
struct SkeletonCard: View {
    var height: CGFloat = 84
    var body: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .frame(height: height)
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
            .shimmer()
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct SkeletonList: View {
    var count = 5
    var height: CGFloat = 84
    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { _ in SkeletonCard(height: height) }
        }
        .padding(.horizontal, 16)
    }
}
