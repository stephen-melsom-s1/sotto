import AVFoundation
import Testing

@testable import SottoSpeech

@Test(arguments: [true, false]) func speechBufferReadsOneChannel(interleaved: Bool) throws {
    let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 2, interleaved: interleaved))
    let audio = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600))
    audio.frameLength = 1600
    for frame in 0..<1600 {
        audio.floatChannelData![0][frame * audio.stride] = 0.25
        audio.floatChannelData![1][frame * audio.stride] = -0.75
    }
    let buffer = SpeechBuffer()
    buffer.append(audio)
    let samples = try buffer.samples()
    #expect(samples.count == 1600 && samples.allSatisfy { abs($0 - 0.25) < 0.001 })
}
