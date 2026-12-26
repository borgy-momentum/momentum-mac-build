import SwiftUI

/// Adding a task from anywhere in the app: the plus opens this. The times it
/// offers are the day's real free gaps, and the mic turns a sentence into the
/// same task he would have typed.

/// One button that changes tone while it is listening; two styles cannot be
/// chosen with a ternary, so the choice lives in a modifier.
struct MicButtonStyle: ViewModifier {
    var listening: Bool
    func body(content: Content) -> some View {
        if listening {
            content.buttonStyle(WarnBtn(small: true))
        } else {
            content.buttonStyle(SoftBtn(small: true))
        }
    }
}

/// Everything the sheet decides, outside the view, so the same code that the mic
/// feeds can be run and checked without a hand on the mouse.
@MainActor
final class AddTaskDraft: ObservableObject {
    @Published var title = ""
    @Published var projectID: String?
    @Published var day: Date = Calendar.current.startOfDay(for: Date())
    @Published var slotMinutes: Int?
    /// The length he picks for this task, sent as estimate_minutes. nil leaves the
    /// server's own default alone.
    @Published var estimateMinutes: Int?

    private var calendar: Calendar { Calendar.current }

    var dayKey: String { Sample.dayFormatter.string(from: day) }

    /// His own timing for what he has typed so far: the exact task first, then
    /// the category. Offered under the length chips, never applied on its own.
    func learnedEstimate(store: Store) -> LearnEstimate? {
        Learn.estimate(title: title, projectID: projectID, learned: store.state?.learned)
    }

    func slots(store: Store) -> [FreeSlot] {
        DayPlan.freeSlots(blocks: store.state?.week?.blocks ?? [], day: dayKey,
                          today: store.state?.stats.today ?? "", nowMinutes: clockMinutes(store.now))
    }

    /// The words from the mic, turned into a filled form: title, day, and the
    /// first free slot at or after the time he said.
    func apply(_ text: String, store: Store) {
        let parsed = TaskPhrase.parse(text, now: store.now, calendar: calendar)
        if !parsed.title.isEmpty { title = parsed.title }
        day = TaskPhrase.day(for: parsed, now: store.now, calendar: calendar)
        let free = slots(store: store)
        if let wanted = parsed.minutes {
            slotMinutes = DayPlan.firstSlot(atOrAfter: wanted, in: free)?.minutes
        } else {
            slotMinutes = nil
        }
    }

    /// A task always keeps the day he chose. With no time it is stored at the end
    /// of that day and shown as "any time", so it still appears in Week on that
    /// day instead of disappearing.
    func dueDate() -> Date? {
        let start = calendar.startOfDay(for: day)
        if let minutes = slotMinutes {
            return calendar.date(byAdding: .minute, value: minutes, to: start)
        }
        return calendar.date(byAdding: .minute, value: 23 * 60 + 59, to: start)
    }
}

