import AVFoundation
import Combine
import UIKit

@MainActor
final class PhoneRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    enum State { case idle, requesting, recording, saving }

    private struct InputUnavailable: LocalizedError {
        var errorDescription: String? { "The built-in microphone is not active. Hold again to retry." }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var issue: String?
    private(set) var groupID: UUID?
    private let store: RecordingStore
    private var recorder: AVAudioRecorder?
    private var target: SavedGroup?
    private var saveTask = UIBackgroundTaskIdentifier.invalid
    private var notifications = Set<AnyCancellable>()

    init(store: RecordingStore) {
        self.store = store
        super.init()
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.interrupt() }
            .store(in: &notifications)
        center.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.stop() }
            .store(in: &notifications)
        center.publisher(for: AVAudioSession.interruptionNotification)
            .filter { $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ==
                AVAudioSession.InterruptionType.began.rawValue }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.interrupt() }
            .store(in: &notifications)
        center.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.state == .recording, !self.usingPhoneMicrophone else { return }
                self.interrupt()
            }
            .store(in: &notifications)
    }

    func start(_ group: SavedGroup?) {
        guard state == .idle, UIApplication.shared.applicationState == .active else { return }
        issue = nil
        guard AVAudioApplication.shared.recordPermission == .granted else {
            requestPermission()
            return
        }
        groupID = group?.id
        do {
            try record(group)
        } catch {
            releaseSession()
            finish("Could not start the iPhone microphone. " + error.localizedDescription)
        }
    }

    private func requestPermission() {
        // The system prompt can cancel the press. Only a new hold may start
        // recording once access is granted.
        state = .requesting
        Task {
            let granted = await AVAudioApplication.requestRecordPermission()
            finish(granted ? nil : "Allow microphone access for Omi Bench in Settings to record on this iPhone.")
        }
    }

    private var usingPhoneMicrophone: Bool {
        let session = AVAudioSession.sharedInstance()
        let inputs = session.currentRoute.inputs
        return session.category == .record && inputs.count == 1 && inputs.first?.portType == .builtInMic
    }

    private func record(_ group: SavedGroup?) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)
        guard let microphone = session.availableInputs?.first(where: { $0.portType == .builtInMic }) else {
            throw InputUnavailable()
        }
        try session.setPreferredInput(microphone)
        // A preference can initiate a route change without selecting the input yet.
        guard usingPhoneMicrophone else { throw InputUnavailable() }
        let url = store.root.appendingPathComponent(".phone-\(UUID()).wav")
        let audio = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16
        ])
        audio.delegate = self
        guard audio.record() else { throw StoreError.invalidAudio }
        recorder = audio
        target = group
        state = .recording
    }

    func stop() {
        guard let audio = recorder else { return }
        let group = target
        // A release can arrive before the route-change notification. An empty
        // route after an interruption can still leave valid iPhone audio.
        let externalInput = AVAudioSession.sharedInstance().currentRoute.inputs.contains {
            $0.portType != .builtInMic
        }
        recorder = nil
        target = nil
        state = .saving
        audio.stop()
        releaseSession()
        let url = audio.url
        if externalInput {
            try? store.files.removeItem(at: url)
            finish("The input changed to an external microphone. This recording was discarded. Hold again to retry.")
            return
        }
        saveTask = UIApplication.shared.beginBackgroundTask(withName: "Save recording") { [weak self] in
            self?.endSaveTask()
        }
        Task {
            defer { endSaveTask() }
            do {
                try await Task.detached(priority: .userInitiated) { [store] in
                    if let group {
                        _ = try store.importComment(url, on: group)
                    } else {
                        _ = try store.importAudio(url, source: "Monologue")
                    }
                    try? store.files.removeItem(at: url)
                }.value
                finish(issue)
            } catch {
                finish("Could not save this recording. " + error.localizedDescription)
            }
        }
    }

    private func endSaveTask() {
        guard saveTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(saveTask)
        saveTask = .invalid
    }

    private func interrupt() {
        guard state == .recording else { return }
        issue = "Recording stopped because the microphone was interrupted."
        stop()
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        Task { @MainActor in
            guard self.recorder?.url == url else { return }
            interrupt()
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let url = recorder.url
        Task { @MainActor in
            guard self.recorder?.url == url else { return }
            issue = "Recording stopped early. " + (error?.localizedDescription ?? "Audio encoding failed.")
            stop()
        }
    }

    private func releaseSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func finish(_ message: String?) {
        issue = message
        groupID = nil
        state = .idle
    }
}
