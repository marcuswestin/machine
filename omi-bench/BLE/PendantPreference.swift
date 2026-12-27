import Foundation

struct PendantPreference {
    let defaults: UserDefaults
    private let key = "rememberedPendant"
    private let pausedKey = "pendantPaused"

    var id: UUID? { defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) }
    var automatic: UUID? { defaults.bool(forKey: pausedKey) ? nil : id }

    func remember(_ id: UUID) {
        defaults.set(id.uuidString, forKey: key)
        defaults.set(false, forKey: pausedKey)
    }

    func pause() { defaults.set(true, forKey: pausedKey) }

    func forget() {
        // The empty value distinguishes an explicit forget from a pre-upgrade install.
        defaults.set("", forKey: key)
        pause()
    }

    func migrate(_ spool: Spool) throws {
        guard defaults.object(forKey: key) == nil else { return }
        var candidates = Set<UUID>()
        for session in try spool.sessions() {
            if let first = try spool.chunks(session).first {
                let (receipt, _) = try spool.verified(first)
                candidates.insert(receipt.device)
            }
        }
        if candidates.count == 1, let only = candidates.first { remember(only) }
    }
}
