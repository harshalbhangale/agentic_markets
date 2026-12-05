import SwiftUI
import UserNotifications
import BackgroundTasks

class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        
        // Register background tasks
        registerBackgroundTasks()
        
        return true
    }
    
    // MARK: - Background Tasks
    
    private func registerBackgroundTasks() {
        // Register background fetch task
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: "com.airshot.screenshot-check",
            using: nil
        ) { task in
            self.handleScreenshotCheck(task: task as! BGAppRefreshTask)
        }
    }
    
    private func handleScreenshotCheck(task: BGAppRefreshTask) {
        // Schedule next background fetch
        scheduleScreenshotCheck()
        
        task.expirationHandler = {
            task.setTaskCompleted(success: false)
        }
        
        // Post notification to trigger screenshot check
        Task { @MainActor in
            NotificationCenter.default.post(
                name: .backgroundScreenshotCheck,
                object: nil
            )
            
            // Give it 5 seconds to complete
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            task.setTaskCompleted(success: true)
        }
    }
    
    func scheduleScreenshotCheck() {
        let request = BGAppRefreshTaskRequest(identifier: "com.airshot.screenshot-check")
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60) // 30 minutes
        
        do {
            try BGTaskScheduler.shared.submit(request)
            print("✅ Background fetch scheduled")
        } catch {
            print("❌ Could not schedule background fetch: \(error)")
        }
    }

    // MARK: - Notifications
    
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        return [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        if let _ = userInfo["automation_id"] as? String {
            NotificationCenter.default.post(
                name: .automationDeepLink,
                object: nil
            )
        }
    }
}

extension Notification.Name {
    static let automationDeepLink = Notification.Name("automationDeepLink")
    static let backgroundScreenshotCheck = Notification.Name("backgroundScreenshotCheck")
    static let appDidBecomeActive = Notification.Name("appDidBecomeActive")
}

@main
struct AirshotApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = true
    @ObservedObject private var privy = PrivyManager.shared
    @State private var isCheckingAuth = true

    var body: some Scene {
        WindowGroup {
            Group {
                if !hasCompletedOnboarding {
                    OnboardingView()
                } else if isCheckingAuth {
                    ZStack {
                        AppColors.background.ignoresSafeArea()
                        ProgressView()
                            .tint(AppColors.accentPrimary)
                    }
                } else if privy.isSignedIn {
                    ContentView()
                } else {
                    AuthView()
                }
            }
            .task {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
                await PrivyManager.shared.restore()
                isCheckingAuth = false
            }
            .onChange(of: scenePhase) { oldPhase, newPhase in
                handleScenePhaseChange(from: oldPhase, to: newPhase)
            }
        }
    }
    
    // MARK: - Scene Phase Handling
    
    private func handleScenePhaseChange(from oldPhase: ScenePhase, to newPhase: ScenePhase) {
        switch newPhase {
        case .active:
            print("📱 App became active - checking for new screenshots")
            NotificationCenter.default.post(name: .appDidBecomeActive, object: nil)
            
        case .background:
            print("🌙 App entered background - scheduling background fetch")
            appDelegate.scheduleScreenshotCheck()
            
        case .inactive:
            print("⏸️ App became inactive")
            
        @unknown default:
            break
        }
    }
}