struct AddTaskView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @StateObject private var draft = AddTaskDraft()

    /// The captures open the sheet on a day that still has free gaps; the app
    /// itself always starts on today.
    init(initialDay: Date? = nil) {
        let d = AddTaskDraft()
        if let initialDay { d.day = initialDay }
        _draft = StateObject(wrappedValue: d)
    }
    @State private var errorText: String?
    @State private var busy = false
    @State private var heard = ""
    @StateObject private var speech = SpeechCapture()

    private var calendar: Calendar { Calendar.current }
    private var today: String { store.state?.stats.today ?? "" }
    private var nowMinutes: Int { clockMinutes(store.now) }
    private var dayKey: String { draft.dayKey }

    private var blocks: [PlanBlock] { store.state?.week?.blocks ?? [] }

    private var slots: [FreeSlot] {
        DayPlan.freeSlots(blocks: blocks, day: dayKey, today: today, nowMinutes: nowMinutes)
    }

    private var days: [Date] {
        let start = calendar.startOfDay(for: store.now)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("New task").font(.system(size: 21, weight: .bold)).tracking(-0.63)
            Text("Say it or type it. The times are the free gaps in that day.")
                .font(.system(size: 13.5)).foregroundStyle(Theme.muted(scheme)).padding(.top, 4)

            HStack(spacing: 10) {
                TextField("e.g. Upload 3 KDP covers", text: $draft.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .background(Theme.card2(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.rSM, style: .continuous))
                    .onSubmit { Task { await save() } }
                Button {
                    if speech.listening { speech.stop() } else {
                        speech.start { text in
                            heard = text
                            applySpoken(text)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: speech.listening ? "mic.fill" : "mic")
                        Text(speech.listening ? "Listening" : "Speak it")
                    }
                    .font(.system(size: 13.5, weight: .bold))
                }
                .modifier(MicButtonStyle(listening: speech.listening))
            }
            .padding(.top, 16)

            if let err = speech.error ?? errorText {
                Text(err)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(scheme == .dark ? Theme.hex(0xFFC65C) : Theme.hex(0xB47400))
                    .padding(.top, 8)
            } else if !heard.isEmpty {
                Text("Heard: \(heard)")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.muted(scheme)).padding(.top, 8)
            }

            Text("Category").font(.system(size: 12.5, weight: .bold)).foregroundStyle(Theme.muted(scheme)).padding(.top, 18)
            Menu {
                Button("No category") { draft.projectID = nil }
                Divider()
                ForEach(store.state?.projects ?? []) { p in
                    Button("\(p.emoji) \(p.name)") { draft.projectID = p.id }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(draft.projectID.flatMap { store.projectName($0) } ?? "No category")
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Theme.card2(scheme))
                .clipShape(Capsule())
            }
            .menuStyle(.borderlessButton).fixedSize().padding(.top, 8)

            Text("Day").font(.system(size: 12.5, weight: .bold)).foregroundStyle(Theme.muted(scheme)).padding(.top, 18)
            WrapHStack(spacing: 8) {
                ForEach(days, id: \.self) { d in dayChip(d) }
            }
            .padding(.top, 8)

            HStack(spacing: 8) {
                Text("Time").font(.system(size: 12.5, weight: .bold)).foregroundStyle(Theme.muted(scheme))
                Spacer(minLength: 0)
                if slots.isEmpty {
                    Text("No free time left in this day").font(.system(size: 12.5)).foregroundStyle(Theme.muted(scheme))
                }
            }
            .padding(.top, 18)

            ScrollView {
                WrapHStack(spacing: 8) {
                    slotChip(nil, "Any time")
                    ForEach(slots) { s in slotChip(s.minutes, s.label) }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 150)
            .padding(.top, 6)

            Text("How long").font(.system(size: 12.5, weight: .bold)).foregroundStyle(Theme.muted(scheme)).padding(.top, 14)
            WrapHStack(spacing: 8) {
                ForEach(Self.lengths, id: \.self) { m in lengthChip(m) }
            }
            .padding(.top, 8)

            if let est = draft.learnedEstimate(store: store) {
                HStack(spacing: 10) {
                    Text(est.sentence)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.muted(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button {
                        draft.estimateMinutes = est.minutes
                    } label: {
                        Text("Use \(est.minutes) min")
                            .font(.system(size: 12.5, weight: .bold))
                            .lineLimit(1).fixedSize()
                    }
                    .buttonStyle(SoftBtn(small: true))
                }
                .padding(.top, 8)
            }

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button("Cancel") { dismiss() }.buttonStyle(GhostBtn(small: true))
                Button {
                    Task { await save() }
                } label: {
                    Text(busy ? "Adding…" : "Add task")
                }
                .buttonStyle(FilledBtn(small: true))
                .disabled(busy || draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, 20)
        }
        .padding(24)
        .frame(width: 560)
        .background(Theme.bg(scheme))
        .onAppear {
            if draft.title.isEmpty, let pending = store.pendingTaskTitle {
                draft.title = pending
                store.pendingTaskTitle = nil
            }
        }
    }

    private func dayChip(_ d: Date) -> some View {
        let key = Sample.dayFormatter.string(from: d)
        let on = key == draft.dayKey
        let label: String = key == today ? "Today"
            : calendar.isDateInTomorrow(d) ? "Tomorrow"
            : d.formatted(.dateTime.weekday(.abbreviated).day())
        return Button {
            draft.day = d
            if let m = draft.slotMinutes, !slots.contains(where: { $0.minutes == m }) { draft.slotMinutes = nil }
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: .bold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(on ? Theme.accent(scheme) : Theme.card(scheme))
                .foregroundStyle(on ? .white : Theme.text2(scheme))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private static let lengths = [15, 30, 45, 60, 90]

    private func lengthChip(_ minutes: Int) -> some View {
        let on = draft.estimateMinutes == minutes
        return Button {
            draft.estimateMinutes = on ? nil : minutes
        } label: {
            Text("\(minutes) min")
                .font(.system(size: 12.5, weight: .bold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(on ? Theme.accent(scheme) : Theme.card(scheme))
                .foregroundStyle(on ? .white : Theme.text2(scheme))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func slotChip(_ minutes: Int?, _ label: String) -> some View {
        let on = draft.slotMinutes == minutes
        return Button {
            draft.slotMinutes = minutes
        } label: {
            Text(label)
                .font(.system(size: 12.5, weight: .bold)).lineLimit(1).fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(on ? Theme.accent(scheme) : Theme.card(scheme))
                .foregroundStyle(on ? .white : Theme.text2(scheme))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// The same path the recogniser feeds: words in, a filled form out.
    func applySpoken(_ text: String) {
        draft.apply(text, store: store)
    }

    private func save() async {
        let clean = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        busy = true
        errorText = nil
        do {
            try await store.createTask(title: clean, projectID: draft.projectID, dueAt: draft.dueDate(),
                                       estimateMinutes: draft.estimateMinutes)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
        busy = false
    }
}
