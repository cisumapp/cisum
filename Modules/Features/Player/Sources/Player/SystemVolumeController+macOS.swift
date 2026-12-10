import AVFoundation
import SwiftUI

#if os(macOS)
import AppKit
import AudioToolbox
import CoreAudio

/// The Mac's output volume, read from and written to the default output device.
///
/// On iOS the system volume belongs to the hardware buttons and an `MPVolumeView`; on macOS it
/// is a CoreAudio device property, so the transport's volume control moves the real thing rather
/// than a private gain.
@Observable @MainActor
public final class SystemVolumeController {
    public enum VolumeButtonEventDirection {
        case up
        case down
    }

    public static let shared = SystemVolumeController()

    public var volume: Double = 0.5
    public var isUserDragging: Bool = false
    public var showsSystemVolumeHUD: Bool = false

    public var onSystemVolumeChanged: ((Float, Float) -> Void)?
    public var onSystemVolumeButtonEvent: ((VolumeButtonEventDirection, Float) -> Void)?

    @ObservationIgnored private var listenerDevice: AudioDeviceID?
    @ObservationIgnored private var listenerBlock: AudioObjectPropertyListenerBlock?

    public init() {
        if let current = Self.readVolume() {
            volume = Double(current)
        }
    }

    /// Writes `volume` to the output device. Called while the slider drags.
    public func applyVolumeToSystem() {
        guard let device = Self.defaultOutputDevice() else { return }
        var scalar = Float32(min(max(volume, 0), 1))
        var address = Self.volumeAddress
        guard AudioObjectHasProperty(device, &address) else { return }
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar)
    }

    /// Starts following the device's volume, so a change from the menu bar or the keyboard shows
    /// in the slider.
    public func activate() {
        guard listenerBlock == nil, let device = Self.defaultOutputDevice() else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        var address = Self.volumeAddress
        guard AudioObjectAddPropertyListenerBlock(device, &address, .main, block) == noErr else { return }
        listenerDevice = device
        listenerBlock = block
        refresh()
    }

    public func deactivate() {
        guard let device = listenerDevice, let block = listenerBlock else { return }
        var address = Self.volumeAddress
        AudioObjectRemovePropertyListenerBlock(device, &address, .main, block)
        listenerDevice = nil
        listenerBlock = nil
    }

    private func refresh() {
        // The slider owns the value while it is being dragged.
        guard !isUserDragging, let current = Self.readVolume() else { return }
        volume = Double(current)
    }

    // MARK: - CoreAudio

    private static var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func readVolume() -> Float32? {
        guard let device = defaultOutputDevice() else { return nil }
        var address = volumeAddress
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var scalar = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &scalar) == noErr else { return nil }
        return scalar
    }
}
#endif
