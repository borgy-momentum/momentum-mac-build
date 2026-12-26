import AppKit
import Foundation
import SwiftUI

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var state: AppState?
    @Published var commands: [CommandItem] = []
    @Published var commandError: String?
    @Published var loading = false
    @Published var error: String?
    @Published var signedIn = false
    @Published var email = ""
    @Published var password = ""
    @Published var offline = false
    @Published var finishSheetTask: TaskItem?
    @Published var celebration: Celebration?
    @Published var celebrationTask: TaskItem?
    /// The plus, from Today or Tasks: one sheet, one flow.
    @Published var showAddTask = false
    /// A title carried into the sheet, when the plus is opened from elsewhere.
    @Published var pendingTaskTitle: String?
    @Published var lastSync: Date?

    /// The app's own clock, republished every second while it runs. Anything on
    /// screen that is derived from the time of day (the running task's stopwatch,
    /// how long a block has left, a block turning from planned to running) reads
    /// this instead of asking Date() once and freezing there: publishing it redraws
    /// those views, so the numbers move on their own without any navigation.
    @Published var now = Date()

    private var clockTimer: Timer?
    private var syncTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    /// Live sync: while the app is active, poll the shared state every few seconds
    /// and refetch the moment the window comes back to the front, so a change made
    /// on the phone or the web shows up here without a reload.
    func startSync() {
        guard syncTimer == nil else { return }
        let timer = Timer(timeInterval: 5, repeats: true) { _ in
            Task { @MainActor in
                guard NSApp.isActive, Store.shared.signedIn else { return }
                await Store.shared.refreshQuietly()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        syncTimer = timer
        startClock()

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in await Store.shared.refreshQuietly() }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in await Store.shared.refreshQuietly() }
        })
    }

    /// One tick a second, for as long as the app is open. A repeating Timer on the
    /// main run loop in .common mode keeps firing while the window is being resized
    /// or a menu is open, so the stopwatch never stalls behind a drag.
    func startClock() {
        guard clockTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    func stopClock() {
        clockTimer?.invalidate()
        clockTimer = nil
    }

    func stopSync() {
        syncTimer?.invalidate()
        syncTimer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }

    /// A refresh that keeps the UI steady: no loading spinner, no error screen.
    /// A failed fetch flips `offline` so the window can say it is retrying instead
    /// of showing stale numbers as if they were current.
    func refreshQuietly() async {
        do {
            let fresh = try await API.shared.state()
            state = fresh
            signedIn = true
            error = nil
            offline = false
            lastSync = Date()
            CaptureAgent.shared.setRunning(fresh.tasks.contains { $0.state == "doing" && ($0.capture ?? 1) != 0 })
            BlockReminders.shared.sync(with: fresh)
            BlockReminders.shared.markStarting(from: fresh)
        } catch APIError.server(let code, _) where code == 401 {
            signedIn = false
            offline = false
        } catch {
            offline = true
        }
    }

    func refresh() async {
        loading = true
        defer { loading = false }
        do {
            let fresh = try await API.shared.state()
            state = fresh
            signedIn = true
            error = nil
            offline = false
            lastSync = Date()
            CaptureAgent.shared.setRunning(fresh.tasks.contains { $0.state == "doing" && ($0.capture ?? 1) != 0 })
        } catch APIError.server(let code, _) where code == 401 {
            signedIn = false
        } catch {
            self.error = error.localizedDescription
        }
    }

    func signIn() async {
        loading = true
        defer { loading = false }
        do {
            try await API.shared.login(email: email, password: password)
            password = ""
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func start(_ task: TaskItem) async {
        do { try await API.shared.start(task.id); await refresh() } catch { self.error = error.localizedDescription }
    }

    /// Opening the finish sheet, exactly like the web app's "Finish it".
    func beginFinish(_ task: TaskItem) { finishSheetTask = task }

    func confirmFinish(task: TaskItem, outcome: String?, minutes: Int?) async {
        do {
            let result = try await API.shared.finish(task.id, minutes: minutes, outcome: outcome)
            celebrationTask = result.task
            celebration = result.celebration
            await refreshQuietly()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The task that is running right now, which is what the screen is judged
    /// against.
    var runningTask: TaskItem? {
        (state?.tasks ?? []).first { $0.state == "doing" }
    }

    /// What the plus does, from Today and from Tasks.
    func openAddTask(title: String? = nil) {
        pendingTaskTitle = title
        showAddTask = true
    }

    /// Adds a task and puts it straight at the top of the list, so it is visible
    /// the moment the sheet closes.
    @discardableResult
    func createTask(title: String, projectID: String?, dueAt: Date?, estimateMinutes: Int? = nil) async throws -> TaskItem {
        let task = try await API.shared.createTask(title: title, projectId: projectID, dueAt: dueAt, estimateMinutes: estimateMinutes)
        if var state = state {
            state.tasks.insert(task, at: 0)
            self.state = state
        }
        await refreshQuietly()
        return task
    }

    /// Moving a task to another category, or to none. Nothing is inferred: the
    /// category is exactly what he picks here.
    func setProject(_ task: TaskItem, _ projectId: String?) async {
        do {
            try await API.shared.setProject(task.id, projectId)
            await refreshQuietly()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Screenshots belong to the task, not the app: flipping it here changes the
    /// running task everywhere and takes effect on the next tick, no relaunch.
    func setCapture(_ task: TaskItem, _ on: Bool) async {
        do {
            try await API.shared.setCapture(task.id, on)
            await refreshQuietly()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // ---- week blocks ----
    func createBlock(_ body: [String: Any]) async throws {
        let week = try await API.shared.createBlock(body)
        applyWeek(week)
    }

    func updateBlock(_ id: String, _ body: [String: Any]) async throws {
        let week = try await API.shared.updateBlock(id, body)
        applyWeek(week)
    }

    func deleteBlock(_ id: String, scope: String) async throws {
        let week = try await API.shared.deleteBlock(id, scope: scope)
        applyWeek(week)
    }


    /// Start tracking a block: the task it makes becomes the running one.
    func startBlock(_ block: PlanBlock) async {
        do {
            let r = try await API.shared.startBlock(block.id)
            if var copy = state {
                copy.tasks = r.tasks
                copy.stats = r.stats
                copy.week = r.week
                copy.log = r.log
                state = copy
            }
            await refreshQuietly()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Finish a block. If it already started its task, finishing that task closes
    /// the block too, so it goes through the same finish sheet as any task.
    func finishBlock(_ block: PlanBlock) async {
        if let taskId = block.task_id, let task = state?.tasks.first(where: { $0.id == taskId }), task.state == "doing" {
            beginFinish(task)
            return
        }
        do {
            let week = try await API.shared.updateBlock(block.id, ["status": "done"])
            applyWeek(week)
            await refreshQuietly()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // ---- Ask Instinct ----
    func loadCommands() async {
        do {
            let list = try await API.shared.commands()
            await MainActor.run { self.commands = list }
        } catch {
            await MainActor.run { self.commandError = error.localizedDescription }
        }
    }

    /// Sends what he typed. The worker runs the commands it knows itself, so the
    /// row often comes back already finished with a real result.
    func sendCommand(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let item = try await API.shared.sendCommand(trimmed)
            await MainActor.run {
                self.commandError = nil
                self.commands.insert(item, at: 0)
            }
            await loadCommands()
        } catch {
            await MainActor.run { self.commandError = error.localizedDescription }
        }
    }

    func cancelCommand(_ id: String) async {
        do {
            _ = try await API.shared.cancelCommand(id)
            await loadCommands()
        } catch {
            await MainActor.run { self.commandError = error.localizedDescription }
        }
    }

    private func applyWeek(_ week: Week) {
        if var copy = state {
            copy.week = week
            state = copy
        }
    }

    func dismissCelebration() {
        celebration = nil
        celebrationTask = nil
    }

    func finish(_ task: TaskItem) async {
        await confirmFinish(task: task, outcome: nil, minutes: nil)
    }

    func reopen(_ task: TaskItem) async {
        do { try await API.shared.setState(task.id, "todo"); await refresh() } catch { self.error = error.localizedDescription }
    }

    /// The task that is running right now, if any. Focus checks only happen while
    /// one exists.
    var runningTaskTitle: String? {
        state?.tasks.first { $0.state == "doing" }?.title
    }

    func projectName(_ id: String?) -> String? {
        guard let id else { return nil }
        return state?.projects.first { $0.id == id }.map { "\($0.emoji) \($0.name)" }
    }
}
