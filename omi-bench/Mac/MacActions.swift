import AVFoundation
import SwiftUI

enum MacNoteTarget: Identifiable {
    case new, comment(SavedGroup)

    var groupID: UUID? {
        if case let .comment(group) = self { return group.id }
        return nil
    }
    var id: String { groupID?.uuidString ?? "new" }
}

struct MacNote: Identifiable, Codable {
    let id: UUID
    let date: Date
    let groupID: UUID?
    let text: String
}

struct MacNoteEditor: View {
    @ObservedObject var worker: MacWorker
    let target: MacNoteTarget
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(target.groupID == nil ? "New note" : "Add comment").font(.title2.bold())
            Text("Saved on this Mac").foregroundStyle(MacTheme.muted)
            TextEditor(text: $text).focused($focused).font(.body)
                .padding(8).frame(height: 160).macPanel()
            if let error { Text(error).foregroundStyle(MacTheme.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    do {
                        try worker.saveNote(text: text, target: target)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24).frame(width: 460).onAppear { focused = true }
    }
}

extension MacWorker {
    private var notesURL: URL { store.root.appendingPathComponent("mac-notes.json") }
    private var analysesURL: URL { store.root.appendingPathComponent("mac-analyses.json") }

    func loadNotes() {
        do {
            if FileManager.default.fileExists(atPath: notesURL.path) {
                notes = try JSONDecoder().decode([MacNote].self, from: Data(contentsOf: notesURL))
            }
            if FileManager.default.fileExists(atPath: analysesURL.path) {
                analysisResults = try JSONDecoder().decode([UUID: Insights].self, from: Data(contentsOf: analysesURL))
            }
        } catch { issue = "Could not open local notes or analyses. " + error.localizedDescription }
    }

    func saveNote(text: String, target: MacNoteTarget) throws {
        let note = MacNote(id: UUID(), date: Date(), groupID: target.groupID,
                           text: text.trimmingCharacters(in: .whitespacesAndNewlines))
        let updated = [note] + notes
        try JSONEncoder().encode(updated).write(to: notesURL, options: .atomic)
        notes = updated
    }

    func reanalyze(_ group: SavedGroup) {
        guard analyzing == nil else { return }
        guard #available(macOS 26.0, *) else {
            issue = "Local analysis requires macOS 26 and Apple Intelligence."
            return
        }
        analyzing = group.id
        Task {
            defer { analyzing = nil }
            do {
                let result = try await LocalAnalysis.analyze(group.draft)
                try result.validate(duration: group.draft.duration)
                var updated = analysisResults
                updated[group.revision] = result
                try JSONEncoder().encode(updated).write(to: analysesURL, options: .atomic)
                analysisResults = updated
            } catch { issue = error.localizedDescription }
        }
    }

    func togglePlayback(_ ranges: [SourceRange]) {
        let stopping = playing == ranges
        stopPlayback()
        guard !stopping, !ranges.isEmpty else { return }
        let player = MacPlayback()
        playback = player
        playing = ranges
        let clips = library.recordings
        let store = self.store
        Task { [weak self, weak player] in
            do {
                let urls = try await Task.detached {
                    let folders = Dictionary(clips.map { ($0.id, $0.folder) }, uniquingKeysWith: { first, _ in first })
                    return try ranges.map { range in
                        guard let folder = folders[range.recordingID] else { throw StoreError.invalidAudio }
                        let url = folder.appendingPathComponent("audio.wav")
                        try store.remoteLibraryFile(url)
                        return (url, range)
                    }
                }.value
                guard let self, let player, playback === player else { return }
                try player.play(urls) { [weak self, weak player] in
                    guard let self, self.playback === player else { return }
                    self.stopPlayback()
                }
            } catch {
                guard let self, let player, playback === player else { return }
                stopPlayback()
                issue = "Playback unavailable. " + error.localizedDescription
            }
        }
    }

    func stopPlayback() {
        playback?.stop()
        playback = nil
        playing = []
    }
}

@MainActor
final class MacPlayback {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()

    func play(_ urls: [(URL, SourceRange)], finished: @escaping @MainActor () -> Void) throws {
        let files = try urls.map { (try AVAudioFile(forReading: $0.0), $0.1) }
        guard let format = files.first?.0.processingFormat else { throw StoreError.invalidAudio }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        for (index, (file, range)) in files.enumerated() {
            let rate = format.sampleRate
            guard file.processingFormat == format, range.start >= 0, range.end > range.start,
                  range.end * rate <= Double(file.length) + 0.5 else { throw StoreError.invalidAudio }
            let start = AVAudioFramePosition((range.start * rate).rounded())
            let count = AVAudioFramePosition((range.end * rate).rounded()) - start
            guard let frames = AVAudioFrameCount(exactly: count), frames > 0 else { throw StoreError.invalidAudio }
            let last = index == files.count - 1
            node.scheduleSegment(file, startingFrame: start, frameCount: frames, at: nil,
                                 completionCallbackType: .dataPlayedBack) { _ in
                if last { Task { @MainActor in finished() } }
            }
        }
        try engine.start()
        node.play()
    }

    func stop() {
        node.stop()
        engine.stop()
    }
}
