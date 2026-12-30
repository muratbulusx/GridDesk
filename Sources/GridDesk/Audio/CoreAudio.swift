import CoreAudio
import Foundation

/// Typed access to the properties of Core Audio objects.
extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ element: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    func has(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Bool {
        var address = Self.address(selector, scope, element)
        return AudioObjectHasProperty(self, &address)
    }

    func canSet(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope, element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> Bool {
        var address = Self.address(selector, scope, element), settable = DarwinBoolean(false)
        return AudioObjectHasProperty(self, &address) && AudioObjectIsPropertySettable(self, &address, &settable) == noErr && settable.boolValue
    }

    /// Value of a plain property (number, id).
    func value<T: Numeric & BitwiseCopyable>(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                           element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, as type: T.Type = T.self) -> T? {
        var address = Self.address(selector, scope, element), result = T.zero, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(self, &address, 0, nil, &size, &result) == noErr ? result : nil
    }

    func string(_ selector: AudioObjectPropertySelector) -> String? {
        var address = Self.address(selector, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain)
        var result: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &result) == noErr else { return nil }
        return result?.takeRetainedValue() as String?
    }

    func ids(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var address = Self.address(selector, scope, kAudioObjectPropertyElementMain), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(self, &address, 0, nil, &size, &result) == noErr else { return [] }
        return Array(result.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    @discardableResult
    func set<T: Numeric & BitwiseCopyable>(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                         element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, to value: T) -> Bool {
        var address = Self.address(selector, scope, element), value = value
        return AudioObjectSetPropertyData(self, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    /// Calls `body` on the main queue whenever the property changes, until the returned object is released.
    func observe(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                 element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, _ body: @escaping @MainActor () -> Void) -> AudioObservation? {
        AudioObservation(self, Self.address(selector, scope, element)) { MainActor.assumeIsolated(body) }
    }
}

final class AudioObservation {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock

    init?(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ body: @escaping () -> Void) {
        self.object = object
        self.address = address
        block = { _, _ in body() }
        guard AudioObjectAddPropertyListenerBlock(object, &self.address, .main, block) == noErr else { return nil }
    }

    deinit { AudioObjectRemovePropertyListenerBlock(object, &address, .main, block) }
}
