import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case today = "Today"
    case tasks = "Tasks"
    case week = "Week"
    case log = "Log"
    case shots = "Screenshots"
    case you = "You"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .today: return "house"
        case .tasks: return "checklist"
        case .week: return "calendar"
        case .log: return "clock"
        case .shots: return "camera"
        case .you: return "person"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var section: Section
    @State private var dark = false

    private var tasksPhase: String
    private var tasksProject: String?

    init(initialSection: Section = .today, tasksPhase: String = "open", tasksProject: String? = nil) {
        _section = State(initialValue: initialSection)
        self.tasksPhase = tasksPhase
        self.tasksProject = tasksProject
    }

    var body: some View {
        Group {
            if store.signedIn {
                HStack(spacing: 0) {
                    SidebarView(section: $section)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 22) {
                            AppHeader(dark: $dark)
                            if store.offline { OfflineNote() }
                            StartingNowStrip()
                            FocusLine()
                            switch section {
                            case .today: TodayView()
                            case .tasks: TasksView(phase: tasksPhase, project: tasksProject)
                            case .week: WeekView()
                            case .log: LogView()
                            case .shots: ScreenshotsView()
                            case .you: YouView()
                            }
                        }
                        .padding(.leading, 40)
                        // Room for the floating add button: content never runs under
                        // it, so no row's own button can ever sit beneath it.
                        .padding(.trailing, 96)
                        .padding(.top, 28)
                        .padding(.bottom, 96)
                        .frame(maxWidth: 1560, alignment: .leading)
                    }
                    .background(Theme.bg(scheme))
                    .overlay(alignment: .bottomTrailing) {
                        // Same rule as the web: the floating add belongs to Today and
                        // Tasks only, so You, Week and Log never have it over a row.
                        if section == .today || section == .tasks {
                            AddFab { store.openAddTask() }
                        }
                    }
                    .safeAreaInset(edge: .bottom) { PermissionNote() }
                }
                .background(Theme.bg(scheme))
                .preferredColorScheme(dark ? .dark : nil)
                .overlay {
                    if let celebration = store.celebration {
                        CelebrationView(celebration: celebration,
                                        task: store.celebrationTask,
                                        project: store.projectName(store.celebrationTask?.project_id),
                                        onClose: { store.dismissCelebration() })
                    }
                }
                .sheet(item: $store.finishSheetTask) { task in
                    FinishSheet(task: task)
                        .environmentObject(store)
                }
                .sheet(isPresented: $store.showAddTask) {
                    AddTaskView()
                        .environmentObject(store)
                }
            } else {
                SignInView()
            }
        }
        .background(Theme.bg(scheme))
    }
}

/// The web app's left sidebar at >=1024px: 256 wide, 26/14 padding, 13px radius
/// rows, accent-soft active row.
struct SidebarView: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var section: Section

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Momentum")
                .font(.system(size: 20, weight: .heavy))
                .tracking(-0.7)
                .foregroundStyle(Theme.text(scheme))
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 22)
            ForEach(Section.allCases) { item in
                Button {
                    section = item
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: item.icon)
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 20)
                        Text(item.rawValue).font(.system(size: 15, weight: .bold))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 13)
                    .padding(.vertical, 11)
                    .background(section == item ? Theme.accentSoft(scheme) : Color.clear)
                    .foregroundStyle(section == item ? Theme.accent(scheme) : Theme.muted(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 26)
        .frame(width: Theme.sidebarWidth, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.card(scheme))
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.line(scheme)).frame(width: 1)
        }
    }
}

struct SignInView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 18) {
            Image(nsImage: appIcon() ?? NSApp.applicationIconImage)
                .resizable().frame(width: 72, height: 72)
            Text("Momentum").font(.system(size: 30, weight: .heavy))
            Text("Sign in with the same account as your phone.").foregroundStyle(Theme.muted(scheme))
            TextField("Email", text: $store.email).textFieldStyle(.roundedBorder).frame(width: 320)
            SecureField("Password", text: $store.password).textFieldStyle(.roundedBorder).frame(width: 320)
            Button("Sign in") { Task { await store.signIn() } }
                .buttonStyle(FilledBtn())
                .keyboardShortcut(.defaultAction)
                .disabled(store.email.isEmpty || store.password.isEmpty || store.loading)
            if let error = store.error { Text(error).foregroundStyle(Theme.danger).font(.callout) }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The web app's floating add button, bottom right.
/// The app says what it saw, in one line, when the screen was not the task.
struct FocusLine: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var focus = FocusChecker.shared

    var body: some View {
        if let verdict = focus.lastVerdict, !verdict.onTask {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 13, weight: .bold))
                Text("Off task: \(verdict.reason)")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer(minLength: 0)
                if focus.offTaskSeconds > 0 {
                    Text("\(focus.offTaskSeconds / 60) min off today")
                        .font(.system(size: 12.5, weight: .semibold)).opacity(0.85)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(scheme == .dark ? Theme.hex(0x33191C) : Theme.hex(0xFFECEC))
            .foregroundStyle(scheme == .dark ? Theme.hex(0xFF9A9A) : Theme.hex(0xD93B3B))
            .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
        }
    }
}

struct AddFab: View {
    @Environment(\.colorScheme) private var scheme
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(Theme.accent(scheme))
                .clipShape(Circle())
                .shadow(color: Theme.hex(0x1F5BFF).opacity(0.35), radius: 18, x: 0, y: 12)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 28)
        .padding(.bottom, 24)
    }
}
