import SwiftUI

@main
struct MuseSwitcherApp: App {
    @StateObject private var store = AccountStore()
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: appLanguage))
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        // Refresh the accounts.json cookie mirror before
                        // suspension. The logins themselves live in each
                        // account's persistent data store; saveAllCookies
                        // runs under a background task so the async cookie
                        // reads are not cut off half-way.
                        WebViewManager.shared.saveAllCookies(into: store)
                    }
                }
        }
    }
}
