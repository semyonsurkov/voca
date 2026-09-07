import CoreAudio
import XCTest

final class AudioInputDevicesTests: XCTestCase {
    func testBothBluetoothTransportsAreAvoided() {
        XCTAssertTrue(AudioInputDevices.isBluetoothTransport(kAudioDeviceTransportTypeBluetooth))
        XCTAssertTrue(AudioInputDevices.isBluetoothTransport(kAudioDeviceTransportTypeBluetoothLE))
        XCTAssertFalse(AudioInputDevices.isBluetoothTransport(kAudioDeviceTransportTypeBuiltIn))
    }
}
