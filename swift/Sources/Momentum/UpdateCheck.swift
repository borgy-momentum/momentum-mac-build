import AppKit
import SwiftUI

/// What the app knows about the latest published Mac build.
struct BuildPointer: Codable, Equatable {
    let version: String
    let build: Int
    let commit: String
    let url: String?
    let published_at: String?
}

/// Reads the published build pointer from the same Worker the app uses. Nothing
/// is downloaded or installed: when the published build is newer than this copy,
/// the header offers a link and he decides what to do with it.
@MainActor
final class UpdateCheck: ObservableObject {
    static let shared = UpdateCheck()
    @Published var newer: BuildPointer?

    var currentCommit: String {
        (Bundle.main.object(forInfoDictionaryKey: "MomentumBuildCommit") as? String) ?? ""
    }

    var currentBuild: Int {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return Int(raw ?? "") ?? 0
    }

    func check() async {
        // A build without a stamp (a dev run) never nags.
        guard !currentCommit.isEmpty, currentBuild > 0 else { return }
        guard let url = URL(string: "https://momentum.whatifyday.workers.dev/api/builds/mac") else { return }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let pointer = try JSONDecoder().decode(BuildPointer.self, from: data)
            if pointer.build > currentBuild, pointer.commit != currentCommit {
                newer = pointer
            }
        } catch {
            // Being offline is not a problem worth showing him.
        }
    }

    func open(_ pointer: BuildPointer) {
        guard let raw = pointer.url, let url = URL(string: raw) else { return }
        NSWorkspace.shared.open(url)
    }
}

/// The header pill: only there when a newer build exists.
struct UpdatePill: View {
    @Environment(\.colorScheme) private var scheme
    @StateObject private var checker = UpdateCheck.shared

    var body: some View {
        if let newer = checker.newer {
            Button {
                checker.open(newer)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 12, weight: .bold))
                    Text("New build \(newer.version)")
                        .font(.system(size: 12.5, weight: .bold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Theme.accentSoft(scheme))
                .foregroundStyle(Theme.accent(scheme))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Download the newer build, then quit and replace the app")
        }
    }
}
