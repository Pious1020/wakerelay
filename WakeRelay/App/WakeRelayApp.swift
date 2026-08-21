import SwiftUI

@main
struct WakeRelayApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .task {
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
                        return
                    }
                    appDelegate.cloudChangeHandler = {
                        await model.start()
                        await model.refresh()
                    }
                    await model.start()
                }
        }
    }
}
