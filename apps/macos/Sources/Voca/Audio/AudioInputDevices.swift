import CoreAudio
import Foundation
import os

/// Выбор устройства, с которого ведётся запись.
///
/// Существует ради Bluetooth-гарнитур. Пока приложение не трогает микрофон,
/// наушники играют в режиме A2DP, то есть стерео и с нормальной полосой. Стоит
/// открыть на них микрофон, и macOS переводит устройство в гарнитурный режим:
/// вход и выход становятся моно на 16 кГц, воспроизведение обрывается на время
/// переключения, а сам переход занимает около секунды, в течение которой запись
/// физически пуста. Поэтому запись уводится на встроенный микрофон, а наушники
/// остаются нетронутыми.
///
/// Возвращаются идентификаторы CoreAudio, потому что у аудиоустройства
/// `AVCaptureDevice.uniqueID` это ровно он, и по нему устройство находится
/// однозначно.
enum AudioInputDevices {
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "AudioInputDevices")

    /// Идентификатор встроенного микрофона, если писать нужно с него, или `nil`,
    /// если подходит системное устройство по умолчанию.
    static func preferredCaptureDeviceUID(avoidingBluetooth: Bool) -> String? {
        guard avoidingBluetooth else { return nil }
        guard let current = defaultInputDeviceID() else { return nil }
        guard isBluetoothTransport(transportType(of: current)) else { return nil }

        guard let builtIn = builtInInputDeviceID(), let uid = deviceUID(of: builtIn) else {
            logger.notice("Default input is Bluetooth and no built-in microphone found, keeping it")
            return nil
        }
        return uid
    }

    // MARK: - CoreAudio

    static func isBluetoothTransport(_ transport: UInt32?) -> Bool {
        transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func defaultInputDeviceID() -> AudioDeviceID? {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private static func builtInInputDeviceID() -> AudioDeviceID? {
        allDeviceIDs().first { device in
            transportType(of: device) == kAudioDeviceTransportTypeBuiltIn && inputChannelCount(of: device) > 0
        }
    }

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size
        ) == noErr else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        guard count > 0 else { return [] }

        var devices = [AudioDeviceID](repeating: AudioDeviceID(kAudioObjectUnknown), count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &devices
        ) == noErr else { return [] }
        return devices
    }

    private static func transportType(of device: AudioDeviceID) -> UInt32? {
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr else { return nil }
        return transport
    }

    private static func deviceUID(of device: AudioDeviceID) -> String? {
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    private static func inputChannelCount(of device: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }

        let buffer = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { buffer.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, buffer) == noErr else { return 0 }

        let list = UnsafeMutableAudioBufferListPointer(buffer.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }
}
