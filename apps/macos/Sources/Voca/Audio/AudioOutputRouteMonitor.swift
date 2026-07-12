import CoreAudio
import Foundation

enum AudioOutputRouteMonitor {
    private static let highQualitySampleRate: Float64 = 40_000
    private static let requiredStableReadings = 3
    private static let pollingInterval = Duration.milliseconds(100)
    private static let recoveryTimeout = Duration.seconds(8)

    static func waitForHighQualityBluetoothOutput() async {
        guard outputState()?.isBluetooth == true else { return }

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: recoveryTimeout)
        var stableReadings = 0

        while clock.now < deadline {
            if let state = outputState(),
               state.isBluetooth,
               state.sampleRate >= highQualitySampleRate {
                stableReadings += 1
                if stableReadings >= requiredStableReadings { return }
            } else {
                stableReadings = 0
            }

            try? await Task.sleep(for: pollingInterval)
            guard !Task.isCancelled else { return }
        }
    }

    private static func outputState() -> (isBluetooth: Bool, sampleRate: Float64)? {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var deviceIDSize = UInt32(MemoryLayout<AudioObjectID>.size)
        var defaultOutputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultOutputAddress,
            0,
            nil,
            &deviceIDSize,
            &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else { return nil }

        var transportType: UInt32 = 0
        var transportTypeSize = UInt32(MemoryLayout<UInt32>.size)
        var transportAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectGetPropertyData(
            deviceID,
            &transportAddress,
            0,
            nil,
            &transportTypeSize,
            &transportType
        ) == noErr else { return nil }

        var sampleRate: Float64 = 0
        var sampleRateSize = UInt32(MemoryLayout<Float64>.size)
        var sampleRateAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectGetPropertyData(
            deviceID,
            &sampleRateAddress,
            0,
            nil,
            &sampleRateSize,
            &sampleRate
        ) == noErr else { return nil }

        return (transportType == kAudioDeviceTransportTypeBluetooth, sampleRate)
    }
}
