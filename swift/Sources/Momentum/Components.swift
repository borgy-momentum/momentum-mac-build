import SwiftUI

// MARK: - buttons (web .btn: 999px radius, 14/20 padding, 15.5/700)

struct FilledBtn: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    var small = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 14 : 15.5, weight: .bold))
            .padding(.horizontal, small ? 16 : 20)
            .padding(.vertical, small ? 10 : 14)
            .background(Theme.accent(scheme))
            .foregroundStyle(.white)
            .clipShape(Capsule())
            .shadow(color: Theme.hex(0x1F5BFF).opacity(0.28), radius: 12, x: 0, y: 8)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct GhostBtn: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    var small = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 14 : 15.5, weight: .bold))
            .padding(.horizontal, small ? 16 : 20)
            .padding(.vertical, small ? 10 : 14)
            .background(Theme.card2(scheme))
            .foregroundStyle(Theme.text(scheme))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

struct SoftBtn: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    var small = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 14 : 15.5, weight: .bold))
            .padding(.horizontal, small ? 16 : 20)
            .padding(.vertical, small ? 10 : 14)
            .background(Theme.accentSoft(scheme))
            .foregroundStyle(Theme.accent(scheme))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// The state where the app cannot do what the pill says: amber, so it reads as
/// a thing to fix rather than a setting that is working.
struct WarnBtn: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    var small = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 14 : 15.5, weight: .bold))
            .padding(.horizontal, small ? 16 : 20)
            .padding(.vertical, small ? 10 : 14)
            .background(scheme == .dark ? Theme.hex(0x2C2312) : Theme.hex(0xFFF4E0))
            .foregroundStyle(scheme == .dark ? Theme.hex(0xFFC65C) : Theme.hex(0xB47400))
            .clipShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// The climb icon, loaded from the bundle so it shows even when the process
/// isn't launched by LaunchServices (CI captures, `swift run`).
func appIcon() -> NSImage? {
    for (name, ext) in [("AppIcon", "png"), ("AppIcon", "icns")] {
        if let url = Bundle.main.url(forResource: name, withExtension: ext),
           let image = NSImage(contentsOf: url) {
            return image
        }
    }
    return NSApp.applicationIconImage
}

// MARK: - header (web .topbar / .hello)

struct AppHeader: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @Binding var dark: Bool

    var body: some View {
        HStack(spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 0) {
                Text("Still up")
                    .font(.system(size: 13.5, weight: .semibold))
                    .tracking(0.27)
                    .foregroundStyle(Theme.muted(scheme))
                Text(store.state?.user.name ?? store.state?.user.email ?? "You")
                    .font(.system(size: 23, weight: .heavy))
                    .tracking(-0.69)
                    .foregroundStyle(Theme.text(scheme))
            }
            Spacer(minLength: 0)
            UpdatePill()
            IconBtn(system: "bell") {}
            IconBtn(system: dark ? "sun.max" : "moon") { dark.toggle() }
        }
        .padding(.bottom, 2)
    }

    private var avatar: some View {
        // the web app shows the account's emoji here, not the app icon
        Text(store.state?.user.emoji ?? "🐺").font(.system(size: 24))
        .frame(width: 52, height: 52)
        .background(Theme.card(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Theme.hex(0x10204A).opacity(0.08), radius: 15, x: 0, y: 8)
    }
}

struct IconBtn: View {
    @Environment(\.colorScheme) private var scheme
    var system: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.text(scheme))
                .frame(width: 42, height: 42)
                .background(Theme.card(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: Theme.hex(0x10204A).opacity(0.08), radius: 15, x: 0, y: 8)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - hero (web .hero)

struct HeroCard: View {
    @Environment(\.colorScheme) private var scheme
    var done: Int
    var minutes: Int
    var streak: Int
    var xp: Int
    var level: Int
    var progress: Double

    private var eyebrow: String {
        Date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(eyebrow)
                        .font(.system(size: 12.5, weight: .bold))
                        .tracking(1.0)
                        .opacity(0.82)
                    Text("\(done) done")
                        .font(.system(size: 44, weight: .black))
                        .tracking(-2.0)
                        .padding(.top, 6)
                    Text(minutes > 0 ? "\(minutes) minutes of work today" : "nothing finished yet today")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.15)
                        .opacity(0.85)
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
                LevelRing(level: level, progress: progress)
            }
            HStack(spacing: 10) {
                HeroPill(text: "🔥 \(streak) day streak")
                HeroPill(text: "⚡ \(xp) XP")
            }
            .padding(.top, 20)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(
            LinearGradient(colors: [Theme.accent(scheme), Theme.hex(0x4C7DFF), Theme.hex(0x6D5BFF)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.rXL, style: .continuous))
        .shadow(color: Theme.hex(0x1F5BFF).opacity(0.32), radius: 22, x: 0, y: 20)
    }
}

