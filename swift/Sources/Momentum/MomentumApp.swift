import SwiftUI

@main
struct MomentumApp: App {
    @StateObject private var store = Store()

    init() {
        AppLog.install()
        AppLog.write("MomentumApp.init args=\(CommandLine.arguments.dropFirst().joined(separator: " "))")
        let args = CommandLine.arguments
        if args.contains("--capture-boundary-test") {
            MainActor.assumeIsolated { exit(CaptureBoundaryTest.run()) }
        }
        if let i = args.firstIndex(of: "--capture-screens"), i + 1 < args.count {
            MainActor.assumeIsolated { ScreenRenderer.capture(to: args[i + 1]) }
            exit(0)
        }
        if let i = args.firstIndex(of: "--capture-selftest"), i + 1 < args.count {
            MainActor.assumeIsolated { exit(CaptureSelfTest.run(to: args[i + 1])) }
        }
        if let i = args.firstIndex(of: "--capture-addtask"), i + 1 < args.count {
            MainActor.assumeIsolated { exit(AddTaskSelfTest.run(to: args[i + 1])) }
        }
    }

    var body: some Scene {
        WindowGroup("Momentum") {
            RootView()
                .environmentObject(store)
                .frame(minWidth: 1024, minHeight: 680)
                .task {
                    // The capture clock belongs to the app, not to a screen: it
                    // starts here so a running task is captured whichever tab is
                    // open, with the window behind another app or closed.
                    AppLog.write("task: starting capture clock")
                    CaptureAgent.shared.start()
                    AppLog.write("task: capture clock started")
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
