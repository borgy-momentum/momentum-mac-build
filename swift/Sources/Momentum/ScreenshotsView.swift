import AppKit
import SwiftUI

struct ScreenshotsView: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var agent = CaptureAgent.shared

    private let columns = [GridItem(.adaptive(minimum: 240, maximum: 340), spacing: 16)]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Today's screenshots").font(.system(size: 22, weight: .heavy))
                Spacer()
                if !agent.shots.isEmpty {
                    Text("\(agent.shots.count) capture\(agent.shots.count == 1 ? "" : "s") today")
                        .foregroundStyle(Theme.muted(scheme))
                }
                Button("Refresh") { agent.refreshList() }.buttonStyle(.bordered)
            }

            if agent.shots.isEmpty {
                VStack(spacing: 6) {
                    Text("Nothing yet today").font(.system(size: 16, weight: .bold))
                    Text("Captures appear here while a task is running, one every 30 minutes.")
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
        .onAppear { agent.refreshList() }
    }
}

/// Shown only when a real grab failed. Never a system dialog, never a repeat.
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
