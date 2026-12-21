import CoreAudio
import Foundation

/// Audio straight from one input device, exactly as it delivers it, for recording.
///
/// This talks to Core Audio directly rather than through `AVAudioEngine`: with speech recognition's engine running
/// beside it, a second engine keeps being stopped by changes the first one causes, which cut a recording to pieces.
final class MicrophoneTap {
    let device: AudioDeviceID
    let sampleRate: Double
    let channels: Int
    private var proc: AudioDeviceIOProcID?
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

    /// `receive` gets every buffer on an audio queue. `changed` is called on the main queue when the device goes away or
    /// changes its format, or the Mac's default input changes: check `isCurrent`.
    init(device: AudioDeviceID, receive: @escaping (UnsafePointer<AudioBufferList>) -> Void, changed: @escaping @MainActor () -> Void) throws {
        self.device = device
        guard let format = Self.format(of: device) else { throw EpisodeRecorder.Problem(text: "No microphone was found.") }
        sampleRate = format.rate
        channels = format.channels
        let queue = DispatchQueue(label: "app.theseus.microphone", qos: .userInteractive)
        var status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { _, input, _, _, _ in receive(input) }
        if status == noErr { status = AudioDeviceStart(device, proc) }
        guard status == noErr else {
            stop()
            throw EpisodeRecorder.Problem(text: "The microphone couldn’t be started (error \(status)).")
        }
        let onChange: AudioObjectPropertyListenerBlock = { _, _ in MainActor.assumeIsolated { changed() } }
        for (object, selector, scope) in [(device, kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal),
                                          (device, kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal),
                                          (device, kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput),
                                          (AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal)] {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            if AudioObjectAddPropertyListenerBlock(object, &address, .main, onChange) == noErr { listeners.append((object, address, onChange)) }
        }
    }

    deinit { stop() }

    func stop() {
        for (object, address, block) in listeners {
            var address = address
            AudioObjectRemovePropertyListenerBlock(object, &address, .main, block)
        }
        listeners = []
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        proc = nil
    }

    /// The device still delivers audio in the format it had when this started.
    var isCurrent: Bool { Self.format(of: device).map { $0.rate == sampleRate && $0.channels == channels } ?? false }

    /// nil when the device is gone or has no input.
    static func format(of device: AudioDeviceID) -> (rate: Double, channels: Int)? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var rate = 0.0
        var size = UInt32(MemoryLayout<Double>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr, rate > 0 else { return nil }
        address.mSelector = kAudioDevicePropertyStreamConfiguration
        address.mScope = kAudioObjectPropertyScopeInput
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return nil }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return nil }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        let channels = list.reduce(0) { $0 + Int($1.mNumberChannels) }
        return channels > 0 ? (rate, channels) : nil
    }

    static var defaultInput: AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr, id != 0 else { return nil }
        return id
    }
}
