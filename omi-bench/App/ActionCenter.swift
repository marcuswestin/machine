import SwiftUI
import UserNotifications

@MainActor
final class ActionCenter: ObservableObject {
    let store: RecordingStore
    private weak var processing: Processing?
    @Published private(set) var history: [VoiceAction] = []
    @Published var issue: String?
    @Published var homeHost = UserDefaults.standard.string(forKey: "MacLink.homeHost") ?? ""
    @Published private(set) var homeSecret = UserDefaults.standard.string(forKey: "MacLink.homeSecret")
    @Published var pairing = false
    @Published var choices: [SpotifyTrack] = []
    @Published var choosing: UUID?
    let spotify = SpotifySearch()
    let location = HomeLocation()
    private var active = Set<UUID>()
    private var assertions = [UUID: UIBackgroundTaskIdentifier]()
    private var failures = [UUID: String]()
    var busy: Bool { !active.isEmpty }

    init(store: RecordingStore) {
        self.store = store
        do { history = try store.loadActions() }
        catch { issue = error.localizedDescription }
        for action in history where [.listening, .recognizing, .dispatching].contains(action.status) {
            fail(action.id, "The app stopped before the request could be confirmed.")
        }
    }

    func connect(_ processing: Processing) {
        self.processing = processing
        let bridge = processing.pendant.bridge
        bridge.onActionStart = { [weak self] tap in self?.start(tap) }
        bridge.onActionCancel = { [weak self] id in self?.cancel(id) }
        bridge.onActionEnd = { [weak self] id, result in self?.receive(id, result) }
        bridge.onActionNotification = { [weak self] id in self?.openLink(id) }
    }

    private func save(_ action: VoiceAction) {
        do { try store.saveAction(action) }
        catch { issue = error.localizedDescription }
        if let i = history.firstIndex(where: { $0.id == action.id }) { history[i] = action }
        else { history.insert(action, at: 0) }
    }

    private func update(_ id: UUID, _ change: (inout VoiceAction) -> Void) {
        guard var action = history.first(where: { $0.id == id }) else { return }
        change(&action)
        save(action)
    }

    private func start(_ marker: PendantBookmark) {
        let action = VoiceAction(marker: marker.atStage(1))
        active.insert(action.id)
        save(action)
        processing?.bench.cancel()
        assertions[action.id] = UIApplication.shared.beginBackgroundTask(withName: "Pendant action") { [weak self] in
            self?.fail(action.id, "iOS ended background processing before the action finished.")
        }
    }

    private func finish(_ id: UUID) {
        active.remove(id)
        if let assertion = assertions.removeValue(forKey: id), assertion != .invalid {
            UIApplication.shared.endBackgroundTask(assertion)
        }
        processing?.actionFinished()
    }

    private func cancel(_ id: UUID) {
        guard active.contains(id) else { return }
        update(id) { $0.status = .cancelled; $0.finished = Date() }
        finish(id)
    }

    private func fail(_ id: UUID, _ reason: String) {
        guard let action = history.first(where: { $0.id == id }), action.status != .failed else { return }
        update(id) { $0.status = .failed; $0.detail = reason; $0.finished = Date() }
        finish(id)
        notify(id, title: "Action failed", body: reason)
    }

    private func notify(_ id: UUID, title: String, body: String) {
        let message = UNMutableNotificationContent()
        message.title = title
        message.body = body
        message.sound = .default
        message.userInfo = ["actionID": id.uuidString]
        let request = UNNotificationRequest(identifier: "action." + id.uuidString, content: message, trigger: nil)
        Task {
            do { try await UNUserNotificationCenter.current().add(request) }
            catch { issue = "Check notification permissions in Settings." }
        }
    }

    private func receive(_ id: UUID, _ result: Result<ActionCapture, Error>) {
        guard active.contains(id) else { return }
        switch result {
        case .failure(let error): fail(id, error.localizedDescription)
        case .success(let capture):
            update(id) {
                $0.status = .recognizing
                $0.ringStart = capture.first
                $0.ringEnd = capture.next
                $0.tapOffset = capture.anchor
            }
            Task {
                do {
                    let url = store.actionAudio(id)
                    try await Task.detached(priority: .userInitiated) { try capture.render(to: url) }.value
                    let recording = Recording(id: id, created: capture.marker.date, source: "Action", duration: capture.duration)
                    let words = try await recognize(recording, audio: url)
                    guard active.contains(id) else { return }
                    guard let text = VoiceAction.request(in: words, at: capture.anchor) else {
                        fail(id, "No clear command was recognized near the tap.")
                        return
                    }
                    await dispatch(id, speech: text)
                } catch { fail(id, error.localizedDescription) }
            }
        }
    }

    private func recognize(_ recording: Recording, audio: URL) async throws -> [Segment] {
        let local = Task.detached(priority: .userInitiated) { try await ParakeetEngine().commandWords(audio) }
        let nearby = processing?.nearbyMac
        let home = homeMac
        let remote = Task {
            if let nearby, let result = try? await nearby.transcribe(recording, audio: audio, urgent: true) {
                return result.segments
            }
            guard let home else { throw MacLinkError.unavailable }
            return try await home.transcribe(recording, audio: audio, urgent: true).segments
        }
        defer { local.cancel(); remote.cancel() }
        return try await withThrowingTaskGroup(of: [Segment].self) { group in
            group.addTask { try await local.value }
            group.addTask { try await remote.value }
            do { return try await group.next() ?? [] }
            catch { return try await group.next() ?? [] }
        }
    }

