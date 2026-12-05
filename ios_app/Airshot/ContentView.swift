import SwiftUI

struct ContentView: View {
    @StateObject private var screenshotMonitor = ScreenshotMonitor()
    @StateObject private var automationsViewModel = AutomationsViewModel()
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            FeedView(automationsViewModel: automationsViewModel)
                .tabItem {
                    Label("Feed", systemImage: "square.grid.2x2")
                }
                .tag(0)

            CollectionsView(automationsViewModel: automationsViewModel)
                .tabItem {
                    Label("Collections", systemImage: "folder")
                }
                .tag(1)

            AutomationsView(viewModel: automationsViewModel)
                .tabItem {
                    Label("Automations", systemImage: "bolt")
                }
                .badge(automationsViewModel.unreadTriggerCount)
                .tag(2)

            AskView()
                .tabItem {
                    Label("Ask", systemImage: "bubble.left")
                }
                .tag(3)
        }
        .tint(AppColors.accentPrimary)
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithDefaultBackground()
            appearance.backgroundEffect = UIBlurEffect(style: .systemThinMaterial)
            UITabBar.appearance().scrollEdgeAppearance = appearance
            UITabBar.appearance().standardAppearance = appearance

            screenshotMonitor.startMonitoring()
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == 2 {
                automationsViewModel.clearUnreadCount()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .automationDeepLink)) { _ in
            selectedTab = 2
            automationsViewModel.clearUnreadCount()
        }
        .onReceive(NotificationCenter.default.publisher(for: .appDidBecomeActive)) { _ in
            // App returned to foreground - check for new screenshots
            print("🔄 App became active - checking for missed screenshots")
            screenshotMonitor.checkForNewScreenshots()
        }
        .onReceive(NotificationCenter.default.publisher(for: .backgroundScreenshotCheck)) { _ in
            // Background fetch triggered - check for new screenshots
            print("⏰ Background fetch - checking for screenshots")
            screenshotMonitor.checkForNewScreenshots()
        }
        .environmentObject(screenshotMonitor)
        .overlay(alignment: .top) {
            if let trigger = automationsViewModel.latestTrigger {
                AutomationToastBanner(automation: trigger) {
                    selectedTab = 2
                    automationsViewModel.latestTrigger = nil
                } onDismiss: {
                    automationsViewModel.latestTrigger = nil
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .padding(.top, 50)
            }
        }
        .animation(.spring(response: 0.4), value: automationsViewModel.latestTrigger?.id)
    }
}
