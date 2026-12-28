import AVFoundation
import Combine
import SwiftUI

// Schedule just the requested frames. A timer around AVAudioPlayer can spill
// into the next group when the main thread is busy or the app goes inactive.
@MainActor
final class RangePlayback: ObservableObject {
    @Published private(set) var active: [SourceRange] = []
    @Published private(set) var activeURL: URL?
    @Published private(set) var issue: String?
    var playing: Bool { activeURL != nil || !active.isEmpty }
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var token = UUID()
    private var notifications = Set<AnyCancellable>()

    init() {
        engine.attach(node)
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.interruptionNotification)
            .filter { $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ==
                AVAudioSession.InterruptionType.began.rawValue }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.stop() }
            .store(in: &notifications)
        center.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.stop() }
            .store(in: &notifications)
    }

    func stop() {
        token = UUID()
        node.stop()
        engine.stop()
        if !active.isEmpty { active = [] }
        if activeURL != nil { activeURL = nil }
    }

    func retain(in ranges: [SourceRange]) {
        if active.contains(where: { part in
            !ranges.contains { range in
                range.recordingID == part.recordingID && range.runID == part.runID &&
                    range.start <= part.start && part.end <= range.end
            }
        }) { stop() }
    }

    private struct Excerpt {
        let url: URL
        let start: TimeInterval
        let end: TimeInterval?
    }

    func toggle(url: URL, from start: TimeInterval = 0, duration: TimeInterval? = nil) {
        if activeURL == url { stop(); return }
        let excerpt = Excerpt(url: url, start: start, end: duration.map { start + $0 })
        if startPlayback([excerpt]) { activeURL = url }
    }

    func play(_ ranges: [SourceRange], store: RecordingStore, items: [Conversation]) {
        let recordings = Dictionary(grouping: items, by: \.id)
        let excerpts = ranges.compactMap { range -> Excerpt? in
            guard let recording = recordings[range.recordingID]?.first?.clip else { return nil }
            return Excerpt(url: store.wav(recording), start: range.start, end: range.end)
        }
        guard excerpts.count == ranges.count else {
            stop()
            issue = StoreError.invalidAudio.localizedDescription
            return
        }
        if startPlayback(excerpts) { active = ranges }
    }

    private func startPlayback(_ excerpts: [Excerpt]) -> Bool {
        stop()
        issue = nil
        guard !excerpts.isEmpty else { return false }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            for (index, excerpt) in excerpts.enumerated() {
                let file = try AVAudioFile(forReading: excerpt.url)
                let rate = file.processingFormat.sampleRate
                let start = AVAudioFramePosition((excerpt.start * rate).rounded())
                let end = min(file.length, excerpt.end.map { AVAudioFramePosition(($0 * rate).rounded()) } ?? file.length)
                guard let count = AVAudioFrameCount(exactly: end - start), count > 0 else {
                    throw StoreError.invalidAudio
                }
                if index == 0 {
                    engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
                    #if DEBUG && targetEnvironment(simulator)
                    // Exercise real scheduling and completion without audible QA speech.
                    if GroupFixture.enabled { engine.mainMixerNode.outputVolume = 0 }
                    #endif
                }
                let last = index == excerpts.count - 1
                node.scheduleSegment(file, startingFrame: start, frameCount: count, at: nil,
                                     completionCallbackType: .dataPlayedBack) { [weak self, token] _ in
                    guard last else { return }
                    Task { @MainActor in
                        if self?.token == token { self?.stop() }
                    }
                }
            }
            try engine.start()
            node.play()
            return true
        } catch {
            stop()
            issue = error.localizedDescription
            return false
        }
    }

    func toggle(_ range: SourceRange, store: RecordingStore, items: [Conversation]) {
        toggle([range], store: store, items: items)
    }

    func toggle(_ ranges: [SourceRange], store: RecordingStore, items: [Conversation]) {
        if active == ranges { stop() }
        else { play(ranges, store: store, items: items) }
    }
}
