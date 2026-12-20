import SwiftUI

/// Add or edit a week block, with the same repeat control the web app has:
/// once, daily, or any set of weekdays. Repeating blocks are one series, and an
/// edit or delete can apply to this block only or to the whole repeat.
struct BlockSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    /// Day to create on, when adding.
    var day: String?
    /// Block being edited, when editing.
    var block: PlanBlock?

    @State private var projectID = ""
    @State private var label = ""
    @State private var startTime = ""
    @State private var endTime = ""
    @State private var note = ""
    @State private var repeatKind = "once"
    @State private var pickedDays: Set<Int> = []
    @State private var scope = "one"
    @State private var errorText: String?
    @State private var busy = false

    private let dayLetters = ["S", "M", "T", "W", "T", "F", "S"]
    private let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    private var targetDay: String { block?.day ?? day ?? "" }
    private var seriesSize: Int {
        guard let block, let series = block.series_id else { return 0 }
        return (store.state?.week?.blocks ?? []).filter { $0.series_id == series }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(block == nil ? "New block" : "Edit block")
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.63)
                .foregroundStyle(Theme.text(scheme))
            Text("\(dayLabel). Add as many blocks to a day as you want.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.muted(scheme))
                .padding(.top, 4)
                .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    field("Project") {
                        Picker("", selection: $projectID) {
                            Text("No project").tag("")
                            ForEach(store.state?.projects ?? []) { project in
                                Text("\(project.emoji) \(project.name)").tag(project.id)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Theme.card2(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
                    }

                    field("What you will do") {
                        input($label, placeholder: "e.g. Merch designs", multiline: true)
                    }

                    HStack(spacing: 12) {
                        field("From") { input($startTime, placeholder: "10:00") }
                        field("To") { input($endTime, placeholder: "12:00") }
                    }

                    field("Repeat") {
                        Picker("", selection: $repeatKind) {
                            Text("Once").tag("once")
                            Text("Daily").tag("daily")
                            Text("Pick days").tag("days")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    if repeatKind == "days" {
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { index in
                                Button {
                                    if pickedDays.contains(index) { pickedDays.remove(index) } else { pickedDays.insert(index) }
                                } label: {
                                    Text(dayLetters[index])
                                        .font(.system(size: 13, weight: .heavy))
                                        .foregroundStyle(pickedDays.contains(index) ? .white : Theme.text2(scheme))
                                        .frame(width: 38, height: 38)
                                        .background(pickedDays.contains(index) ? Theme.accent(scheme) : Theme.card2(scheme))
                                        .overlay(Circle().stroke(pickedDays.contains(index) ? Color.clear : Theme.line(scheme), lineWidth: 1))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help(dayNames[index])
                            }
                        }
                    }

                    if seriesSize > 1 {
                        field("Apply changes to") {
                            Picker("", selection: $scope) {
                                Text("This block").tag("one")
                                Text("All \(seriesSize) in this repeat").tag("series")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }

                    field("Note") { input($note, placeholder: "Optional", multiline: true) }

                    if let errorText {
                        Text(errorText)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.danger)
                    }
                }
            }
            .frame(maxHeight: 520)

            HStack(spacing: 10) {
                if let block {
                    Button("Delete") {
                        Task {
                            busy = true
                            do {
                                try await store.deleteBlock(block.id, scope: scope)
                                dismiss()
                            } catch {
                                errorText = error.localizedDescription
                            }
                            busy = false
                        }
                    }
                    .buttonStyle(GhostBtn())
                } else {
                    Button("Cancel") { dismiss() }.buttonStyle(GhostBtn())
                }
                Button(block == nil ? "Save" : "Save block") { save() }
                    .buttonStyle(FilledBtn())
                    .keyboardShortcut(.defaultAction)
                    .disabled(busy)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 22)
        .frame(width: 560)
        .background(Theme.card(scheme))
        .onAppear(perform: load)
    }

    private var dayLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: targetDay) else { return targetDay }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func load() {
        guard let block else { return }
        projectID = block.project_id ?? ""
        label = block.label ?? ""
        startTime = block.start_time ?? ""
        endTime = block.end_time ?? ""
        note = ""
        repeatKind = block.repeat_kind ?? "once"
        pickedDays = Set((block.repeat_days ?? "").split(separator: ",").compactMap { Int($0) })
    }

    private func save() {
        if repeatKind == "days" && pickedDays.isEmpty {
            errorText = "Pick at least one day of the week."
            return
        }
        var body: [String: Any] = [
            "project_id": projectID.isEmpty ? NSNull() : projectID,
            "label": label.isEmpty ? NSNull() : label,
            "start_time": startTime.isEmpty ? NSNull() : startTime,
            "end_time": endTime.isEmpty ? NSNull() : endTime,
            "note": note.isEmpty ? NSNull() : note,
            "repeat": repeatKind,
            "repeat_days": pickedDays.sorted(),
            "scope": scope
        ]
        if block == nil { body["day"] = targetDay }
        busy = true
        Task {
            do {
                if let block {
                    try await store.updateBlock(block.id, body)
                } else {
                    try await store.createBlock(body)
                }
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func input(_ text: Binding<String>, placeholder: String, multiline: Bool = false) -> some View {
        TextField(placeholder, text: text, axis: multiline ? .vertical : .horizontal)
            .lineLimit(multiline ? 3 : 1)
            .textFieldStyle(.plain)
            .font(.system(size: 15))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.card2(scheme))
            .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(Theme.muted(scheme))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Identifies which block sheet to show: a day for a new block, a block for an edit.
struct BlockTarget: Identifiable {
    let id = UUID()
    var day: String?
    var block: PlanBlock?
}
