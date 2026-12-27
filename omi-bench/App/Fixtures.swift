#if DEBUG
import UIKit

/// Only invoked with a development launch argument. Never enumerate the user's library.
@MainActor
func importFixtures(_ store: RecordingStore, bench: Bench) async throws {
    let log = URL.documentsDirectory.appendingPathComponent("model-status.txt")
    func report(_ message: String) throws {
        try message.write(to: log, atomically: true, encoding: .utf8)
    }
    var clips = [Recording]()
    do {
        for (index, name) in ["solo", "mixed", "overlap"].enumerated() {
            let file = URL.documentsDirectory.appendingPathComponent(name + ".wav")
            let id = UUID(uuidString: "11111111-1111-4111-8111-11111111111\(index)")!
            let clip = try await Task.detached {
                try store.importAudio(file, source: "Synthetic · " + name, id: id)
            }.value
            clips.append(clip)
        }
        guard CommandLine.arguments.contains("--test-local-model") else { return }
        var engines: [any LocalEngine] = [ParakeetEngine()]
        if CommandLine.arguments.contains("--compare-apple") { engines.append(AppleEngine(locale: "en-US")) }
        func waitForJob() async throws {
            while let work = bench.work {
                try report(work)
                try await Task.sleep(for: .milliseconds(500))
            }
            if let issue = bench.issue { throw NSError(domain: "Trial", code: 1, userInfo: [NSLocalizedDescriptionKey: issue]) }
            try Task.checkCancellation()
        }
        await bench.refresh()
        for engine in engines {
            if await engine.status() != "Installed" {
                bench.install(engine)
                try await waitForJob()
            }
        }
        await bench.refresh()
        bench.selected = Set(engines.map(\.name))
        var runs = [Transcript]()
        let trials = clips.map { ($0, 0) } + (engines.count > 1 ? [(clips[1], 2)] : [])
        for (clip, voices) in trials {
            let old = Set(try store.results(clip).map(\.id))
            bench.start(clip, store: store, voices: voices)
            try await waitForJob()
            let added = try store.results(clip).filter { !old.contains($0.id) }
            guard added.count == engines.count else { throw CancellationError() }
            runs += added
            try JSONEncoder().encode(runs).write(to: URL.documentsDirectory.appendingPathComponent("trial.json"), options: .atomic)
        }
        var inventory = [String: String]()
        for locale in ["en-US", "sv-SE", "lv-LV"] {
            inventory[locale] = await AppleEngine(locale: locale).status()
        }
        try JSONEncoder().encode(inventory).write(to: URL.documentsDirectory.appendingPathComponent("languages.json"), options: .atomic)
        bench.selected.removeAll()
        if let failure = runs.compactMap(\.failure).first { try report("Failed: " + failure) }
        else { try report("Complete") }
    } catch {
        try report("Failed: " + error.localizedDescription)
        throw error
    }
}
#endif
