import SwiftUI

@main struct SottoApp: App {
    @State private var recording = RecordingModel()

    var body: some Scene {
        Window("Sotto", id: "main") {
            RecordingView(recording: recording)
                .task { await recording.runSelfTestIfRequested() }
        }
        .windowResizability(.contentSize)
    }
}
