import CoreAudio

/// Copies sound from one set of buffers to another and changes its volume on the way.
///
/// `render` runs on the audio thread: no memory allocation, no locks, no Objective-C.
public struct SoundGain {
    /// Volume to reach, 1 = unchanged.
    public var target: Float
    /// Volume at the end of the last buffer.
    public private(set) var current: Float
    /// Loudest samples since they were last set to 0.
    public var loudestInput: Float = 0
    public var loudestOutput: Float = 0

    public init(_ gain: Float) { (target, current) = (gain, gain) }

    /// Plays the last input buffer (the app's sound) on the first two channels of the output; the rest stays silent.
    public mutating func render(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>) {
        let sources = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let targets = UnsafeMutableAudioBufferListPointer(output)
        for target in targets { if let data = target.mData { memset(data, 0, Int(target.mDataByteSize)) } }
        guard let source = sources.last, let from = source.mData?.assumingMemoryBound(to: Float.self), source.mNumberChannels > 0 else { return }
        let sourceChannels = Int(source.mNumberChannels), frames = Int(source.mDataByteSize) / (4 * sourceChannels)
        guard frames > 0 else { return }

        // Moving to a new volume within one buffer avoids clicks.
        let start = current, step = (target - current) / Float(frames)
        var channel = 0 // counted over all buffers: some devices have one buffer per channel
        for buffer in targets {
            let channels = Int(buffer.mNumberChannels)
            guard let to = buffer.mData?.assumingMemoryBound(to: Float.self), channels > 0 else { continue }
            let count = min(frames, Int(buffer.mDataByteSize) / (4 * channels))
            for c in 0..<channels where channel + c < 2 {
                let sourceChannel = min(channel + c, sourceChannels - 1)
                var gain = start
                for i in 0..<count {
                    let sample = from[i * sourceChannels + sourceChannel], result = Self.limited(sample * gain)
                    to[i * channels + c] = result
                    loudestInput = max(loudestInput, abs(sample))
                    loudestOutput = max(loudestOutput, abs(result))
                    gain += step
                }
            }
            channel += channels
        }
        current = target
    }

    /// Rounds off peaks that a volume above 100% would cut. Quieter samples stay exactly as they are.
    static func limited(_ x: Float) -> Float {
        let size = abs(x), knee: Float = 0.9
        guard size > knee else { return x }
        let over = (size - knee) / (1 - knee)
        return (knee + (1 - knee) * (over / (1 + over))) * (x < 0 ? -1 : 1)
    }
}
