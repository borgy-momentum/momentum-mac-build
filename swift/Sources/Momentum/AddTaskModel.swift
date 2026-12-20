import AVFoundation
import AppKit
import Speech
import SwiftUI

// MARK: - free time

/// A slot a task can be put in: a real gap in that day, never a time that is
/// already taken.
struct FreeSlot: Identifiable, Hashable {
    let day: String
    let minutes: Int
    var id: String { "\(day)-\(minutes)" }
    var clock: String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
    var label: String { Self.pretty(minutes) }

    static func pretty(_ minutes: Int) -> String {
        let h24 = minutes / 60, m = minutes % 60
        let suffix = h24 >= 12 ? "PM" : "AM"
        var h = h24 % 12
        if h == 0 { h = 12 }
        return m == 0 ? "\(h) \(suffix)" : String(format: "%d:%02d %@", h, m, suffix)
    }
}

enum DayPlan {
    /// The day's free gaps: from 08:00 to 22:00 in half hours, minus every block
    /// already in the plan, minus anything already gone if the day is today.
    static func freeSlots(blocks: [PlanBlock], day: String, today: String,
                          nowMinutes: Int, step: Int = 30, open: Int = 8 * 60, close: Int = 22 * 60) -> [FreeSlot] {
        let busy: [(Int, Int)] = blocks
            .filter { $0.day == day && blockPhase($0, today: today) != .done }
            .compactMap { b in
                guard let start = blockMins(b.start_time) else { return nil }
                let end = blockMins(b.end_time) ?? start + 30
                return (start, max(end, start + 15))
            }
        var out: [FreeSlot] = []
        var t = open
        while t + step <= close {
            let start = t, end = t + step
            let overlaps = busy.contains { start < $0.1 && end > $0.0 }
            let gone = day == today && start <= nowMinutes
            if !overlaps && !gone { out.append(FreeSlot(day: day, minutes: start)) }
            t += step
        }
        return out
    }

    /// The next free slot at or after a wanted time, so a spoken "at 4" lands on
    /// a real gap instead of on top of a block.
    static func firstSlot(atOrAfter wanted: Int, in slots: [FreeSlot]) -> FreeSlot? {
        slots.first { $0.minutes >= wanted } ?? slots.first
    }
}

// MARK: - what he said

/// The words of a spoken task, turned into a title, a day and a time. Deliberately
/// literal: it takes out the day and time it recognises, and the rest is the title.
enum TaskPhrase {
    struct Parsed: Equatable {
        var title: String
        var dayOffset: Int?      // 0 today, 1 tomorrow, …
        var weekday: Int?        // 1 = Sunday … 7 = Saturday
        var minutes: Int?        // minutes from midnight
    }

