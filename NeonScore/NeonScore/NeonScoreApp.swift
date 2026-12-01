import SwiftUI
import BackgroundTasks

@main
struct NeonScoreApp: App {
    @StateObject private var store = AppStore.shared

    init() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: "com.jesk.neonscore.refresh", using: nil) { task in
            Self.scheduleRefresh()
            let work = Task { @MainActor in
                await AppStore.shared.pollFavorites()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        let titleFont = UIFont(name: "BarlowCondensed-Bold", size: 22) ?? UIFont.boldSystemFont(ofSize: 20)
        nav.titleTextAttributes = [.foregroundColor: UIColor.white, .font: titleFont]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        let tab = UITabBarAppearance()
        tab.configureWithTransparentBackground()
        tab.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        tab.backgroundColor = UIColor(red: 0.03, green: 0.03, blue: 0.06, alpha: 0.55)
        let item = UITabBarItemAppearance()
        let tabFont = UIFont(name: "BarlowSemiCondensed-Bold", size: 11) ?? UIFont.systemFont(ofSize: 11, weight: .bold)
        item.normal.titleTextAttributes = [.font: tabFont]
        item.selected.titleTextAttributes = [.font: tabFont]
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: "com.jesk.neonscore.refresh")
        request.earliestBeginDate = Date(timeIntervalSinceNow: 5 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Neon.cyan)
        }
        .onChange(of: phase) { _, new in
            if new == .background { Self.scheduleRefresh() }
        }
    }
}
