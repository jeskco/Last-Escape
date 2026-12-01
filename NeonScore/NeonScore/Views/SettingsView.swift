import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bgVideo2") private var bgVideo = false
    @State private var showTeamPicker = false
    @State private var themeName = ThemeStore.chosenName
    @AppStorage("bgTheme") private var bgTheme = "aurora"
    @AppStorage("sfx") private var sfx = true
    @AppStorage("uiSounds") private var uiSounds = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("showOdds") private var showOdds = true

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        teamThemeCard

                        VStack(spacing: 0) {
                            toggle("Animated background", "play.rectangle.fill", $bgVideo)
                            divider
                            toggle("Game sounds (scores, start, final)", "speaker.wave.2.fill", $sfx)
                            divider
                            toggle("App sounds (taps & browsing)", "hand.point.up.left.fill", $uiSounds)
                            divider
                            toggle("Haptics", "hand.tap.fill", $haptics)
                            divider
                            toggle("Show odds & TV on rows", "chart.line.uptrend.xyaxis", $showOdds)
                        }
                        .neonCard(padding: 6)

                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Background theme")
                            HStack(spacing: 10) {
                                themeCard("Aurora", "aurora", [Neon.cyan, Neon.violet, Neon.magenta])
                                themeCard("Ember", "ember", [Neon.gold, Color.orange, Neon.loss])
                            }
                        }
                        .neonCard()

                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Sound check")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach([SfxName.swish, .start, .buzzer, .horn, .crowd, .app], id: \.rawValue) { n in
                                        Button { Sfx.preview(n) } label: {
                                            Label(n.label, systemImage: "play.fill")
                                                .font(NF.label(13, .heavy))
                                                .padding(.horizontal, 12).padding(.vertical, 8)
                                                .background(Neon.cyan.opacity(0.16), in: Capsule())
                                                .foregroundStyle(Neon.cyan)
                                        }
                                        .buttonStyle(PressStyle())
                                    }
                                }
                            }
                        }
                        .neonCard()

                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(text: "Content pack")
                            aboutRow("Offline team logos", "\(LocalLogo.bundledCount / 2) teams")
                            aboutRow("Typefaces", "Big Shoulders · Barlow")
                            aboutRow("Backdrops", "6 sport scenes + 2 video themes")
                            aboutRow("Version", (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0") + " · build " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))
                        }
                        .neonCard()
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .scrollIndicators(.hidden)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.font(NF.label(16, .heavy))
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear { ThemeStore.shared.apply() }
    }

    private var teamThemeCard: some View {
        let (p, q) = ThemeStore.chosenColors()
        return Button { Haptic.tap(); showTeamPicker = true } label: {
            HStack(spacing: 14) {
                HStack(spacing: -8) {
                    Circle().fill(p).frame(width: 30, height: 30).overlay(Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: 2))
                    Circle().fill(q).frame(width: 30, height: 30).overlay(Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: 2))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("FAVORITE TEAM THEME").font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim)
                    Text(themeName.isEmpty ? "Soft black · no team" : themeName).font(NF.title(22, .heavy)).tracking(0.3)
                    Text("Accent colors follow your team. Applies when you close settings.").font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Neon.textFaint)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
        }
        .buttonStyle(PressStyle())
        .sheet(isPresented: $showTeamPicker, onDismiss: { themeName = ThemeStore.chosenName }) { TeamThemePicker() }
    }

    private func themeCard(_ title: String, _ key: String, _ colors: [Color]) -> some View {
        let on = bgTheme == key
        return Button { Haptic.tap(); bgTheme = key } label: {
            VStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(height: 54)
                Text(title.uppercased()).font(NF.label(13, .heavy)).tracking(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(on ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(on ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.10)), lineWidth: on ? 1.6 : 1))
        }
        .buttonStyle(PressStyle())
    }

    private var divider: some View { Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 52) }

    private func toggle(_ title: String, _ icon: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(Neon.cyan).frame(width: 24)
                Text(title).font(NF.body(16, .semibold))
            }
        }
        .tint(Neon.magenta)
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func aboutRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(NF.body(14, .medium)).foregroundStyle(Neon.textDim)
            Spacer()
            Text(value).font(NF.label(14, .bold)).multilineTextAlignment(.trailing).lineLimit(2)
        }
    }
}
