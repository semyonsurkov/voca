import AppKit
import Foundation
import os

@MainActor
final class MediaPlaybackController {
    static let shared = MediaPlaybackController()

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "MediaPlayback")
    private var pausedPlayers: [String] = []
    private var resumeTask: Task<Void, Never>?

    private init() {}

    func pausePlayingMedia() async {
        resumeTask?.cancel()
        await resumeTask?.value
        resumeTask = nil
        guard Preferences.shared.pauseMediaWhileDictating, pausedPlayers.isEmpty else { return }

        let runningBundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let candidates = [
            (bundleIdentifier: "com.spotify.client", name: "Spotify"),
            (bundleIdentifier: "com.apple.Music", name: "Music"),
        ].filter { runningBundleIDs.contains($0.bundleIdentifier) }.map(\.name)

        let players = await Task.detached(priority: .userInitiated) {
            Self.pausePlayingMediaSync(candidates)
        }.value

        pausedPlayers = players
        if !players.isEmpty {
            logger.info("Paused media players: \(players.joined(separator: ", "))")
        }
    }

    func resumePausedMedia() async {
        let players = pausedPlayers
        pausedPlayers = []
        guard !players.isEmpty else { return }

        await Task.detached(priority: .userInitiated) {
            Self.resumeMediaSync(players)
        }.value
        logger.info("Resumed media players: \(players.joined(separator: ", "))")
    }

    func resumePausedMediaAfterRecording() {
        let players = pausedPlayers
        pausedPlayers = []
        guard !players.isEmpty else { return }

        resumeTask?.cancel()
        resumeTask = Task { [weak self] in
            await AudioOutputRouteMonitor.waitForHighQualityBluetoothOutput()
            guard !Task.isCancelled else {
                self?.pausedPlayers = players
                return
            }
            await Task.detached(priority: .userInitiated) {
                Self.resumeMediaSync(players)
            }.value
            self?.logger.info("Resumed media players: \(players.joined(separator: ", "))")
            self?.resumeTask = nil
        }
    }

    func resumePausedMediaOnTermination() {
        let players = pausedPlayers
        pausedPlayers = []
        guard !players.isEmpty else { return }
        Self.resumeMediaSync(players)
    }

    nonisolated private static func pausePlayingMediaSync(_ candidates: [String]) -> [String] {
        candidates.filter { player in
            let script = """
                tell application "\(player)"
                    if player state is playing then
                        pause
                        return "paused"
                    end if
                end tell
                return "not playing"
                """
            return runAppleScriptSync(script) == "paused"
        }
    }

    nonisolated private static func resumeMediaSync(_ players: [String]) {
        for player in players {
            let script: String
            switch player {
            case "Spotify":
                script = "tell application \"Spotify\" to play"
            case "Music":
                script = "tell application \"Music\" to play"
            default:
                continue
            }
            _ = runAppleScriptSync(script)
        }
    }

    @discardableResult
    nonisolated private static func runAppleScriptSync(_ script: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        } catch {
            return ""
        }
    }
}
