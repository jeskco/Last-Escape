import SwiftUI
import AVKit
import WebKit

/// In-app article reader. The whole story page is rebuilt as cards: media, headline, the gist,
/// story sections, quotes, photo galleries and more stories, all inside NeonScore.
struct ArticleView: View {
    let article: Article
    var embedded = false
    @State private var content: ArticleContent?
    @State private var loading = true
    @State private var related: [Article] = []

    private var videos: [ArticleVideo] {
        if let v = content?.videos, !v.isEmpty { return v }
        if let u = article.videoURL { return [ArticleVideo(url: u, title: article.headline, poster: article.image)] }
        return []
    }

    var body: some View {
        ZStack {
            if !embedded { NeonBackground() }
            reader
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let link = article.link {
                    ShareLink(item: link) { Image(systemName: "square.and.arrow.up").foregroundStyle(Neon.cyan) }
                }
            }
        }
        .task {
            content = try? await ESPNService.shared.articleContent(article)
            loading = false
        }
        .task {
            guard let sport = article.sport else { return }
            let list = (try? await ESPNService.shared.news(sport)) ?? []
            related = Array(list.filter { $0.id != article.id }.prefix(8))
        }
    }

    // MARK: Layout

    private var readMinutes: Int? {
        let words = (content?.blocks ?? []).reduce(0) { n, b in
            if case .text(_, let t) = b { return n + t.split(separator: " ").count }
            return n
        }
        return words > 80 ? max(1, Int((Double(words) / 210).rounded())) : nil
    }

    private var reader: some View {
        ScrollView {
            VStack(spacing: 14) {
                mediaCard.padding(.horizontal, 16)
                headlineCard.padding(.horizontal, 16)
                if !article.summary.isEmpty { gistCard.padding(.horizontal, 16) }
                if loading {
                    VStack(spacing: 10) { SkeletonCard(height: 120); SkeletonCard(height: 120) }.padding(.horizontal, 16)
                } else {
                    ForEach(sections(content?.blocks ?? [])) { sec in
                        sectionView(sec).padding(.horizontal, 16)
                    }
                    if !(content?.hasText ?? false) { noStoryCard.padding(.horizontal, 16) }
                }
                if !related.isEmpty { relatedRow }
                if let link = article.link {
                    ShareLink(item: link) {
                        Label("Share this story", systemImage: "square.and.arrow.up")
                            .font(NF.title(17, .heavy)).tracking(1)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .foregroundStyle(Neon.cyan)
                            .background(Neon.cyan.opacity(0.13), in: Capsule())
                    }
                    .padding(.horizontal, 16)
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.top, 4).padding(.bottom, 30)
        }
        .contentMargins(.bottom, embedded ? 16 : 76, for: .scrollContent)
    }

    /// Shown for video-only stories: our own page, never the ESPN site.
    private var noStoryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("ABOUT THIS STORY").font(NF.label(11, .heavy)).tracking(1.6).foregroundStyle(Neon.cyan)
            Text(videos.first?.title ?? article.headline).font(NF.body(16, .semibold)).fixedSize(horizontal: false, vertical: true)
            Text("This one is a video report with no written article. More stories on the same sport are below.")
                .font(NF.body(14)).foregroundStyle(Neon.textDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 14)
    }

    @ViewBuilder private var mediaCard: some View {
        if !videos.isEmpty {
            VStack(spacing: 12) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { i, v in InlineVideo(video: v, autoplay: i == 0) }
            }
        } else if let img = article.image {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                .overlay { RemoteImage(url: img) }
                .overlay { LinearGradient(colors: [.clear, Color.black.opacity(0.35)], startPoint: .center, endPoint: .bottom) }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.14)))
                .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
        }
    }

    private var headlineCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let sport = article.sport {
                    Text(sport.title).font(NF.label(11, .heavy)).tracking(1).foregroundStyle(Neon.black)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(sport.accent, in: Capsule())
                }
                if article.isVideo {
                    Label("VIDEO", systemImage: "play.fill").font(NF.label(11, .heavy)).tracking(1).foregroundStyle(Neon.magenta)
                }
                Spacer(minLength: 0)
                if let m = readMinutes {
                    Label("\(m) min read", systemImage: "clock").font(NF.label(11, .semibold)).foregroundStyle(Neon.textDim)
                }
            }
            Text(article.headline).font(NF.title(34, .black)).tracking(0.3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let by = content?.byline, !by.isEmpty {
                    Text(by.uppercased()).font(NF.label(12, .heavy)).tracking(0.8).foregroundStyle(Neon.cyan).lineLimit(1)
                }
                if let d = article.published {
                    Text(d.formatted(.relative(presentation: .named))).font(NF.label(12, .semibold)).foregroundStyle(Neon.magenta)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 16)
    }

    private var gistCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Capsule().fill(Neon.gradient).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text("THE GIST").font(NF.label(11, .heavy)).tracking(1.6).foregroundStyle(Neon.cyan)
                Text(article.summary).font(NF.body(16, .semibold)).foregroundStyle(.white.opacity(0.94))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 14)
    }

    // MARK: Sections

    private struct GalleryItem: Identifiable, Hashable { var id: URL { url }; let url: URL; let caption: String? }
    private enum StoryPart: Identifiable {
        case text(Int, String?, [String])
        case quote(Int, String)
        case gallery(Int, [GalleryItem])
        var id: Int {
            switch self { case .text(let i, _, _), .quote(let i, _), .gallery(let i, _): return i }
        }
    }

    private func sections(_ blocks: [ArticleBlock]) -> [StoryPart] {
        var out: [StoryPart] = []
        var title: String? = nil
        var paras: [String] = []
        var gallery: [GalleryItem] = []
        var n = 0
        func flushText() {
            if !paras.isEmpty { out.append(.text(n, title, paras)); n += 1 }
            title = nil; paras = []
        }
        func flushGallery() {
            if !gallery.isEmpty { out.append(.gallery(n, gallery)); n += 1; gallery = [] }
        }
        for b in blocks {
            switch b {
            case .heading(_, let t): flushGallery(); flushText(); title = t
            case .text(_, let t):
                flushGallery(); paras.append(t)
                if paras.count >= 4 { flushText() }
            case .quote(_, let t): flushGallery(); flushText(); out.append(.quote(n, t)); n += 1
            case .image(_, let u, let c): flushText(); gallery.append(GalleryItem(url: u, caption: c))
            }
        }
        flushText(); flushGallery()
        return out
    }

    @ViewBuilder private func sectionView(_ sec: StoryPart) -> some View {
        switch sec {
        case .text(_, let title, let paras):
            VStack(alignment: .leading, spacing: 10) {
                if let title { Text(title).font(NF.title(24, .heavy)).tracking(0.4).fixedSize(horizontal: false, vertical: true) }
                ForEach(Array(paras.enumerated()), id: \.offset) { _, t in
                    Text(t).font(NF.body(16, .regular)).lineSpacing(5).foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .neonCard(padding: 16)
        case .quote(_, let t):
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "quote.opening").font(.system(size: 20, weight: .black)).foregroundStyle(Neon.magenta)
                Text(t).font(NF.body(18, .semibold)).italic().foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .neonCard(highlight: true, padding: 16)
        case .gallery(_, let items):
            galleryCard(items)
        }
    }

    @ViewBuilder private func galleryCard(_ items: [GalleryItem]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            if items.count == 1, let it = items.first {
                Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                    .overlay { RemoteImage(url: it.url) }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.12)))
                if let c = it.caption, !c.isEmpty {
                    Text(c).font(NF.label(12, .medium)).foregroundStyle(Neon.textFaint).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Label("\(items.count) PHOTOS", systemImage: "photo.on.rectangle.angled")
                    .font(NF.label(11, .heavy)).tracking(1.2).foregroundStyle(Neon.cyan)
                TabView {
                    ForEach(items) { it in
                        RemoteImage(url: it.url)
                            .overlay(alignment: .bottomLeading) {
                                if let c = it.caption, !c.isEmpty {
                                    Text(c).font(NF.label(12, .semibold)).foregroundStyle(.white).lineLimit(2)
                                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                        .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                                }
                            }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                .frame(height: 230)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.12)))
            }
        }
    }

    // MARK: More stories

    private var relatedTitle: String {
        if let sport = article.sport { return "More from " + sport.title }
        return "More stories"
    }

    private var relatedRow: some View {
        VStack(spacing: 10) {
            SectionTitle(text: relatedTitle).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(related) { a in
                        NavigationLink(value: a) { relatedCard(a) }.buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func relatedCard(_ a: Article) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(width: 210, height: 118)
                .overlay { RemoteImage(url: a.image) }
                .overlay(alignment: .topTrailing) {
                    if a.isVideo {
                        Image(systemName: "play.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(Neon.magenta.opacity(0.9), in: Circle()).padding(8)
                    }
                }
                .clipped()
            Text(a.headline).font(NF.body(14, .bold)).multilineTextAlignment(.leading).lineLimit(3)
                .padding(10).frame(width: 210, height: 72, alignment: .topLeading)
        }
        .background(Neon.surface.opacity(0.85))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.12)))
    }
}

