import Foundation
import os

/// Temporarily lowers system volume while recording.
/// Port of apps/desktop/src-tauri/src/audio.rs beginAudioDucking/endAudioDucking.
/// Gated by Preferences.muteMusicWhileDictating.
///
/// osascript calls run on background threads (Task.detached) — main thread never blocked.
@MainActor
final class AudioDucking {
    static let shared = AudioDucking()
    private init() {}

    private let duckingLevel: Int = 15
    private var savedVolume: Int?

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "AudioDucking")

    func begin() {
        guard Preferences.shared.muteMusicWhileDictating else { return }
        logger.info("AudioDucking: begin")
        let level = duckingLevel
        // [self] — strong capture is fine for a singleton; avoids Swift 6 "captured var" error.
        Task.detached(priority: .userInitiated) { [self] in
            let current = Self.getVolumeSync()
            await MainActor.run { self.savedVolume = current }
            try? await Task.sleep(nanoseconds: 140_000_000)
            Self.setVolumeSync(level)
        }
    }

    func end() {
        guard let saved = savedVolume else { return }
        savedVolume = nil
        logger.info("AudioDucking: restoring to \(saved)%")
        let v = saved
        Task.detached(priority: .userInitiated) {
            Self.setVolumeSync(v)
        }
    }

    // MARK: - osascript helpers (nonisolated — safe to call from any thread)

    nonisolated private static func getVolumeSync() -> Int {
        let result = runAppleScriptSync("output volume of (get volume settings)")
        return Int(result.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 50
    }

    nonisolated private static func setVolumeSync(_ value: Int) {
        let clamped = max(0, min(100, value))
        _ = runAppleScriptSync("set volume output volume \(clamped)")
    }

    @discardableResult
    nonisolated private static func runAppleScriptSync(_ script: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}
