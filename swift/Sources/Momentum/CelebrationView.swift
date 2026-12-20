import SwiftUI

// MARK: - finish sheet (web .sheet with sheetFinish)

struct FinishSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    let task: TaskItem

    @State private var outcome = ""
    @State private var minutes = ""

    private var autoMinutes: Int {
        var total = task.minutes ?? 0
        if let started = task.started_at, let date = iso(started) {
            total += max(0, Int(Date().timeIntervalSince(date) / 60))
        }
        return total
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Finish it")
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.63)
                .foregroundStyle(Theme.text(scheme))
            Text(task.title)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.muted(scheme))
                .padding(.top, 4)
                .padding(.bottom, 18)

            field("What came out of it") {
                TextEditor(text: $outcome)
                    .font(.system(size: 15))
                    .frame(height: 84)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Theme.card2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
            }

            field("Minutes spent") {
                TextField("", text: $minutes)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.card2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
            }

            HStack(spacing: 10) {
                Button("Not yet") { dismiss() }
                    .buttonStyle(GhostBtn())
                Button("Finish and celebrate") {
                    let value = Int(minutes)
                    Task {
                        await store.confirmFinish(task: task, outcome: outcome.isEmpty ? nil : outcome, minutes: value)
                        dismiss()
                    }
                }
                .buttonStyle(FilledBtn())
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .frame(width: 640)
        .background(Theme.card(scheme))
        .onAppear { minutes = String(autoMinutes) }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(Theme.muted(scheme))
            content()
        }
        .padding(.bottom, 14)
    }
}

// MARK: - celebration (web .celebrate / .celebrate-card)

struct CelebrationView: View {
    var celebration: Celebration
    var task: TaskItem?
    var project: String?
    var onClose: () -> Void

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.hex(0x1B3A9E), Theme.hex(0x0A1230), Theme.hex(0x05070F)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ConfettiView()
                .ignoresSafeArea()
            VStack(spacing: 0) {
                if celebration.level_up {
                    Text("Level \(celebration.level) unlocked")
                        .font(.system(size: 13, weight: .black))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(LinearGradient(colors: [Theme.hex(0xFFD36E), Theme.hex(0xFF9E45)],
                                                   startPoint: .leading, endPoint: .trailing))
                        .foregroundStyle(Theme.hex(0x3A2400))
                        .clipShape(Capsule())
                        .padding(.bottom, 10)
                }
                Text("🏆")
                    .font(.system(size: 44))
                    .frame(width: 96, height: 96)
                    .background(Color.white.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .stroke(Color.white.opacity(0.28), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                    .padding(.bottom, 18)
                Text(celebration.first_of_day ? "FIRST WIN OF THE DAY" : "TASK FINISHED")
                    .font(.system(size: 13, weight: .heavy))
                    .tracking(1.8)
                    .opacity(0.78)
                Text(task?.title ?? "Task")
                    .font(.system(size: 27, weight: .black))
                    .tracking(-0.95)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("+\(celebration.xp_gained)").font(.system(size: 58, weight: .black)).tracking(-2.9)
                    Text("XP").font(.system(size: 20, weight: .heavy))
                }
                .padding(.top, 10)
                .padding(.bottom, 2)

                HStack(spacing: 8) {
                    pill("\(task?.minutes ?? 0) min")
                    if let project { pill(project) }
                    pill("🔥 \(celebration.streak_days) day streak")
                    if celebration.done_today > 1 { pill("\(celebration.done_today) done today") }
                }
                .padding(.top, 16)
                .padding(.bottom, 22)

                Button("Back to work", action: onClose)
                    .buttonStyle(.plain)
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(Theme.hex(0x0B1220))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.white)
                    .clipShape(Capsule())
                    .keyboardShortcut(.defaultAction)
            }
            .foregroundStyle(.white)
            .frame(width: 420)
        }
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.14))
            .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1))
            .clipShape(Capsule())
    }
}

/// Confetti in the same six colours the web app throws.
struct ConfettiView: View {
    private struct Piece {
        var x: Double, y: Double, vx: Double, vy: Double, size: Double, rot: Double, vr: Double
        var color: Color
    }

    @State private var pieces: [Piece] = []
    @State private var start = Date()

    private static let colors: [Color] = [
        Theme.hex(0x1F5BFF), Theme.hex(0x7C5CFF), Theme.hex(0xFFB020),
        Theme.hex(0x12B981), Theme.hex(0xFF5C7C), .white
    ]

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(start)
                guard t < 4 else { return }
                for p in pieces {
                    let x = size.width * p.x + p.vx * t * 60
                    let y = size.height * p.y + p.vy * t * 60 + 0.5 * 1100 * t * t
                    guard y < size.height + 60 else { continue }
                    var ctx = context
                    ctx.translateBy(x: x, y: y)
                    ctx.rotate(by: .radians(p.rot + p.vr * t * 6))
                    ctx.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 2, width: p.size, height: p.size)),
                             with: .color(p.color))
                }
            }
        }
        .onAppear {
            start = Date()
            pieces = (0..<140).map { _ in
                Piece(x: 0.5 + (Double.random(in: -0.06...0.06)),
                      y: 0.32 + (Double.random(in: -0.05...0.05)),
                      vx: Double.random(in: -5.5...5.5),
                      vy: Double.random(in: -12 ... -3),
                      size: Double.random(in: 5...12),
                      rot: Double.random(in: 0...3.14),
                      vr: Double.random(in: -0.15...0.15),
                      color: Self.colors.randomElement() ?? .white)
            }
        }
        .allowsHitTesting(false)
    }
}
