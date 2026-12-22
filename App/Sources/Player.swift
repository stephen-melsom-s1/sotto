import AVFoundation
import SottoExport
import SottoStore
import SwiftUI

@Observable final class Player {
    private(set) var time = 0.0
    private(set) var duration = 0.0
    private(set) var isPlaying = false
    private(set) var isAvailable = false
    var rate: Float = 1 { didSet { if isPlaying { player.rate = rate } } }

    private let player = AVPlayer()
    @ObservationIgnored private var observers: [Any] = []

    func load(_ transcript: Transcript) async {
        let main = URL(filePath: transcript.playbackPath ?? transcript.audioPath)
        let urls = [main] + (transcript.microphonePath.map { [URL(filePath: $0)] } ?? [])
        // Overlaying the tracks plays both sides of a meeting at once. Also drops the picture from videos.
        let composition = AVMutableComposition()
        for url in urls {
            let asset = AVURLAsset(url: url)
            guard let source = try? await asset.loadTracks(withMediaType: .audio).first,
                let range = try? await source.load(.timeRange),
                let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { continue }
            try? track.insertTimeRange(range, of: source, at: .zero)
        }
        guard composition.duration > .zero else { return }
        duration = composition.duration.seconds
        // Faster playback keeps voices at their normal pitch.
        let item = AVPlayerItem(asset: composition)
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        isAvailable = true
        guard observers.isEmpty else { return }
        observers = [
            player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
                MainActor.assumeIsolated { self?.time = time.seconds }
            },
            player.observe(\.timeControlStatus) { [weak self] player, _ in
                let isPlaying = player.timeControlStatus != .paused
                Task { @MainActor in self?.isPlaying = isPlaying }
            },
        ]
    }

    func toggle() {
        if isPlaying { return player.pause() }
        if time >= duration - 0.1 { seek(to: 0) }
        player.rate = rate
    }

    func seek(to seconds: Double) {
        time = min(max(0, seconds), duration)
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func close() {
        player.pause()
        if let observer = observers.first { player.removeTimeObserver(observer) }
        observers = []
        player.replaceCurrentItem(with: nil)
    }
}

struct PlayerBar: View {
    @Bindable var player: Player

    var body: some View {
        HStack(spacing: 12) {
            Button("Back 10 Seconds", systemImage: "gobackward.10") { player.seek(to: player.time - 10) }
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                .font(.title2)
                .keyboardShortcut("p", modifiers: .command)
                .help("Play or pause (⌘P)")
            Button("Forward 10 Seconds", systemImage: "goforward.10") { player.seek(to: player.time + 10) }
            Text(TranscriptExporter.clock(player.time)).monospacedDigit()
            Slider(value: Binding(get: { player.time }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 0.1))
                .accessibilityLabel("Position")
            Text(TranscriptExporter.clock(player.duration)).monospacedDigit().foregroundStyle(.secondary)
            Picker("Speed", selection: $player.rate) {
                ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { Text("\($0.formatted())×").tag($0) }
            }
            .fixedSize()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .labelsHidden()
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
