import SwiftUI

@main
struct MomentumApp: App {
    @StateObject private var store = Store()

    init() {
        let args = CommandLine.arguments
        if args.contains("--capture-boundary-test") {
            MainActor.assumeIsolated { exit(CaptureBoundaryTest.run()) }
        }
        if let i = args.firstIndex(of: "--capture-screens"), i + 1 < args.count {
            MainActor.assumeIsolated { ScreenRenderer.capture(to: args[i + 1]) }
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("Momentum") {
            RootView()
                .environmentObject(store)
                .frame(minWidth: 1024, minHeight: 680)
                .task {
                    await store.refresh()
                    store.startSync()
                    await UpdateCheck.shared.check()
                    await BlockReminders.shared.askPermission()
                }
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Momentum") {
                Button("Refresh") { Task { await store.refresh() } }
                    .keyboardShortcut("r")
            }
        }
    }
}
