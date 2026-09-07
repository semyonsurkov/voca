import Carbon
import XCTest

@MainActor
final class GlobalHotkeyTests: XCTestCase {
    func testPhysicalReleaseStopsRecordingInsideSyntheticWindow() async throws {
        let hotkey = GlobalHotkey(keyState: { _ in false })
        defer { hotkey.stop() }
        let stopped = expectation(description: "physical release")
        hotkey.onKeyUp = { stopped.fulfill() }
        let pressed = try event(flags: [.maskControl, .maskAlternate])
        _ = hotkey.handleEvent(type: .flagsChanged, event: pressed)
        hotkey.beginSyntheticInput()
        _ = hotkey.handleEvent(type: .flagsChanged, event: try event(flags: []))
        await fulfillment(of: [stopped], timeout: 1)
    }

    func testSyntheticEventsDoNotStartRecordingOrRevokeOwnership() async throws {
        let hotkey = GlobalHotkey(keyState: { _ in true })
        defer { hotkey.stop() }
        let started = expectation(description: "no synthetic start")
        started.isInverted = true
        hotkey.onKeyDown = { started.fulfill() }
        let synthetic = try event(flags: [.maskControl, .maskAlternate])
        synthetic.setIntegerValueField(.eventSourceUserData, value: LiveTyper.eventSignature)
        _ = hotkey.handleEvent(type: .flagsChanged, event: synthetic)
        _ = hotkey.handleEvent(type: .keyDown, event: synthetic)
        XCTAssertEqual(hotkey.foreignInputRevision, 0)
        await fulfillment(of: [started], timeout: 0.15)
    }

    func testForeignClickImmediatelyRevokesOwnership() throws {
        let hotkey = GlobalHotkey()
        let previous = hotkey.foreignInputRevision
        _ = hotkey.handleEvent(type: .leftMouseDown, event: try event(flags: []))
        XCTAssertNotEqual(hotkey.foreignInputRevision, previous)
    }

    func testClickInsideVocaDoesNotRevokeOwnership() throws {
        let hotkey = GlobalHotkey()
        let previous = hotkey.foreignInputRevision
        let click = try event(flags: [])
        click.setIntegerValueField(
            .eventTargetUnixProcessID,
            value: Int64(ProcessInfo.processInfo.processIdentifier)
        )
        _ = hotkey.handleEvent(type: .leftMouseDown, event: click)
        XCTAssertEqual(hotkey.foreignInputRevision, previous)
    }

    func testEscapeCancelsWithoutCountingAsForeignInput() async throws {
        let hotkey = GlobalHotkey()
        let cancelled = expectation(description: "cancel")
        hotkey.onCancel = { cancelled.fulfill() }
        hotkey.escapeArmed = true
        let escape = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Escape), keyDown: true))
        XCTAssertNil(hotkey.handleEvent(type: .keyDown, event: escape))
        XCTAssertEqual(hotkey.foreignInputRevision, 0)
        await fulfillment(of: [cancelled], timeout: 1)
    }

    func testHotkeyAutoRepeatDoesNotDetachLiveTyping() throws {
        let hotkey = GlobalHotkey(keyState: { _ in true })
        defer { hotkey.stop() }
        hotkey.applyConfigJSON("{\"key\":\"A\",\"ctrl\":true}")
        let key = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_A), keyDown: true))
        key.flags = .maskControl
        _ = hotkey.handleEvent(type: .keyDown, event: key)
        key.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        XCTAssertNil(hotkey.handleEvent(type: .keyDown, event: key))
        XCTAssertEqual(hotkey.foreignInputRevision, 0)
    }

    func testSyntheticModifierReleaseDoesNotStopPhysicallyHeldKeys() async throws {
        let hotkey = GlobalHotkey(keyState: { _ in true })
        let stopped = expectation(description: "keys are still held")
        stopped.isInverted = true
        hotkey.onKeyUp = { stopped.fulfill() }
        _ = hotkey.handleEvent(type: .flagsChanged, event: try event(flags: [.maskControl, .maskAlternate]))
        hotkey.beginSyntheticInput()
        _ = hotkey.handleEvent(type: .flagsChanged, event: try event(flags: []))
        await fulfillment(of: [stopped], timeout: 0.2)
        hotkey.onKeyUp = nil
        hotkey.stop()
    }

    /// Воспроизводит баг: виртуальная HID-клавиатура (Karabiner-Elements)
    /// отдаёт «отпущено» на непрерывно зажатых модификаторах, хотя человек их
    /// держит и никакой своей печати ещё не было. Без окна печати перепроверка
    /// физического состояния вообще не должна запускаться.
    func testUnreliablePhysicalReadDoesNotStopHoldWithoutTyping() async throws {
        let hotkey = GlobalHotkey(keyState: { _ in false })
        defer { hotkey.stop() }
        let stopped = expectation(description: "should stay held without synthetic typing")
        stopped.isInverted = true
        hotkey.onKeyUp = { stopped.fulfill() }
        _ = hotkey.handleEvent(type: .flagsChanged, event: try event(flags: [.maskControl, .maskAlternate]))
        await fulfillment(of: [stopped], timeout: 0.3)
    }

    /// Одно случайное отрицательное чтение физического состояния во время
    /// окна печати не должно обрывать запись — нужно два подряд, иначе
    /// единичный сбой виртуальной клавиатуры выглядит как отпускание.
    func testSingleFlakyPhysicalReadDuringSyntheticWindowDoesNotStopHold() async throws {
        final class ReadCount: @unchecked Sendable { var value = 0 }
        let reads = ReadCount()
        let hotkey = GlobalHotkey(keyState: { _ in
            reads.value += 1
            return reads.value != 1   // first poll glitches to "released", rest report held
        })
        let stopped = expectation(description: "keys are still held")
        stopped.isInverted = true
        hotkey.onKeyUp = { stopped.fulfill() }
        _ = hotkey.handleEvent(type: .flagsChanged, event: try event(flags: [.maskControl, .maskAlternate]))
        hotkey.beginSyntheticInput()
        _ = hotkey.handleEvent(type: .flagsChanged, event: try event(flags: []))
        await fulfillment(of: [stopped], timeout: 0.2)
        hotkey.onKeyUp = nil
        hotkey.stop()
    }

    private func event(flags: CGEventFlags) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(source: nil))
        event.flags = flags
        return event
    }
}