    func submit(_ speech: String) {
        let action = VoiceAction()
        save(action)
        active.insert(action.id)
        Task { await dispatch(action.id, speech: speech) }
    }

    private func dispatch(_ id: UUID, speech: String) async {
        guard let command = VoiceCommand.interpret(speech) else {
            fail(id, "This request does not match a defined action.")
            return
        }
        update(id) { $0.transcript = speech; $0.command = command; $0.recognized = Date(); $0.status = .dispatching }
        do {
            switch command {
            case .openApp(let name, let target):
                try await run(id, operation: .openApp(name), target: target)
            case .askDot(let request):
                try await run(id, operation: .askDot(request), target: .automatic)
            case .orderFood(let service, let restaurant, let items):
                let order = [items, restaurant.map { "from " + $0 }, service.map { "on " + $0.rawValue }]
                    .compactMap { $0 }.joined(separator: " ")
                try await run(id, operation: .prepareOrder(order), target: .automatic)
            case .spotify(let title, let artist, let target):
                let tracks = try await spotify.find(title: title, artist: artist)
                guard !tracks.isEmpty else { fail(id, "Spotify couldn’t find a matching song."); return }
                if tracks.count > 1 {
                    choices = tracks
                    choosing = id
                    update(id) { $0.status = .needsInput; $0.detail = "Choose a Spotify track." }
                    finish(id)
                    notify(id, title: "Choose a track", body: "Several Spotify songs match this request.")
                } else { try await play(id, track: tracks[0], target: target) }
            }
        } catch { fail(id, error.localizedDescription) }
    }

    func choose(_ track: SpotifyTrack) {
        guard let id = choosing, let action = history.first(where: { $0.id == id }),
              case .spotify(_, _, let target) = action.command else { return }
        choosing = nil
        choices = []
        active.insert(id)
        Task {
            do { try await play(id, track: track, target: target) }
            catch { fail(id, error.localizedDescription) }
        }
    }

    private func play(_ id: UUID, track: SpotifyTrack, target: ActionTarget) async throws {
        let link = URL(string: "spotify:track:" + track.id)!
        update(id) { $0.link = link }
        let atHome = target == .automatic ? await location.atHome() : false
        let useHome = atHome ? await ready(homeMac) : false
        if target == .home || useHome {
            try await run(id, operation: .playTrack(track.id), target: .home)
            return
        }
        if target == .nearby {
            try await run(id, operation: .playTrack(track.id), target: .nearby)
            return
        }
        update(id) { $0.target = "iPhone"; $0.dispatched = Date() }
        if UIApplication.shared.applicationState != .active {
            fail(id, "Unlock your iPhone and tap to open the song in Spotify.")
        } else if await UIApplication.shared.open(link) {
            update(id) { $0.status = .handedOff; $0.detail = "Opened in Spotify"; $0.finished = Date() }
            finish(id)
        } else if target == .automatic {
            try await run(id, operation: .playTrack(track.id), target: .nearby)
        } else { fail(id, "Spotify could not open on the iPhone.") }
    }

    private func openLink(_ id: UUID) {
        guard let action = history.first(where: { $0.id == id }), let link = action.link,
              action.target == "iPhone" else { return }
        Task {
            if await UIApplication.shared.open(link) {
                update(id) { $0.status = .handedOff; $0.detail = "Opened in Spotify"; $0.finished = Date() }
            }
        }
    }

    var homeMac: MacLinkClient? {
        guard let homeSecret, !homeHost.isEmpty else { return nil }
        return try? MacLinkClient(secret: homeSecret, host: homeHost)
    }

    func connectHome(_ code: String) async {
        pairing = true
        defer { pairing = false }
        do {
            let host = homeHost.trimmingCharacters(in: .whitespacesAndNewlines)
            let secret = try await MacLinkClient.enroll(code: code, host: host)
            homeHost = host
            homeSecret = secret
            UserDefaults.standard.set(secret, forKey: "MacLink.homeSecret")
            UserDefaults.standard.set(host, forKey: "MacLink.homeHost")
            issue = nil
        } catch { issue = "Could not pair with the home Mac. Check the address, tunnel and pairing code." }
    }

    func forgetHome() {
        let client = homeMac
        homeSecret = nil
        UserDefaults.standard.removeObject(forKey: "MacLink.homeSecret")
        Task { try? await client?.pair(disconnect: true) }
    }

    private func ready(_ client: MacLinkClient?) async -> Bool {
        guard let client else { return false }
        return (try? await client.workerStatus()) != nil
    }

    private func run(_ id: UUID, operation: MacCommand.Operation, target: ActionTarget) async throws {
        guard let action = history.first(where: { $0.id == id }), !action.expired, active.contains(id) else {
            fail(id, "The request expired.")
            return
        }
        let nearby = processing?.nearbyMac
        let home = homeMac
        let selected: ActionTarget
        if target == .automatic {
            selected = await ready(nearby) ? .nearby : .home
        } else { selected = target }
        let client = selected == .home ? home : selected == .nearby ? nearby : nil
        guard let client else { fail(id, "\(selected.rawValue) is unavailable for this action."); return }
        update(id) { $0.target = selected.rawValue; $0.dispatched = Date() }
        let result = try await client.execute(MacCommand(id: id, given: action.given, operation: operation))
        switch result.status {
        case .failed, .unconfirmed: fail(id, result.detail)
        case .accepted, .completed:
            update(id) {
                $0.status = result.status == .completed ? .completed : .handedOff
                $0.detail = result.detail
                $0.finished = Date()
            }
            finish(id)
        }
    }
}