    static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> Parsed {
        var text = " " + raw.lowercased() + " "
        var out = Parsed(title: "", dayOffset: nil, weekday: nil, minutes: nil)

        let fillers = ["add a task to ", "add task ", "add ", "create a task to ", "create task ", "create ",
                       "remind me to ", "new task ", "task "]
        for f in fillers where text.hasPrefix(" " + f) {
            text = " " + String(text.dropFirst(f.count + 1))
            break
        }

        if text.contains(" tomorrow ") || text.hasPrefix(" tomorrow ") {
            out.dayOffset = 1
            text = text.replacingOccurrences(of: " tomorrow ", with: " ")
        } else if text.contains(" today ") || text.hasPrefix(" today ") {
            out.dayOffset = 0
            text = text.replacingOccurrences(of: " today ", with: " ")
        }

        let names = ["sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7]
        for (name, weekday) in names where text.contains(" " + name + " ") {
            out.weekday = weekday
            text = text.replacingOccurrences(of: " " + name + " ", with: " ")
            break
        }

        if let (minutes, matched) = time(in: text) {
            out.minutes = minutes
            text = text.replacingOccurrences(of: matched, with: " ")
        }

        // Tidy what is left: the words around the time that only exist to point
        // at it ("at", "on", "by") and stray spaces.
        var title = text
        for junk in [" at ", " on ", " by ", "  "] {
            while title.contains(junk) { title = title.replacingOccurrences(of: junk, with: " ") }
        }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        title = title.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:"))
        if let first = title.first { title = String(first).uppercased() + title.dropFirst() }
        out.title = title
        return out
    }

    /// "4pm", "4 pm", "16:30", "at 4:15 in the afternoon" — the first time in the
    /// sentence, with the text it occupied so it can come out of the title.
    static func time(in text: String) -> (Int, String)? {
        let pattern = #"(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)?(\s*in the (morning|afternoon|evening))?"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let m = re.firstMatch(in: text, range: range) else { return nil }
        guard let hourRange = Range(m.range(at: 1), in: text) else { return nil }
        let hasColon = m.range(at: 2).location != NSNotFound
        let suffix = m.range(at: 3).location != NSNotFound ? (Range(m.range(at: 3), in: text).map { String(text[$0]) } ?? "") : ""
        let partOfDay = m.range(at: 5).location != NSNotFound ? (Range(m.range(at: 5), in: text).map { String(text[$0]) } ?? "") : ""
        // A bare small number is not a time ("upload 3 kdp covers").
        if suffix.isEmpty && partOfDay.isEmpty && !hasColon { return nil }
        guard var hour = Int(text[hourRange]) else { return nil }
        var minute = 0
        if hasColon, let mr = Range(m.range(at: 2), in: text), let mm = Int(text[mr]) { minute = mm }
        let isPM = suffix.hasPrefix("p") || partOfDay == "afternoon" || partOfDay == "evening"
        let isAM = suffix.hasPrefix("a") || partOfDay == "morning"
        if isPM && hour < 12 { hour += 12 }
        if isAM && hour == 12 { hour = 0 }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        let matched = Range(m.range(at: 0), in: text).map { String(text[$0]) } ?? ""
        return (hour * 60 + minute, matched)
    }

    static func day(for parsed: Parsed, now: Date = Date(), calendar: Calendar = .current) -> Date {
        var base = calendar.startOfDay(for: now)
        if let weekday = parsed.weekday {
            let current = calendar.component(.weekday, from: base)
            var delta = (weekday - current + 7) % 7
            if delta == 0 { delta = 7 }   // "monday" said on a Monday means the next one
            base = calendar.date(byAdding: .day, value: delta, to: base) ?? base
        } else if let offset = parsed.dayOffset {
            base = calendar.date(byAdding: .day, value: offset, to: base) ?? base
        }
        return base
    }
}

// MARK: - speaking it

/// Listens once, for one task. The microphone and speech permissions are asked
/// for here, the first time he taps, and never again.
@MainActor
final class SpeechCapture: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var error: String?
    @Published private(set) var heard = ""

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    var available: Bool { SFSpeechRecognizer(locale: Locale(identifier: "en-US"))?.isAvailable ?? false }

    func start(onText: @escaping (String) -> Void) {
        error = nil
        heard = ""
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else {
                    self.error = "Speech recognition is off. Turn it on in System Settings, Privacy and Security, Speech Recognition."
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    Task { @MainActor in
                        guard ok else {
                            self.error = "The microphone is off. Turn Momentum on in System Settings, Privacy and Security, Microphone."
                            return
                        }
                        self.begin(onText: onText)
                    }
                }
            }
        }
    }

    private func begin(onText: @escaping (String) -> Void) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")) ?? SFSpeechRecognizer() else {
            error = "No speech recogniser is available on this Mac."
            return
        }
        self.recognizer = recognizer
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        do { try engine.start() } catch {
            self.error = "Could not start the microphone: \(error.localizedDescription)"
            return
        }
        listening = true

        task = recognizer.recognitionTask(with: request) { [weak self] result, err in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    self.heard = text
                    if result.isFinal {
                        self.stop()
                        onText(text)
                    }
                }
                if let err, self.listening {
                    self.error = "I could not hear that: \(err.localizedDescription)"
                    self.stop()
                }
            }
        }
        // One utterance, then done: stop by itself if he goes quiet.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if self.listening { self.stop(); if !self.heard.isEmpty { onText(self.heard) } }
        }
    }

    func stop() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        listening = false
    }
}