/// Silent looping preview (used on the news hero card for video stories).
struct MutedPreview: UIViewRepresentable {
    let url: URL

    final class Coordinator {
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerHostView {
        let v = PlayerHostView()
        let c = context.coordinator
        c.player.isMuted = true
        c.player.allowsExternalPlayback = false
        c.looper = AVPlayerLooper(player: c.player, templateItem: AVPlayerItem(url: url))
        v.playerLayer.player = c.player
        v.playerLayer.videoGravity = .resizeAspectFill
        v.isUserInteractionEnabled = false
        c.player.play()
        return v
    }

    func updateUIView(_ uiView: PlayerHostView, context: Context) {}

    static func dismantleUIView(_ uiView: PlayerHostView, coordinator: Coordinator) {
        coordinator.player.pause()
        coordinator.looper?.disableLooping()
    }
}

/// An image that always fits the width it is given (never pushes the layout wider).
struct RemoteImage: View {
    let url: URL?
    var body: some View {
        Color.clear
            .overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Neon.surfaceHigh }
                }
            }
            .clipped()
    }
}

struct InlineVideo: View {
    let video: ArticleVideo
    var autoplay = false
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color.black
                if let player { VideoPlayer(player: player) }
                else { ProgressView().tint(Neon.cyan) }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.14)))
            if let t = video.title, !t.isEmpty {
                Label(t, systemImage: "play.rectangle.fill").font(NF.label(12, .semibold)).foregroundStyle(Neon.textDim).lineLimit(2)
            }
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if player == nil {
                let p = AVPlayer(url: video.url)
                player = p
                if autoplay { p.play() }
            }
        }
        .onDisappear {
            player?.pause()
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        }
    }
}

struct ArticleWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.allowsBackForwardNavigationGestures = true
        web.scrollView.showsVerticalScrollIndicator = false
        web.scrollView.showsHorizontalScrollIndicator = false
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