struct HeroPill: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.16))
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
            .clipShape(Capsule())
    }
}

struct LevelRing: View {
    var level: Int
    var progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.22), lineWidth: 6)
            Circle()
                .trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("Lv \(level)").font(.system(size: 15, weight: .heavy)).tracking(-0.3)
        }
        .frame(width: 84, height: 84)
    }
}

// MARK: - now card (web .now-card)

struct NowCard: View {
    @Environment(\.colorScheme) private var scheme
    var title: String
    var meta: String
    var timer: String
    /// What the capture pill may say. It is never "Captures on" unless a shot
    /// would really land.
    var capture: CaptureState
    var onFinish: () -> Void
    var onPause: () -> Void
    var onToggleCapture: () -> Void
    var onFixPermission: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(Theme.success).frame(width: 5)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text("IN PROGRESS")
                        .font(.system(size: 12, weight: .heavy))
                        .tracking(1.2)
                        .foregroundStyle(Theme.success)
                    Spacer(minLength: 0)
                    Text(timer)
                        .font(.system(size: 22, weight: .heavy))
                        .tracking(-0.66)
                        .monospacedDigit()
                        .foregroundStyle(Theme.text(scheme))
                }
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .tracking(-0.36)
                    .foregroundStyle(Theme.text(scheme))
                    .padding(.top, 8)
                Text(meta)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted(scheme))
                    .padding(.top, 2)
                HStack(spacing: 8) {
                    Button("Finish it", action: onFinish).buttonStyle(FilledBtn(small: true))
                    Button("Pause", action: onPause).buttonStyle(GhostBtn(small: true))
                    capturePill
                }
                .padding(.top, 14)
            }
            .padding(.leading, 17)
            .padding(.trailing, 22)
            .padding(.vertical, 20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card(scheme))
        .clipShape(RoundedRectangle(cornerRadius: Theme.rLG, style: .continuous))
        .shadow(color: Theme.hex(0x10204A).opacity(0.08), radius: 15, x: 0, y: 8)
    }

    @ViewBuilder private var capturePill: some View {
        switch capture {
        case .on:
            Button { onToggleCapture() } label: { label("camera.fill", "Captures on") }
                .buttonStyle(SoftBtn(small: true))
                .help("This task is taking a screenshot every 30 minutes on the Mac. Click to stop it for this task.")
        case .off:
            Button { onToggleCapture() } label: { label("camera", "Captures off") }
                .buttonStyle(SoftBtn(small: true))
                .help("No screenshots are being taken for this task. Click to turn them on.")
        case .blocked:
            Button { onFixPermission() } label: { label("exclamationmark.triangle.fill", "Screen Recording off") }
                .buttonStyle(WarnBtn(small: true))
                .help("macOS is not allowing screenshots, so nothing is being saved. Click to open Screen Recording, then quit and reopen Momentum.")
        }
    }

    private func label(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).font(.system(size: 12, weight: .bold))
            Text(text)
        }
    }
}

// MARK: - task card (web .task)

