import SwiftUI

@main
struct RaptureBoardTVApp: App {
    @UIApplicationDelegateAdaptor(RemoteNotificationRouter.self) private var notifications

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.environment["TILE_DEMO"] == "1" {
                TileDemoScreen()
            } else {
                BoardScreen()
            }
            #else
            BoardScreen()
            #endif
        }
    }
}
