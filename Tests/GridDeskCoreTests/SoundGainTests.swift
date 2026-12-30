import CoreAudio
import XCTest
@testable import GridDeskCore

final class SoundGainTests: XCTestCase {
    /// Runs one buffer through `gain`; each inner array is one interleaved buffer with the given number of channels.
    private func render(_ gain: inout SoundGain, _ input: [(channels: Int, samples: [Float])], outputs: [(channels: Int, count: Int)]) -> [[Float]] {
        func list(_ buffers: [(Int, [Float])]) -> UnsafeMutableAudioBufferListPointer {
            let list = AudioBufferList.allocate(maximumBuffers: max(1, buffers.count))
            for (i, (channels, samples)) in buffers.enumerated() {
                let data = UnsafeMutablePointer<Float>.allocate(capacity: samples.count)
                data.initialize(from: samples, count: samples.count)
                list[i] = AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(samples.count * 4), mData: data)
            }
            return list
        }
        let source = list(input.map { ($0.channels, $0.samples) })
        let target = list(outputs.map { ($0.channels, [Float](repeating: 9, count: $0.count * $0.channels)) }) // 9: must be overwritten
        defer { for l in [source, target] { for b in l { free(b.mData) }; free(l.unsafeMutablePointer) } }
        gain.render(source.unsafePointer, target.unsafeMutablePointer)
        return target.map { b in Array(UnsafeBufferPointer(start: b.mData!.assumingMemoryBound(to: Float.self), count: Int(b.mDataByteSize) / 4)) }
    }

    func testUnchangedVolumeCopiesExactly() {
        var gain = SoundGain(1)
        XCTAssertEqual(render(&gain, [(2, [0.1, -0.2, 0.3, -0.4])], outputs: [(2, 2)]), [[0.1, -0.2, 0.3, -0.4]])
        XCTAssertEqual(gain.loudestInput, 0.4)
        XCTAssertEqual(gain.loudestOutput, 0.4)
    }

    func testHalfVolumeAndMute() {
        var gain = SoundGain(0.5)
        XCTAssertEqual(render(&gain, [(2, [0.2, -0.4])], outputs: [(2, 1)]), [[0.1, -0.2]])
        gain = SoundGain(0)
        XCTAssertEqual(render(&gain, [(2, [0.2, -0.4])], outputs: [(2, 1)]), [[0, 0]])
    }

    func testChangeIsGradualAndThenStays() {
        var gain = SoundGain(1)
        gain.target = 0
        let first = render(&gain, [(1, [0.8, 0.8, 0.8, 0.8])], outputs: [(1, 4)])[0]
        for (a, b) in zip(first, [0.8, 0.6, 0.4, 0.2] as [Float]) { XCTAssertEqual(a, b, accuracy: 1e-5) }
        XCTAssertEqual(render(&gain, [(1, [0.8, 0.8])], outputs: [(1, 2)])[0], [0, 0])
    }

    func testLoudSoundNeverExceedsFullScale() {
        var gain = SoundGain(1.5)
        let out = render(&gain, [(1, [0.5, 0.95, 1, -1])], outputs: [(1, 4)])[0]
        XCTAssertEqual(out[0], 0.75)
        XCTAssertTrue(out.allSatisfy { abs($0) < 1 })
        XCTAssertLessThan(out[1], out[2]) // still in order: no flat top
        XCTAssertEqual(out[2], -out[3])
    }

    func testOtherChannelLayouts() {
        var gain = SoundGain(1)
        // One buffer per channel, as many interfaces have it.
        XCTAssertEqual(render(&gain, [(2, [0.1, 0.2, 0.3, 0.4])], outputs: [(1, 2), (1, 2)]), [[0.1, 0.3], [0.2, 0.4]])
        // Mono sound on stereo speakers, and stereo on a device with four channels.
        XCTAssertEqual(render(&gain, [(1, [0.1, 0.2])], outputs: [(2, 2)]), [[0.1, 0.1, 0.2, 0.2]])
        XCTAssertEqual(render(&gain, [(2, [0.1, 0.2])], outputs: [(4, 1)]), [[0.1, 0.2, 0, 0]])
        // The microphone of a headset comes before the app's sound and must not be played.
        XCTAssertEqual(render(&gain, [(1, [0.7]), (2, [0.1, 0.2])], outputs: [(2, 1)]), [[0.1, 0.2]])
    }

    func testMissingOrShortBuffersAreSilence() {
        var gain = SoundGain(1)
        XCTAssertEqual(render(&gain, [(2, [])], outputs: [(2, 2)]), [[0, 0, 0, 0]])
        XCTAssertEqual(render(&gain, [(2, [0.1, 0.2])], outputs: [(2, 2)]), [[0.1, 0.2, 0, 0]])
    }
}
