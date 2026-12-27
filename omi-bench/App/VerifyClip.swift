#if DEBUG
import Foundation

/// Reopen only the selected disposable clip. The diagnostic contains no audio or text.
@MainActor
func verifyClip(_ id: UUID, store: RecordingStore, bench: Bench) async throws {
    let report = URL.documentsDirectory.appendingPathComponent("clip-check.json")
    var facts = [String: String]()
    func write(_ state: String) throws {
        facts["state"] = state
        try JSONEncoder().encode(facts).write(to: report, options: .atomic)
    }
    do {
        try write("checking local files")
        let clip = try await Task.detached {
            guard let clip = try store.recordings().first(where: { $0.id == id }),
                  clip.source == "Omi pendant" else { throw StoreError.invalidAudio }
            let spool = try Spool(URL.applicationSupportDirectory.appendingPathComponent("Pendant"))
            let raw = store.directory(id).appendingPathComponent("raw")
            guard FileManager.default.contentsEqual(atPath: spool.raw(id).path, andPath: raw.path),
                  let rendered = try spool.render(id),
                  FileManager.default.contentsEqual(atPath: rendered.path,
                      andPath: store.directory(id).appendingPathComponent("original.wav").path) else {
                throw StoreError.conflict
            }
            return clip
        }.value
        facts["duration"] = String(clip.duration)
        facts["folder"] = try store.relativePath(clip)
        try write("verified local raw packets and decoded audio")
        await bench.refresh()
        bench.selected = Set(bench.engines.filter { bench.statuses[$0.name] == "Installed" }.map(\.name))
        defer { bench.selected.removeAll() }
        guard !bench.selected.isEmpty else { throw StoreError.invalidResult }
        let prior = Set(try store.results(clip).map(\.id))
        bench.start(clip, store: store)
        while let job = bench.work {
            try write(job)
            try await Task.sleep(for: .milliseconds(500))
        }
        let runs = try store.results(clip).filter { !prior.contains($0.id) }
        for run in runs {
            facts[run.engine] = run.failure == nil
                ? "\(run.segments.count) segments, \(run.speakerCount) speakers, \(run.lastEnd)s end, \(run.elapsed)s elapsed"
                : "failed"
        }
        guard runs.count == bench.selected.count, runs.allSatisfy({ $0.failure == nil }) else {
            throw StoreError.invalidResult
        }
        try write("verified local audio and transcripts")
    } catch {
        try write("incomplete: " + error.localizedDescription)
        throw error
    }
}
#endif
