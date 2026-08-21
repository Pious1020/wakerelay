import CloudKit
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor var cloudChangeHandler: (() async -> Void)?

    @MainActor
    private func handleCloudChangeWhenReady() async -> Bool {
        for _ in 0..<20 {
            if let cloudChangeHandler {
                await cloudChangeHandler()
                return true
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        guard CKNotification(fromRemoteNotificationDictionary: userInfo) != nil else {
            completionHandler(.noData)
            return
        }
        Task { @MainActor in
            let refreshed = await handleCloudChangeWhenReady()
            completionHandler(refreshed ? .newData : .noData)
        }
    }
}
