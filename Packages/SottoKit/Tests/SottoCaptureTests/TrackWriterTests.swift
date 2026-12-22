import AVFoundation
import Testing

@testable import SottoCapture

struct TrackWriterTests {
    private let url = URL.temporaryDirectory.appending(path: "sotto-\(UUID()).caf")
    private let start: UInt64 = 1_000_000_000

    private func tone(seconds: Double, rate: Double, channels: AVAudioChannelCount = 1) throws -> AVAudioPCMBuffer {
        let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels))
        let format = channels > 2
            ? AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout)
            : try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
        let count = AVAudioFrameCount(seconds * rate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        for channel in 0..<Int(channels) {
            for frame in 0..<Int(count) { buffer.floatChannelData![channel][frame] = 0.5 * sin(Float(frame) * 0.05) }
        }
        return buffer
    }

    private func hostTime(_ seconds: Double) -> UInt64 { start + AVAudioTime.hostTime(forSeconds: seconds) }

    private func recorded() throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
    }

    @Test func fillsALateStartAndGapsWithSilence() throws {
        let writer = try TrackWriter(url: url, start: start)
        writer.append(try tone(seconds: 1, rate: 48_000), hostTime: hostTime(0.5))
        writer.append(try tone(seconds: 1, rate: 48_000), hostTime: hostTime(3))
        let summary = try writer.finish()
        #expect(abs(summary.duration - 4) < 0.01)
        #expect(summary.peak > 0.45)
        let samples = try recorded()
        #expect(samples[0..<23_000].allSatisfy { $0 == 0 })
        #expect(samples[73_000..<143_000].allSatisfy { $0 == 0 })
        #expect(samples[145_000..<190_000].contains { $0 > 0.4 })
    }

    @Test func jitterAddsNothing() throws {
        let writer = try TrackWriter(url: url, start: start)
        for index in 0..<20 {
            writer.append(try tone(seconds: 0.1, rate: 48_000), hostTime: hostTime(Double(index) * 0.1 + 0.02))
        }
        #expect(abs(try writer.finish().duration - 2) < 0.001)
    }

    @Test(arguments: [(44_100.0, 2), (24_000.0, 1), (16_000.0, 1), (48_000.0, 6)] as [(Double, AVAudioChannelCount)])
    func convertsWhateverTheDeviceDelivers(rate: Double, channels: AVAudioChannelCount) throws {
        let writer = try TrackWriter(url: url, start: start)
        for index in 0..<10 {
            writer.append(try tone(seconds: 0.2, rate: rate, channels: channels), hostTime: hostTime(Double(index) * 0.2))
        }
        let summary = try writer.finish()
        #expect(abs(summary.duration - 2) < 0.02)
        #expect(summary.peak > 0.4)
    }
}
