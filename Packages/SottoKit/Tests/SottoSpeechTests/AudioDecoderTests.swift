import Foundation
import Testing

@testable import SottoSpeech

@Test func aMissingFileIsReportedByPath() {
    let error = #expect(throws: AudioDecodingError.self) {
        try AudioDecoder.samples(of: URL(fileURLWithPath: "/nope/missing.wav"))
    }
    #expect(error?.localizedDescription.contains("/nope/missing.wav") == true)
}
