import AudioToolbox
import CoreAudio
import Foundation

/// The default output device's volume and mute, through Core Audio. Some
/// outputs (HDMI, some USB DACs) have no volume of their own: then `level` is nil.
final class Volume {
    /// Called on the main queue whenever the level or mute changes, here or elsewhere.
    var changed: ((Double, Bool) -> Void)?
    private var device = AudioObjectID(kAudioObjectUnknown)

    private static var defaultOutput = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    private static var mainVolume = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private static var mute = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    private lazy var onChange: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        guard let self else { return }
        self.changed?(self.level ?? 0, self.muted)
    }

    init() {
        attach()
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutput, .main) { [weak self] _, _ in
            self?.attach()
            if let self { self.changed?(self.level ?? 0, self.muted) }
        }
    }

    /// Follows the current default output (headphones plugged in, AirPods connecting).
    private func attach() {
        if device != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(device, &Self.mainVolume, .main, onChange)
            AudioObjectRemovePropertyListenerBlock(device, &Self.mute, .main, onChange)
        }
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &Self.defaultOutput, 0, nil, &size, &id)
        device = id
        AudioObjectAddPropertyListenerBlock(device, &Self.mainVolume, .main, onChange)
        AudioObjectAddPropertyListenerBlock(device, &Self.mute, .main, onChange)
    }

    var level: Double? {
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &Self.mainVolume, 0, nil, &size, &v) == noErr else { return nil }
        return Double(v)
    }

    var muted: Bool {
        var v = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &Self.mute, 0, nil, &size, &v) == noErr else { return false }
        return v != 0
    }

    func set(level: Double) {
        var v = Float32(min(1, max(0, level)))
        AudioObjectSetPropertyData(device, &Self.mainVolume, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
    }

    func set(muted: Bool) {
        var v = UInt32(muted ? 1 : 0)
        AudioObjectSetPropertyData(device, &Self.mute, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v)
    }
}
