import AppKit
import SwiftUI

/// Runs the real launch path on a real account: sign in, refresh, start a task,
/// let the capture clock and the screen judge do their work, then report. Used by
/// the build so a crash that only happens when someone is signed in can be seen.
@MainActor
enum LaunchRepro {
    static func run(email: String, password: String) -> Int32 {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.accessory)
        AppLog.write("repro: starting for \(email)")
        let store = Store()
        var failed = false

        Task { @MainActor in
            store.email = email
            store.password = password
            await store.signIn()
            AppLog.write("repro: signed in=\(store.signedIn) tasks=\(store.state?.tasks.count ?? -1)")
            if let todo = (store.state?.tasks ?? []).first(where: { $0.state == "todo" }) {
                await store.start(todo)
                AppLog.write("repro: started task \(todo.title)")
            }
            CaptureAgent.shared.start()
            AppLog.write("repro: capture clock started, running=\(CaptureAgent.shared.running)")
        }

        // Let everything that a launch does happen, including a capture and a
        // judgement, for long enough that a delayed crash would show.
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        }
        AppLog.write("repro: survived 45s, signedIn=\(store.signedIn), captures=\(CaptureAgent.shared.shots.count), verdict=\(String(describing: FocusChecker.shared.lastVerdict))")
        print("REPRO survived 45s signedIn=\(store.signedIn) captures=\(CaptureAgent.shared.shots.count) verdict=\(String(describing: FocusChecker.shared.lastVerdict))")
        if !store.signedIn { failed = true }
        CaptureAgent.shared.stop()
        return failed ? 1 : 0
    }
}
