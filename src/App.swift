import SwiftUI
import UIKit

@main
struct PoseApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup { ShootView().environmentObject(store).preferredColorScheme(.dark).statusBar(hidden: true).onAppear { UIApplication.shared.isIdleTimerDisabled = true } }
    }
}
