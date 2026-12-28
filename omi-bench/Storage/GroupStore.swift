import CryptoKit
import Foundation

struct SavedGroup: Identifiable, Sendable {
    let id: UUID
    let revision: UUID
    let draft: GroupDraft
    let insights: Insights?
}

struct GroupStore: Sendable {
    private let store: RecordingStore
    private let root: URL
    private var active: URL { root.appendingPathComponent("active.json") }
    private static let lock = NSLock()

    init(_ store: RecordingStore) {
        self.store = store
        root = store.root.appendingPathComponent(".groups", isDirectory: true)
    }

    private struct Revision: Codable {
        let id: UUID
        let revision: UUID
        let draft: GroupDraft
    }

    // The complete draft identifies a revision. A replay can reuse it even
    // after a split, a merge or interruption before publishing the active list.
    private func key(_ draft: GroupDraft) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return SHA256.hash(data: try encoder.encode(draft)).map { String(format: "%02x", $0) }.joined()
    }

    private func read(_ key: String) throws -> Revision {
        let url = root.appendingPathComponent(key + ".json")
        let revision = try JSONDecoder().decode(Revision.self, from: Data(contentsOf: url))
        guard try self.key(revision.draft) + "-" + revision.id.uuidString == key else {
            throw StoreError.conflict
        }
        return revision
    }

    private func activeKeys() throws -> [String] {
        do {
            return try JSONDecoder().decode([String].self, from: Data(contentsOf: active))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func activeGroups() throws -> [SavedGroup] {
        try Self.lock.withLock { try activeKeys().map { try load(read($0)) } }
    }

    // Resolve the immutable files for this revision, even if a later replay
    // has already replaced it in the active list.
    func publicationFiles(for group: SavedGroup) throws -> (revision: URL, insights: URL?) {
        try Self.lock.withLock {
            let name = try key(group.draft) + "-" + group.id.uuidString
            let saved = try load(read(name))
            guard saved.id == group.id, saved.revision == group.revision, saved.draft == group.draft,
                  group.insights == nil || saved.insights == group.insights else { throw StoreError.conflict }
            try saved.draft.validate()
            return (root.appendingPathComponent(name + ".json"),
                    saved.insights == nil ? nil : insightsURL(saved.revision))
        }
    }

    private func insightsURL(_ revision: UUID) -> URL {
        root.appendingPathComponent("\(revision).insights.json")
    }

    private func load(_ record: Revision) throws -> SavedGroup {
        let url = insightsURL(record.revision)
        var insights: Insights?
        do {
            let saved = try JSONDecoder().decode(Insights.self, from: Data(contentsOf: url))
            try saved.validate(duration: record.draft.duration)
            insights = saved
        } catch CocoaError.fileReadNoSuchFile {
            insights = nil
        }
        return SavedGroup(id: record.id, revision: record.revision, draft: record.draft, insights: insights)
    }

    func reconcile(_ drafts: [GroupDraft]) throws -> [SavedGroup] {
        try Self.lock.withLock {
            try store.files.createDirectory(at: root, withIntermediateDirectories: true)
            let previous = try activeKeys()
            let old = try previous.map(read)
            let activeByKey = Dictionary(grouping: zip(previous, old)) { String($0.0.prefix(64)) }
            let files = try store.children(root).map { $0.deletingPathExtension().lastPathComponent }
            let archive = Dictionary(grouping: files.sorted()) { String($0.prefix(64)) }
            var pending = [(key: String, draft: GroupDraft)]()
            var seen = Set<String>()
            var existing = [String: Revision]()
            var claimed = Set<UUID>()
            for draft in drafts {
                try draft.validate()
                let key = try key(draft)
                guard seen.insert(key).inserted else { continue }
                pending.append((key, draft))
                let candidates = archive[key] ?? []
                let saved = try activeByKey[key]?.first?.1 ?? candidates.map(read).first {
                    !claimed.contains($0.id)
                }
                guard let saved, claimed.insert(saved.id).inserted else { continue }
                guard saved.draft == draft else { throw StoreError.conflict }
                existing[key] = saved
            }
            let ranges = Dictionary(grouping: pending.flatMap { $0.draft.ranges }, by: \.recordingID)
            for sources in ranges.values {
                let ordered = sources.sorted { $0.start < $1.start }
                guard zip(ordered, ordered.dropFirst()).allSatisfy({ $0.end <= $1.start }) else {
                    throw StoreError.invalidResult
                }
            }
            try validateSources(pending.filter { existing[$0.key] == nil }.map(\.draft))
            var groups = [SavedGroup]()
            var keys = [String]()
            for (key, draft) in pending {
                if let saved = existing[key] {
                    groups.append(try load(saved))
                    keys.append(key + "-" + saved.id.uuidString)
                    continue
                }
                // A changed run can cover the same source audio. Preserve the
                // ID of the first overlapping group still available to claim.
                let match = old.first { !claimed.contains($0.id) && $0.draft.overlaps(draft) }
                let revision = Revision(id: match?.id ?? UUID(), revision: UUID(), draft: draft)
                claimed.insert(revision.id)
                let name = key + "-" + revision.id.uuidString
                try write(revision, to: root.appendingPathComponent(name + ".json"))
                keys.append(name)
                groups.append(try load(revision))
            }
            if previous != keys {
                try JSONEncoder().encode(keys).write(to: active, options: .atomic)
                try store.flushDirectory(root)
            }
            return groups
        }
    }

    private func validateSources(_ drafts: [GroupDraft]) throws {
        guard !drafts.isEmpty else { return }
        let recordings = Dictionary(grouping: try store.recordings(), by: \.id)
        for (id, ranges) in Dictionary(grouping: drafts.flatMap(\.ranges), by: \.recordingID) {
            guard let clip = recordings[id]?.first, ranges.allSatisfy({ $0.end <= clip.duration }) else {
                throw StoreError.invalidResult
            }
            let runs = Set(try store.results(clip).filter { $0.failure == nil }.map(\.id))
            guard ranges.compactMap(\.runID).allSatisfy(runs.contains) else { throw StoreError.invalidResult }
        }
    }

    func save(_ insights: Insights, for group: SavedGroup) throws {
        try Self.lock.withLock {
            let record = try read(key(group.draft) + "-" + group.id.uuidString)
            guard record.id == group.id, record.revision == group.revision, record.draft == group.draft else {
                throw StoreError.conflict
            }
            try insights.validate(duration: record.draft.duration)
            if let saved = try load(record).insights {
                guard saved == insights else { throw StoreError.conflict }
                return
            }
            try write(insights, to: insightsURL(record.revision))
        }
    }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        let stage = root.appendingPathComponent(".\(UUID()).partial")
        try JSONEncoder().encode(value).write(to: stage)
        try store.commit(stage, as: url)
    }
}

extension GroupDraft {
    var duration: Double { ranges.reduce(0) { $0 + ($1.end - $1.start) } }

    fileprivate func validate() throws {
        guard !ranges.isEmpty, duration.isFinite, ranges.allSatisfy({
            $0.start >= 0 && $0.start < $0.end
        }), segments.allSatisfy({ line in
            let part = line.source
            return part.start < part.end && ranges.contains {
                $0.recordingID == part.recordingID && $0.runID == part.runID &&
                    $0.start <= part.start && part.end <= $0.end
            }
        }) else { throw StoreError.invalidResult }
    }

    fileprivate func overlaps(_ other: GroupDraft) -> Bool {
        ranges.contains { range in
            other.ranges.contains {
                $0.recordingID == range.recordingID && $0.start < range.end && range.start < $0.end
            }
        }
    }
}
