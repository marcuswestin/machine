import Foundation

enum WorkQueue {
    static func eligible(_ item: Conversation, since: Double, through: Double,
                         excluding: Set<UUID>, retry: Set<UUID>) -> Bool {
        guard !excluding.contains(item.id), !item.clip.source.hasPrefix("Synthetic · ") else { return false }
        if retry.contains(item.id) { return item.run == nil }
        guard item.runs.isEmpty else { return false }
        let created = item.clip.created.timeIntervalSince1970
        return item.isComment || item.isPhoneMonologue || (since > 0 && item.clip.source == "Omi pendant" && created >= since)
            || (through > 0 && created <= through)
    }

    // Eligibility follows opt-in and backfill dates. Selection uses capture
    // time, which falls back to the saved date for undated recordings.
    static func next(_ items: [Conversation], since: Double, through: Double,
                     excluding: Set<UUID>, retry: Set<UUID> = []) -> Conversation? {
        items.lazy.filter {
            eligible($0, since: since, through: through, excluding: excluding, retry: retry)
        }.max { a, b in
            if a.date != b.date { return a.date < b.date }
            if a.clip.created != b.clip.created { return a.clip.created < b.clip.created }
            return a.id.uuidString < b.id.uuidString
        }
    }
}
