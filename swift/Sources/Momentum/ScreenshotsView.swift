import AppKit
import SwiftUI

struct ScreenshotsView: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var agent = CaptureAgent.shared

    private let columns = [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 16)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today's screenshots").font(.system(size: 22, weight: .heavy))
                Spacer(minLength: 0)
                status
                Button("Refresh") { agent.prepare(); agent.refreshList() }.buttonStyle(.bordered)
            }

            // The page never promises captures it cannot take: when macOS is
            // holding Screen Recording back, that is the first thing on the page.
            if agent.needsPermission {
                blockedCard
            } else if let error = agent.lastError {
                Text(error)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(scheme == .dark ? Theme.hex(0xFFC65C) : Theme.hex(0xB47400))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(scheme == .dark ? Theme.hex(0x2C2312) : Theme.hex(0xFFF4E0))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.rMD, style: .continuous))
            }

            if agent.shots.isEmpty {
                VStack(spacing: 6) {
                    Text(agent.needsPermission ? "No captures, because Screen Recording is off"
                                               : "Nothing yet today")
                        .font(.system(size: 16, weight: .bold))
                    Text(agent.needsPermission
                         ? "Turn it on once, reopen Momentum, and the next capture lands by itself."
                         : "Captures appear here while a task is running, one every 30 minutes.")
                        .foregroundStyle(Theme.muted(scheme))
                }
                .frame(maxWidth: .infinity).padding(34).card(radius: Theme.rLG)
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(agent.shots) { shot in
                        Button {
                            NSWorkspace.shared.open(shot.url)
                        } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                if let image = NSImage(contentsOf: shot.url) {
                                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                        .frame(height: 150).clipped()
                                }
                                Text(shot.time).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Theme.muted(scheme))
                                    .padding(10)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .card(radius: Theme.rLG)
                    }
                }
            }
        }
        .onAppear { agent.prepare(); agent.refreshList() }
    }

    private var status: some View {
        Group {
            if agent.needsPermission {
                Text("Captures are not running")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(scheme == .dark ? Theme.hex(0xFFC65C) : Theme.hex(0xB47400))
            } else if let next = agent.nextDue {
                Text("Next capture \(next.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.muted(scheme))
            } else if !agent.shots.isEmpty {
                Text("\(agent.shots.count) capture\(agent.shots.count == 1 ? "" : "s") today")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.muted(scheme))
            }
        }
    }

    /// The one step he has to take, in the place he will look for it.
    private var blockedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .bold))
                Text(agent.locationNote ?? "macOS is not allowing Momentum to take screenshots, so nothing is being saved.")
                    .font(.system(size: 13.5, weight: .semibold))
            }
            Text("System Settings → Privacy & Security → Screen Recording → switch Momentum on, then quit and reopen it. macOS only applies the change to a fresh launch.")
                .font(.system(size: 12.5))
                .opacity(0.85)
            Text(agent.bundlePath)
                .font(.system(size: 10, design: .monospaced))
                .opacity(0.7)
            HStack(spacing: 8) {
                Button("Open Screen Recording") { agent.openSettings() }
                    .buttonStyle(.borderedProminent)
                Button("Quit and reopen") { agent.relaunch() }
                    .buttonStyle(.bordered)
                if agent.inApplications && !agent.isTranslocated {
                    Button("Reset and reopen") { agent.resetPermission() }
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(scheme == .dark ? Theme.hex(0x2C2312) : Theme.hex(0xFFF4E0))
        .foregroundStyle(scheme == .dark ? Theme.hex(0xFFC65C) : Theme.hex(0x8A5A00))
        .clipShape(RoundedRectangle(cornerRadius: Theme.rLG, style: .continuous))
    }
}

/// Shown only when the app cannot capture: a real grab failed, or the permission
/// is missing. Never a system dialog, never a repeat.
struct PermissionNote: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var agent = CaptureAgent.shared

    var body: some View {
        if agent.needsPermission {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(agent.locationNote ?? "Screen Recording is off, so nothing is being saved.")
                        .font(.system(size: 13, weight: .semibold))
                    Text(agent.bundlePath)
                        .font(.system(size: 10, design: .monospaced))
                        .opacity(0.75)
                }
                Spacer()
                if agent.inApplications && !agent.isTranslocated {
                    Button("Reset and reopen") { agent.resetPermission() }
                }
                Button("Quit and reopen") { agent.relaunch() }
                Button("Open settings") { agent.openSettings() }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Theme.accent(scheme))
            .foregroundStyle(.white)
        }
    }
}