struct TaskCard: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    var task: TaskItem
    @State private var showCategories = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .strokeBorder(task.state == "done" ? Theme.success : Theme.line(scheme), lineWidth: 2)
                .frame(width: 22, height: 22)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 7) {
                Text(task.title)
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.text(scheme))
                    .strikethrough(task.state == "done", color: Theme.muted(scheme))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                WrapHStack(spacing: 6) {
                    categoryMenu
                    // A task with a time says so, wherever it was created from.
                    if let due = task.due_at, let date = iso(due) {
                        Chip(text: taskTimeLabel(task), tone: .time)
                    }
                }
            }
            Spacer(minLength: 0)
            if task.state != "done" {
                Button {
                    if task.state == "doing" { store.beginFinish(task) } else { Task { await store.start(task) } }
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.accent(scheme))
                        .frame(width: 34, height: 34)
                        .background(Theme.accentSoft(scheme))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Theme.rLG, flat: task.state == "done")
    }

    /// One list, exact names, and a way out: the chip says which category the
    /// task is in and opens the list of real ones.
    private var categoryMenu: some View {
        Button {
            showCategories = true
        } label: {
            Chip(text: store.projectName(task.project_id) ?? "No category",
                 tone: store.projectName(task.project_id) == nil ? .warn : .plain)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showCategories, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                categoryRow("No category", nil)
                Divider().padding(.vertical, 2)
                ForEach(store.state?.projects ?? []) { item in
                    categoryRow("\(item.emoji) \(item.name)", item.id)
                }
            }
            .padding(8)
            .frame(minWidth: 220)
        }
    }

    private func categoryRow(_ label: String, _ id: String?) -> some View {
        Button {
            showCategories = false
            Task { await store.setProject(task, id) }
        } label: {
            HStack(spacing: 8) {
                Text(label).font(.system(size: 13.5, weight: .semibold))
                Spacer(minLength: 0)
                if task.project_id == id { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Chips on a narrow card go to the next line instead of being squeezed into
/// ellipses. A label is never cut: that is the rule this layout exists to keep.
struct WrapHStack: Layout {
    var spacing: CGFloat = 6

    private func width(_ v: LayoutSubview, limit: CGFloat) -> CGFloat {
        let ideal = v.sizeThatFits(.unspecified).width
        return ideal.isFinite ? min(ideal, limit) : limit
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            let w = width(v, limit: maxWidth.isFinite ? maxWidth : 1000)
            if x > 0, x + w > maxWidth { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += w + spacing
            rowHeight = max(rowHeight, s.height.isFinite ? s.height : 0)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            let w = width(v, limit: bounds.width)
            if x > bounds.minX, x + w > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: w, height: s.height))
            x += w + spacing
            rowHeight = max(rowHeight, s.height.isFinite ? s.height : 0)
        }
    }
}

/// A task's time, as he would say it. A task given a day but no time is stored at
/// the end of that day, and is shown as "any time" rather than 23:59.
func taskTimeLabel(_ task: TaskItem) -> String {
    guard let due = task.due_at, let date = iso(due) else { return "any time" }
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    if parts.hour == 23 && parts.minute == 59 { return "any time" }
    return date.formatted(date: .omitted, time: .shortened)
}

struct Chip: View {
    @Environment(\.colorScheme) private var scheme
    var text: String
    var tone: Tone = .plain

    enum Tone { case plain, time, ok, warn, danger, accent }

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .bold))
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(background)
            .foregroundStyle(foreground)
            .clipShape(Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }

    private var background: Color {
        switch tone {
        case .plain: return Theme.card2(scheme)
        case .time, .ok: return scheme == .dark ? Theme.hex(0x10281F) : Theme.hex(0xE9FBF4)
        case .warn: return scheme == .dark ? Theme.hex(0x2C2312) : Theme.hex(0xFFF4E0)
        case .danger: return scheme == .dark ? Theme.hex(0x33191C) : Theme.hex(0xFFECEC)
        case .accent: return Theme.accentSoft(scheme)
        }
    }

    private var foreground: Color {
        switch tone {
        case .plain: return Theme.text2(scheme)
        case .time, .ok: return scheme == .dark ? Theme.hex(0x4ADE9B) : Theme.hex(0x0E9F6E)
        case .warn: return scheme == .dark ? Theme.hex(0xFFC65C) : Theme.hex(0xB47400)
        case .danger: return scheme == .dark ? Theme.hex(0xFF9A9A) : Theme.hex(0xD93B3B)
        case .accent: return Theme.accent(scheme)
        }
    }
}

// MARK: - section head (web .section-head)

struct SectionHead: View {
    @Environment(\.colorScheme) private var scheme
    var title: String
    var link: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 19, weight: .heavy))
                .tracking(-0.57)
                .foregroundStyle(Theme.text(scheme))
            Spacer(minLength: 0)
            if let link {
                Button(link) { action?() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(Theme.accent(scheme))
            }
        }
        .padding(.horizontal, 2)
    }
}

struct EmptyBox: View {
    @Environment(\.colorScheme) private var scheme
    var title: String
    var subtitle: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.text(scheme))
            Text(subtitle).font(.system(size: 14)).foregroundStyle(Theme.muted(scheme))
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 34)
        .card(radius: Theme.rLG)
    }
}

struct StatTile: View {
    @Environment(\.colorScheme) private var scheme
    var value: String
    var label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 26, weight: .black))
                .tracking(-1.0)
                .foregroundStyle(Theme.text(scheme))
            Text(label)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.muted(scheme))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card(radius: Theme.rLG)
    }
}

struct OfflineNote: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Offline, retrying").font(.system(size: 12, weight: .semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.hex(0xB47400))
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
