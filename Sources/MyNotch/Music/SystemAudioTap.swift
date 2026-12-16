import CoreAudio
import Foundation

// All state is confined to `queue`, which also receives the audio callbacks.
final class SystemAudioTap: @unchecked Sendable {
    private let queue = DispatchQueue(label: "mynotch.audio-tap", qos: .userInteractive)
    private let onLevels: @Sendable ([Float], _ isSilent: Bool) -> Void

    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    private var spectrum = AudioSpectrum()
    private var samples: [Float] = []

    init(onLevels: @escaping @Sendable ([Float], Bool) -> Void) {
        self.onLevels = onLevels
    }

    func start() {
        queue.async { [self] in
            guard procedure == nil else { return }
            let status = open()
            if status != noErr {
                NSLog("mynotch could not capture system audio: \(status)")
                close()
            }
        }
    }

    func stop() {
        queue.async { [self] in close() }
    }

    private func open() -> OSStatus {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else { return status }

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "mynotch audio levels",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard status == noErr else { return status }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        status = AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format)
        guard status == noErr else { return status }
        let sampleRate = format.mSampleRate

        status = AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue) { [weak self] _, input, _, _, _ in
            self?.receive(input, sampleRate: sampleRate)
        }
        guard status == noErr else { return status }
        return AudioDeviceStart(device, procedure)
    }

    private func close() {
        if let procedure {
            AudioDeviceStop(device, procedure)
            AudioDeviceDestroyIOProcID(device, procedure)
        }
        procedure = nil
        if device != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(device)
        }
        if tap != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tap)
        }
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        samples = []
        spectrum = AudioSpectrum()
    }

    private func receive(_ input: UnsafePointer<AudioBufferList>, sampleRate: Double) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let buffer = buffers.first, let data = buffer.mData else { return }
        let channels = max(1, Int(buffer.mNumberChannels))
        let values = UnsafeBufferPointer(
            start: data.assumingMemoryBound(to: Float.self),
            count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        )
        samples += stride(from: 0, to: values.count, by: channels).map { values[$0] }
        guard samples.count >= AudioSpectrum.sampleCount else { return }
        let block = Array(samples.suffix(AudioSpectrum.sampleCount))
        samples.removeAll(keepingCapacity: true)
        // Without the recording permission macOS still delivers buffers, filled with exact zeros.
        let isSilent = block.allSatisfy { $0 == 0 }
        onLevels(spectrum.levels(of: block, sampleRate: sampleRate), isSilent)
    }
}
