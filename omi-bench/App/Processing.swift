import BackgroundTasks
import Combine
import SwiftUI

@MainActor
final class Processing: ObservableObject {
    @Published private(set) var archive = Archive()
    @Published private(set) var libraryLoaded = false
    @Published private(set) var bookmarks: [PendantBookmark] = []
    @Published var visibleGroupID: UUID?

    var visibleGroup: SavedGroup? {
        guard let visibleGroupID else { return nil }
        return archive.groups.first { $0.id == visibleGroupID }
    }
    private let speakers = JointSpeakers()
    private var checks: [CaptureCheck] = []
    private var deadline: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private(set) var snapshot = 0
    private var forceReview = true
    private var reviewKey: [TimelineSpan] = []
    private var pendingIDs = Set<UUID>()
    private var changes: AnyCancellable?
    private var reloadAll = true
    private var savedCurrent: CurrentSnapshot?
    private var groupCopies = [UUID: Bool]()
    private var publishedGroups: [UUID]?
    private var copyTask: Task<Void, Never>?
    private var rebuildRequested = false
    static let identifier = "local.omibench.process"
    static let refreshIdentifier = "local.omibench.refresh"
    @Published private(set) var backgroundIssue: String?
    @Published private var catchUpID: String?
    var catchingUp: Bool { catchUpID != nil }
    @Published private(set) var lastBackgroundSync: Date?
    @Published private(set) var lastBackgroundImport = UserDefaults.standard.object(forKey: "lastBackgroundImport") as? Date
    let store: RecordingStore
    private let syncLog: SyncLog
    let pendant: PendantConnection
    let phoneRecorder: PhoneRecorder
    let bench = Bench()
    let actions: ActionCenter
    private var attempted = Set<UUID>()
    private var retries = Set<UUID>()
    private var lastBackfill = 0.0
    private var processor: Task<Void, Never>?
    private var reviewFirst = false
    private var preferSummary = true
    private var summaryRetries: [UUID] = []
    @Published private(set) var summaryStates: [UUID: SummaryState] = [:]

    enum SummaryState: Equatable {
        case queued, running, failed(String)
    }
    private var refreshPending = false
    private var foreground = false
    @Published private(set) var macStatus = "Checking connection"
    @Published private(set) var macWorker: MacWorkerStatus?
    @Published private(set) var macTotalProcessed = UserDefaults.standard.integer(forKey: "MacLink.totalProcessed")
    @Published private(set) var macReachable: Bool?
    @Published private(set) var cloudRunsImported = UserDefaults.standard.integer(forKey: "MacLink.cloudRuns")
    @Published private(set) var lastMacJob = UserDefaults.standard.object(forKey: "MacLink.lastJob") as? Date
    @Published private(set) var macJobsCompleted = UserDefaults.standard.integer(forKey: "MacLink.directRuns")
    private var cloudIntake: Task<Void, Never>?
    private var cloudOffset = 0
    private var macCode = UserDefaults.standard.string(forKey: "MacLink.secret")
    @Published private(set) var pairing = false
    @Published private(set) var pairingIssue: String?
    private var nextMacAttempt = Date.distantPast
    var paired: Bool { macCode != nil }

    func clearPairingIssue() {
        pairingIssue = nil
    }

    func checkMac() async {
        guard let code = macCode, let client = try? MacLinkClient(secret: code) else { return }
        let status = try? await client.workerStatus(pendant: pendant.bridge.macPendantStatus)
        guard !Task.isCancelled, macCode == code else { return }
        macReachable = status != nil
        macWorker = status
        if let status {
            macStatus = "Connected over Wi-Fi"
            macTotalProcessed = status.processed
            UserDefaults.standard.set(status.processed, forKey: "MacLink.totalProcessed")
            nextMacAttempt = .distantPast
        } else {
            macStatus = "Mac unavailable"
        }
    }

    func pairMac(_ code: String?) {
        guard !pairing else { return }
        pairingIssue = nil
        if let code {
            pairing = true
            Task {
                defer { pairing = false }
                do {
                    let secret = try await MacLinkClient.enroll(code: code)
                    macCode = secret
                    UserDefaults.standard.set(secret, forKey: "MacLink.secret")
                    nextMacAttempt = .distantPast
                    macStatus = "Paired over Wi-Fi"
                    macReachable = true
                    requestRefresh()
                } catch {
                    pairingIssue = "Couldn’t reach this Mac. Check the code, Wi-Fi and Local Network access, then try again."
                }
            }
            return
        }
        if bench.work == "Transcribing on Mac" { bench.cancel() }
        if let macCode {
            Task { try? await MacLinkClient(secret: macCode).pair(disconnect: true) }
        }
        macCode = nil
        macReachable = nil
        macWorker = nil
        UserDefaults.standard.removeObject(forKey: "MacLink.secret")
        nextMacAttempt = .distantPast
        macStatus = "Pairing required"
        requestRefresh()
    }
    private var backgroundTask: BGTask?
    private var backgroundWork: Task<Void, Never>?
    private var allowed: Bool { foreground || backgroundTask is BGProcessingTask }
    private var finishingImport: Task<Void, Never>?
    private var importID: UUID?
    private var importAssertion = UIBackgroundTaskIdentifier.invalid
    private var needsSync: Bool {
        pendant.bridge.automatic || (store.selectedFolderName != nil && (!libraryLoaded || !archive.items.isEmpty))
    }
    private var needsAnalysis: Bool {
        since > 0 || backfill > 0 || !queuedIDs.isEmpty ||
            archive.groups.contains { $0.insights == nil && !$0.draft.segments.isEmpty }
    }

    private var needsProcessing: Bool {
        needsAnalysis || pendant.bridge.automatic
    }

    init(_ store: RecordingStore) {
        self.store = store
        syncLog = SyncLog(root: store.root)
        syncLog.record(.launch, background: UIApplication.shared.applicationState == .background)
        phoneRecorder = PhoneRecorder(store: store)
        pendant = PendantConnection(store: store)
        actions = ActionCenter(store: store)
        actions.connect(self)
        do { bookmarks = try store.loadBookmarks() }
        catch { bench.issue = "Could not load bookmarks. " + error.localizedDescription }
        #if DEBUG
        // Explicit test runs only. Audio and transcripts live outside this sidecar.
        if CommandLine.arguments.contains("--clear-test-bookmarks") {
            _ = updateBookmarks([])
        }
        #endif
        pendant.bridge.onBookmark = { [weak self] bookmark in
            guard let self else { return false }
            return self.updateBookmarks(self.bookmarks + [bookmark])
        }
        checks = (try? JSONDecoder().decode([CaptureCheck].self, from: Data(contentsOf: checksURL))) ?? []
        pendant.bridge.onCaptureCheck = { [weak self] check in self?.record(check) }
        pendant.bridge.onImportComplete = { [weak self] in self?.finishImport() }
        pendant.bridge.onBackgroundConnection = { [weak self] in self?.finishImport(reconnected: true) }
        changes = NotificationCenter.default.publisher(for: RecordingStore.changed)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                guard let self, let id = event.object as? UUID else { return }
                if !self.foreground, let recording = try? self.store.readRecording(id),
                   recording.source == "Omi pendant", recording.created > (self.lastBackgroundImport ?? .distantPast) {
                    self.lastBackgroundImport = recording.created
                    UserDefaults.standard.set(recording.created, forKey: "lastBackgroundImport")
                }
                guard self.allowed else {
                    self.reloadAll = true
                    self.finishImport()
                    return
                }
                self.pendingIDs.insert(id)
                self.requestRefresh()
            }
        #if DEBUG
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryChanges = NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)
            .merge(with: NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reportQA() }
        reportQA()
        rebuildRequested = CommandLine.arguments.contains("--rebuild-groups")
        if CommandLine.arguments.contains("--qa-import"), pendant.bridge.remembered != nil,
           UserDefaults.standard.double(forKey: "autoSince") == 0 {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "autoSince")
        }
        #endif
        for identifier in [Self.identifier, Self.refreshIdentifier] {
            let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
                Task { @MainActor in self.background(task) }
            }
            if !registered {
                backgroundIssue = "Background task registration failed."
                logSync(.scheduleFailed)
            }
        }
    }

    private var since: Double { UserDefaults.standard.double(forKey: "autoSince") }

    private var backfill: Double { UserDefaults.standard.double(forKey: "backfillThrough") }

    var queuedIDs: Set<UUID> {
        let automatic = since
        let through = backfill
        return Set(archive.items.filter {
            WorkQueue.eligible($0, since: automatic, through: through, excluding: attempted, retry: retries)
        }.map(\.id))
    }
    private var checksURL: URL { store.root.appendingPathComponent(".capture-checks.json") }

    private func logSync(_ event: SyncLog.Event, records: Int = 0) {
        syncLog.record(event, records: records, pending: pendant.bridge.pendingRecords, background: !foreground)
    }

    private func schedule() {
        // Submitting the same identifier again replaces the request. Preserve
        // an earlier eligible wake across repeated foreground/background cycles.
        Task {
            let pending = await BGTaskScheduler.shared.pendingTaskRequests()
            let ids = Set(pending.map(\.identifier))
            if ids.contains(Self.refreshIdentifier) { logSync(.refreshPending) }
            if ids.contains(Self.identifier) { logSync(.processingPending) }
            submit(refresh: !ids.contains(Self.refreshIdentifier), processing: !ids.contains(Self.identifier))
        }
    }

    private func submit(refresh: Bool, processing: Bool) {
        let scheduler = BGTaskScheduler.shared
        if refresh && needsSync {
            do {
                let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
                // This is a lower bound. iOS decides whether and when to wake us.
                let interval: TimeInterval = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1800 : 900
                request.earliestBeginDate = Date().addingTimeInterval(interval)
                try scheduler.submit(request)
                logSync(.refreshRequested)
            } catch {
                backgroundIssue = "Background refresh unavailable. " + error.localizedDescription
                logSync(.scheduleFailed)
            }
        }
        if processing && needsProcessing {
            do {
                let request = BGProcessingTaskRequest(identifier: Self.identifier)
                request.requiresExternalPower = true
                request.requiresNetworkConnectivity = false
                request.earliestBeginDate = Date().addingTimeInterval(1800)
                try scheduler.submit(request)
                logSync(.processingRequested)
            } catch {
                backgroundIssue = "Background processing unavailable. " + error.localizedDescription
                logSync(.scheduleFailed)
            }
        }
    }

    func phaseChanged(_ phase: ScenePhase) {
        if phase != .inactive {
            Task { await SpeakerModel.cache.setForeground(phase == .active) }
        }
        #if DEBUG
        if phase == .background {
            qa.backgroundEntries += 1
            qa.lastBackgroundEntry = ProcessInfo.processInfo.systemUptime
        }
        reportQA()
        #endif
        if phase == .active {
            foreground = true
            if cloudIntake == nil {
                cloudIntake = Task { [weak self] in
                    while !Task.isCancelled {
                        await self?.pullCloudRuns()
                        if self?.paired == true { await self?.checkMac() }
                        try? await Task.sleep(for: .seconds(15))
                    }
                }
            }
            pendant.bridge.setForeground(true)
            logSync(.foreground)
            // Request work before the scene can be suspended during the
            // asynchronous lookup of existing system requests.
            schedule()
            stopShortImport()
            if let task = backgroundTask, !(task is BGContinuedProcessingTask) {
                backgroundWork?.cancel()
                finishBackground(task, expired: false, success: false)
            }
            reloadAll = true
            groupCopies.removeAll()
            publishedGroups = nil
            forceReview = true
            pendant.bridge.resumeIfNeeded()
            Task { await process() }
        } else if phase == .background {
            let handoff = foreground && backgroundTask == nil && pendant.bridge.startHandoff(maxSeconds: 12)
            foreground = false
            cloudIntake?.cancel()
            cloudIntake = nil
            pendant.bridge.setForeground(false)
            logSync(.background)
            if handoff { finishImport(handoff: true) }
            deadline?.cancel()
            deadline = nil
            if !allowed { pauseProcessing() }
            schedule()
            #if DEBUG
            if CommandLine.arguments.contains("--background-qa"), qa.backgroundEntries == 1 {
                finishImport(testRefresh: true)
            }
            #endif
        }
    }

    private func pauseProcessing() {
        bench.cancel()
        copyTask?.cancel()
        attempted.removeAll()
        forceReview = true
    }

    // iOS 26 permits continued processing only for work started by a person.
    // Automatic background requests keep their separate, bounded budgets.
    func startCatchUp() {
        guard foreground, !catchingUp, backgroundTask == nil,
              let snapshot = pendant.bridge.catchUpSnapshot, let bundle = Bundle.main.bundleIdentifier else { return }
        let id = bundle + ".catchup." + UUID().uuidString
        let scheduler = BGTaskScheduler.shared
        let registered = scheduler.register(forTaskWithIdentifier: id, using: .main) { task in
            Task { @MainActor in
                guard self.catchUpID == id, let continued = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.runCatchUp(continued, snapshot: snapshot)
            }
        }
        guard registered else {
            backgroundIssue = "Could not register backlog import."
            logSync(.scheduleFailed)
            return
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Importing Omi audio",
                                                        subtitle: "\(snapshot.records.formatted()) records pending")
        request.strategy = .fail
        do {
            try scheduler.submit(request)
            catchUpID = id
            backgroundIssue = nil
        } catch {
            backgroundIssue = "Could not start backlog import. " + error.localizedDescription
            logSync(.scheduleFailed)
        }
    }

    func stopCatchUp() {
        logSync(.cancelled)
        if let task = backgroundTask as? BGContinuedProcessingTask {
            finishBackground(task, expired: true)
        } else if let id = catchUpID {
            catchUpID = nil
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id)
        }
    }

    private func runCatchUp(_ task: BGContinuedProcessingTask, snapshot: OmiBridge.CatchUp) {
        guard backgroundTask == nil else {
            catchUpID = nil
            task.setTaskCompleted(success: false)
            return
        }
        backgroundTask = task
        logSync(.continuedWake)
        task.progress.totalUnitCount = Int64(snapshot.records)
        task.expirationHandler = { Task { @MainActor in self.finishBackground(task, expired: true) } }
        backgroundWork = Task {
            var success = false
            defer { finishBackground(task, expired: false, success: success) }
            var previous = snapshot.records
            let failures = pendant.importFailures
            while !Task.isCancelled {
                guard let remaining = pendant.bridge.remaining(in: snapshot) else { return }
                task.progress.completedUnitCount = Int64(snapshot.records - min(snapshot.records, remaining))
                task.updateTitle("Importing Omi audio", subtitle: "\(remaining.formatted()) records pending")
                if remaining == 0 { success = true; return }
                guard remaining <= previous else { return }
                previous = remaining
                let transferred = await pendant.bridge.continueImport(snapshot)
                guard !Task.isCancelled else { return }
                await pendant.waitForImports()
                guard !Task.isCancelled else { return }
                guard pendant.importFailures == failures else {
                    backgroundIssue = "Could not save a recording. The original packets are still in the spool."
                    return
                }
                if !foreground { _ = await stageCopies(until: Date().addingTimeInterval(8)) }
                guard transferred, let left = pendant.bridge.remaining(in: snapshot), left < previous else { return }
            }
        }
    }

    private func background(_ task: BGTask) {
        #if DEBUG
        qa.wakes += 1
        qa.lastWake = ProcessInfo.processInfo.systemUptime
        qa.lastWakeJobs = qa.activeJob == nil ? 0 : 1
        reportQA()
        #endif
        let refresh = task is BGAppRefreshTask
        logSync(refresh ? .refreshWake : .processingWake)
        submit(refresh: refresh, processing: !refresh)
        guard !foreground, backgroundTask == nil, refresh ? needsSync : needsProcessing else {
            logSync(.skipped)
            task.setTaskCompleted(success: true)
            #if DEBUG
            qa.completions += 1
            qa.lastCompletion = ProcessInfo.processInfo.systemUptime
            reportQA()
            #endif
            return
        }
        // A scheduled task can outlive a short Bluetooth wake. Adopt the
        // transfer in progress, including its verified cursor and deadline.
        if finishingImport != nil {
            stopShortImport()
            pendant.bridge.yieldShortPass()
        }
        backgroundTask = task
        backgroundWork = Task {
            var success = true
            defer { finishBackground(task, expired: false, success: success) }
            success = await syncAndStage(refresh: refresh)
            guard !refresh, !Task.isCancelled, !foreground else { return }
            reloadAll = true
            await process()
            while !Task.isCancelled && !foreground {
                if let refreshTask { await refreshTask.value }
                else if let processor { await processor.value }
                else if let copyTask { await copyTask.value }
                else { break }
            }
            guard !Task.isCancelled, !foreground else { return }
            let final = await stageCopies(until: Date().addingTimeInterval(15))
            success = success && final
        }
        task.expirationHandler = {
            Task { @MainActor in
                self.finishBackground(task, expired: true)
            }
        }
    }

    private func finishBackground(_ task: BGTask, expired: Bool, success: Bool = true) {
        guard task === backgroundTask else { return }
        backgroundTask = nil
        logSync(expired ? .expired : success ? .wakeFinished : .wakeFailed)
        if task is BGContinuedProcessingTask {
            catchUpID = nil
            if expired { pendant.bridge.pauseSync() }
            if !success && !expired && backgroundIssue == nil {
                backgroundIssue = "Backlog import paused. Check the pendant connection."
            }
        }
        if expired {
            backgroundWork?.cancel()
            if !foreground {
                pendant.bridge.pauseSync()
                pauseProcessing()
            }
        }
        backgroundWork = nil
        task.expirationHandler = nil
        task.setTaskCompleted(success: success && !expired)
        #if DEBUG
        if expired { qa.expirations += 1 }
        qa.completions += 1
        qa.lastCompletion = ProcessInfo.processInfo.systemUptime
        reportQA()
        #endif
    }

    private func syncAndStage(refresh: Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(refresh ? 25 : 120)
        let failures = pendant.importFailures
        var transferred = true
        if pendant.bridge.automatic {
            transferred = await pendant.bridge.syncInBackground(maxSeconds: refresh ? 18 : 90)
        }
        guard !Task.isCancelled, !foreground else { return false }
        await pendant.waitForImports()
        guard !Task.isCancelled, !foreground else { return false }
        // iCloud Drive owns upload after the local coordinated handoff.
        let published = await stageCopies(until: deadline)
        return transferred && published && failures == pendant.importFailures
    }

    // When Core Bluetooth wakes us independently, finish the current durable
    // import and stage copies. Leave inference to the processing task.
    private func finishImport(testRefresh: Bool = false, handoff: Bool = false, reconnected: Bool = false) {
        guard !foreground, backgroundTask == nil, finishingImport == nil else { return }
        if handoff { logSync(.handoff) }
        let id = UUID()
        importID = id
        importAssertion = UIApplication.shared.beginBackgroundTask(withName: "Save pendant audio") { [weak self] in
            guard let self, self.importID == id else { return }
            self.logSync(.expired)
            self.stopShortImport()
            if testRefresh || handoff || reconnected { self.pendant.bridge.pauseSync() }
        }
        finishingImport = Task {
            defer {
                if importID == id {
                    endImportAssertion()
                    importID = nil
                    finishingImport = nil
                }
            }
            guard !Task.isCancelled else { return }
            #if DEBUG
            if testRefresh {
                // Exercise the same work in a real background process without
                // claiming that the system delivered a scheduled task.
                qa.directRefresh = "running"
                let pending = await BGTaskScheduler.shared.pendingTaskRequests()
                qa.refreshScheduled = pending.contains { $0.identifier == Self.refreshIdentifier }
                qa.processingScheduled = pending.contains { $0.identifier == Self.identifier }
                reportQA()
                qa.directRefresh = await syncAndStage(refresh: true) ? "completed" : "incomplete"
                reportQA()
                return
            }
            #endif
            if reconnected {
                await pendant.bridge.syncInBackground(maxSeconds: 8)
            } else if handoff {
                await pendant.bridge.finishActivePassInBackground(maxSeconds: 12)
            }
            await pendant.waitForImports()
            guard !Task.isCancelled, !foreground else { return }
            _ = await stageCopies(until: Date().addingTimeInterval(8))
        }
    }

    private func stopShortImport() {
        finishingImport?.cancel()
        finishingImport = nil
        importID = nil
        endImportAssertion()
    }

    private func endImportAssertion() {
        guard importAssertion != .invalid else { return }
        UIApplication.shared.endBackgroundTask(importAssertion)
        importAssertion = .invalid
    }

    private func stageCopies(until deadline: Date) async -> Bool {
        guard store.selectedFolderName != nil else { return true }
        do {
            let result = try await PublicationQueue.shared.stagePending(store, until: deadline)
            if result.staged > 0 { logSync(.staged, records: result.staged) }
            guard !Task.isCancelled else { return false }
            if result.complete { lastBackgroundSync = Date() }
            #if DEBUG
            qa.staged += result.staged
            reportQA()
            #endif
            return result.complete
        } catch {
            if !Task.isCancelled {
                logSync(.saveFailed)
                backgroundIssue = "iCloud handoff incomplete. " + error.localizedDescription
            }
            return false
        }
    }

    func removeBookmark(_ bookmark: PendantBookmark) {
        _ = updateBookmarks(bookmarks.filter { $0.id != bookmark.id })
    }

    private func updateBookmarks(_ updated: [PendantBookmark]) -> Bool {
        do {
            // Preserve the original file if a previous read failed.
            guard try store.loadBookmarks() == bookmarks else { throw StoreError.conflict }
            try store.saveBookmarks(updated)
            bookmarks = updated
            return true
        } catch {
            bench.issue = "Could not save bookmarks. " + error.localizedDescription
            return false
        }
    }

    private func record(_ check: CaptureCheck) {
        // Persist only useful observations, not a continual log of device polls.
        let prior = checks.last { $0.position == check.position }
        guard prior?.muted != true else { return }
        let idle = check.idleSeconds ?? 0
        let elapsed = prior?.idleSeconds ?? 0
        let due = nextDeadline.map { check.time >= $0 && (prior?.time ?? .distantPast) < $0 } ?? false
        guard (check.muted && prior?.muted != true) || due ||
              (idle >= 120 && elapsed < 120) || (idle >= 600 && elapsed < 600) else { return }
        checks.removeAll { $0.position == check.position }
        checks.append(check)
        reloadAll = true
        do {
            try JSONEncoder().encode(checks).write(to: checksURL, options: .atomic)
        } catch { bench.issue = error.localizedDescription }
        forceReview = true
        Task { await process() }
    }

    private var nextDeadline: Date?

    private func armDeadline(_ date: Date?) {
        if date == nextDeadline && deadline != nil { return }
        nextDeadline = date
        deadline?.cancel()
        deadline = nil
        guard foreground, let date else { return }
        deadline = Task {
            do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow))) }
            catch { return }
            guard !Task.isCancelled, self.foreground else { return }
            self.forceReview = true
            self.pendant.bridge.syncNow()
            await self.process()
        }
    }

    // Refresh the visible transcript independently of the serial inference queue.
    // A recording or run committed while a model is busy appears immediately.
    private func refresh() async throws {
        let checks = checks
        let store = store
        let speakers = speakers
        let full = reloadAll
        let changed = pendingIDs
        let priorSpans = libraryLoaded ? archive.spans : []
        reloadAll = false
        pendingIDs.removeAll()
        // Show local recordings and the last committed groups while packet
        // verification and boundary detection run off the main actor.
        if full && !libraryLoaded {
            let current = await Task.detached(priority: .userInitiated) {
                CurrentSnapshot.load(from: store)
            }.value
            savedCurrent = current
            if let current {
                archive = Archive(spans: current.spans, stretches: current.stretches)
                snapshot += 1
            }
            let cached = try await Task.detached(priority: .userInitiated) {
                let items = try Conversation.load(store)
                let groups = (try? GroupStore(store).activeGroups()) ?? []
                return Archive(items: items, spans: current?.spans ?? [],
                               stretches: current?.stretches ?? [], groups: groups)
            }.value
            archive = cached
            snapshot += 1
        }
        let previous = archive.items
        let priorCurrent = savedCurrent
        let loadAll = full && libraryLoaded
        let result = try await Task.detached(priority: .utility) {
            var items = previous
            if loadAll {
                items = try Conversation.load(store)
            } else if !full && !changed.isEmpty {
                items.removeAll { changed.contains($0.id) }
                for id in changed {
                    items.append(try Conversation.read(store.readRecording(id), store: store))
                }
                items.sort { $0.date > $1.date }
            }
            let library = items.filter { !$0.clip.source.hasPrefix("Synthetic · ") }
            let spans = full || !changed.isEmpty
                ? try Timeline.load(library, store: store, checkpoints: Set(checks.map(\.position))) : priorSpans
            let evidence = try speakers.cached(spans, store: store)
            let grouping = BoundaryDetector.evaluate(spans, items: library, evidence: evidence,
                                                     checks: checks, now: Date())
            let groups = try GroupStore(store).reconcile(grouping.completed + library.reversed().compactMap(\.phoneMonologue))
            let current = CurrentSnapshot(stretches: grouping.stretches, spans: spans)
            let saved = current == priorCurrent || (try? current.save(to: store)) != nil
            let archive = Archive(items: items, spans: spans, stretches: grouping.stretches, groups: groups,
                                  pendingReview: grouping.pendingReview)
            return (archive, grouping.deadline, saved ? current : nil)
        }.value
        archive = result.0
        savedCurrent = result.2
        libraryLoaded = true
        if BoundaryDetector.reachedCheckpoint(archive.spans, after: priorSpans, checks: checks) {
            forceReview = true
        }
        snapshot += 1
        #if DEBUG
        reportTimeline()
        #endif
        if let issue = archive.spans.compactMap(\.issue).first { bench.issue = issue }
        publishGroups()
        armDeadline(result.1)
    }

    func process(reload: Bool = false) async {
        #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("--group-qa") {
            do {
                archive = try await Task.detached { [store] in try GroupFixture.load(store) }.value
                if GroupFixture.screen == "bookmarks", let span = archive.spans.first(where: { $0.position != nil }),
                   let position = span.position, let date = span.date {
                    _ = updateBookmarks([
                        PendantBookmark(device: position.device, ring: position.ring,
                                        date: date.addingTimeInterval(1), gesture: .stage2),
                        PendantBookmark(device: position.device, ring: position.ring, date: Date(), gesture: .stage3)
                    ])
                }
                snapshot += 1
                libraryLoaded = true
            }
            catch { bench.issue = error.localizedDescription }
            return
        }
        #endif
        if reload { reloadAll = true; groupCopies.removeAll(); publishedGroups = nil }
        guard allowed else { return }
        requestRefresh()
        await refreshTask?.value
    }

    // A view can disappear or cancel a pull-to-refresh while a model is busy.
    // Keep ownership here and coalesce changes that arrive during a snapshot.
    private func requestRefresh() {
        refreshPending = true
        guard allowed, refreshTask == nil else { return }
        refreshTask = Task {
            refreshPending = false
            do { try await refresh() }
            catch {
                refreshTask = nil
                reloadAll = true
                bench.issue = error.localizedDescription
                return
            }
            refreshTask = nil
            if processor == nil { processor = Task { await drain() } }
            if refreshPending && allowed {
                // Give the processor a scheduling turn even during continuous imports.
                requestRefresh()
            }
        }
    }

    private func drain() async {
        defer { processor = nil }
        while allowed {
            if let refreshTask, !libraryLoaded || reloadAll {
                await refreshTask.value
                continue
            }
            guard !reloadAll, bench.work == nil, !actions.busy else { return }
            guard await runNext() else { return }
            requestRefresh()
        }
    }

    func rebuildGroups() async {
        rebuildRequested = true
        await process(reload: true)
    }

    func actionFinished() { requestRefresh() }

    var nearbyMac: MacLinkClient? {
        guard let macCode else { return nil }
        return try? MacLinkClient(secret: macCode)
    }

    func retryAnalysis(_ revision: UUID) {
        guard archive.groups.contains(where: { $0.revision == revision && $0.insights == nil }),
              summaryStates[revision] != .running, !summaryRetries.contains(revision) else { return }
        attempted.remove(revision)
        summaryRetries.append(revision)
        summaryStates[revision] = .queued
        if processor == nil && allowed && refreshTask == nil {
            processor = Task { await drain() }
        }
    }

    func retryTranscription(_ id: UUID) async {
        guard let item = archive.items.first(where: { $0.id == id }), item.run == nil else { return }
        retries.insert(id)
        attempted.remove(id)
        await process()
    }

    private func pullCloudRuns() async {
        guard libraryLoaded, store.selectedFolderName != nil else { return }
        let candidates = archive.items.filter { $0.runs.isEmpty && !$0.clip.source.hasPrefix("Synthetic · ") }
        guard !candidates.isEmpty else { return }
        // Keep checking the newest audio while also making progress through
        // the older recordings the Mac may have processed while offline.
        let recent = candidates.prefix(12)
        let older = candidates.dropFirst(12)
        if cloudOffset >= older.count { cloudOffset = 0 }
        let batch = older.dropFirst(cloudOffset).prefix(36)
        cloudOffset += batch.count
        let clips = (recent + batch).map(\.clip)
        if let count = try? await PublicationQueue.shared.pullRemoteRuns(store, recordings: clips, limit: clips.count),
           count > 0 {
            cloudRunsImported += count
            UserDefaults.standard.set(cloudRunsImported, forKey: "MacLink.cloudRuns")
        }
    }

    private func runNext() async -> Bool {
        // A tap takes the next available model slot, without interrupting a
        // transcription that is already running or reloading the library.
        while !summaryRetries.isEmpty {
            let revision = summaryRetries.removeFirst()
            if let group = archive.groups.first(where: { $0.revision == revision && $0.insights == nil }) {
                await summarize(group)
                return true
            }
            summaryStates[revision] = nil
        }
        let automatic = since
        let through = backfill
        let items = archive.items
        if through > 0 && lastBackfill != through {
            // A new explicit backfill can retry a failed save. A committed
            // failure remains available for manual inspection and retry.
            attempted.subtract(items.map(\.id))
        }
        lastBackfill = through
        let item = WorkQueue.next(items, since: automatic, through: through, excluding: attempted,
                                  retry: retries)
        let spans = archive.spans
        let force = forceReview
        let needsSpeakers = !spans.isEmpty && (rebuildRequested || force || reviewKey != spans) &&
            JointSpeakers.installed
        let group = archive.groups.reversed().first {
            $0.insights == nil && !$0.draft.segments.isEmpty && !attempted.contains($0.revision)
        }
        // Give grouping a turn during continuous imports. A waiting clip gets
        // the queue back after at most one speaker window or one analysis.
        let resume = reviewFirst && item != nil && (needsSpeakers || group != nil)
        reviewFirst = false
        if let item, !resume {
            if Date() >= nextMacAttempt, await handOff(item.clip) { return true }
            let engine = ParakeetEngine()
            let generation = snapshot
            let status = await engine.status()
            guard allowed, bench.work == nil else { return false }
            guard generation == snapshot, !reloadAll, !pendingIDs.contains(item.id),
                  automatic == since, through == backfill else { return true }
            bench.statuses[engine.name] = status
            if status == "Installed" {
                attempted.insert(item.id)
                bench.start(item.clip, store: store, remaining: [engine.name])
                let cancelled = await waitForJob("transcription")
                pendingIDs.insert(item.id)
                if !cancelled {
                    retries.remove(item.id)
                    reviewFirst = true
                }
                return true
            }
            if item.isComment || item.isPhoneMonologue || retries.contains(item.id) {
                bench.issue = "Install Parakeet in Models & automation to transcribe this recording."
            }
        } else if item == nil && through > 0 && WorkQueue.next(items, since: 0, through: through, excluding: []) == nil {
            UserDefaults.standard.removeObject(forKey: "backfillThrough")
        }

        if needsSpeakers && (group == nil || !preferSummary) {
            preferSummary = true
            let due = nextDeadline.map { $0 <= Date() } ?? false
            let rebuild = rebuildRequested
            rebuildRequested = false
            forceReview = false
            reviewKey = spans
            bench.refine(speakers, spans: spans, items: items, store: store,
                         force: force || due, rebuild: rebuild) {
                await MainActor.run {
                    guard resume || self.refreshTask != nil || self.forceReview || self.archive.spans != spans else {
                        return false
                    }
                    self.reviewKey = []
                    self.forceReview = self.forceReview || force
                    return true
                }
            }
            _ = await waitForJob("speakers")
            return true
        }
        if let group {
            preferSummary = false
            await summarize(group)
            return true
        }
        #if DEBUG
        let groups = archive.groups
        let topics = groups.reduce(0) { $0 + ($1.insights?.topics.count ?? 0) }
        let events = groups.reduce(0) { $0 + ($1.insights?.events.count ?? 0) }
        let comments = items.filter(\.isComment)
        let phone = items.filter(\.isPhoneMonologue)
        let report: [String: Int] = ["process": Int(ProcessInfo.processInfo.processIdentifier),
                      "clips": items.count, "transcribed": items.filter { $0.run != nil }.count,
                      "phoneMonologues": phone.count, "phoneTranscribed": phone.filter { $0.run != nil }.count,
                      "comments": comments.count, "commentTranscribed": comments.filter { $0.run != nil }.count,
                      "attachedComments": comments.filter { archive.group(for: $0) != nil }.count,
                      "current": archive.current.count, "lines": archive.lines.count,
                      "conversations": groups.filter { $0.draft.kind == .conversation }.count,
                      "monologues": groups.filter { $0.draft.kind == .monologue }.count,
                      "analyzed": groups.filter { $0.insights != nil }.count,
                      "topics": topics, "events": events,
                      "analysisIssue": bench.issue == nil ? 0 : 1]
        try? JSONEncoder().encode(report).write(to: URL.documentsDirectory.appendingPathComponent("analysis-check.txt"), options: .atomic)
        #endif
        return false
    }

    private func handOff(_ clip: Recording) async -> Bool {
        let nearby = nearbyMac
        let home = actions.homeMac
        guard nearby != nil || home != nil else { return false }
        let status = pendant.bridge.macPendantStatus
        let homeCheck = Task { try? await home?.workerStatus(pendant: status, quick: true) }
        let near = try? await nearby?.workerStatus(pendant: status, quick: true)
        let useNearby = near != nil && (near?.ready != false || home == nil)
        if useNearby { homeCheck.cancel() }
        let remote = useNearby ? nil : await homeCheck.value
        guard allowed, !actions.busy, !Task.isCancelled else { return true }
        var routes = [(MacLinkClient, ActionTarget)]()
        if let nearby, useNearby { routes.append((nearby, .nearby)) }
        if let home, useNearby || remote != nil { routes.append((home, .home)) }
        for (client, target) in routes {
            guard allowed, !actions.busy, !Task.isCancelled else { return true }
            macStatus = "Sending to " + target.rawValue
            var success = false
            bench.sendToMac(clip, store: store, client: client) { success = $0 }
            if await waitForJob("Mac transcription") { return true }
            guard success else { continue }
            macStatus = "Completed on " + target.rawValue
            macReachable = true
            attempted.insert(clip.id)
            macJobsCompleted += 1
            lastMacJob = Date()
            UserDefaults.standard.set(macJobsCompleted, forKey: "MacLink.directRuns")
            UserDefaults.standard.set(lastMacJob, forKey: "MacLink.lastJob")
            pendingIDs.insert(clip.id)
            retries.remove(clip.id)
            reviewFirst = true
            return true
        }
        macStatus = "Unavailable · using iPhone"
        macReachable = false
        return false
    }

    private func summarize(_ group: SavedGroup) async {
        let revision = group.revision
        attempted.insert(revision)
        summaryStates[revision] = .running
        bench.analyze(group, store: store)
        let cancelled = await waitForJob("analysis")
        if cancelled {
            attempted.remove(revision)
            summaryStates[revision] = nil
        } else if let failure = bench.analysisFailure {
            summaryStates[revision] = .failed(failure)
        } else {
            summaryStates[revision] = nil
        }
    }

    private func publishGroups() {
        guard allowed, store.selectedFolderName != nil, copyTask == nil else { return }
        copyTask = Task {
            defer {
                copyTask = nil
                if Task.isCancelled && allowed { publishGroups() }
            }
            while !Task.isCancelled && store.selectedFolderName != nil {
                let pending = archive.groups.filter { groupCopies[$0.revision] != ($0.insights != nil) }
                do {
                    if pending.isEmpty {
                        let revisions = archive.groups.map(\.revision)
                        guard libraryLoaded, revisions != publishedGroups else { return }
                        try await PublicationQueue.shared.publishActiveGroups(store, revisions: revisions)
                        publishedGroups = revisions
                        continue
                    }
                    let states = try await PublicationQueue.shared.syncGroups(store, groups: pending)
                    for group in pending where states[group.revision] != nil {
                        groupCopies[group.revision] = group.insights != nil
                    }
                    if states.count < pending.count { return }
                } catch {
                    guard !Task.isCancelled else { return }
                    bench.issue = "Group publication incomplete. Pull to retry. " + error.localizedDescription
                    return
                }
            }
        }
    }

    private func waitForJob(_ kind: String) async -> Bool {
        #if DEBUG
        let start = ProcessInfo.processInfo.systemUptime
        qa.activeJob = kind
        if backgroundTask != nil { qa.lastWakeJobs += 1 }
        if UIApplication.shared.applicationState == .background { qa.backgroundJobs += 1 }
        reportQA()
        #endif
        let cancelled = await bench.waitForJob()
        #if DEBUG
        qa.activeJob = nil
        qa.lastJob = kind
        qa.lastJobSeconds = ProcessInfo.processInfo.systemUptime - start
        if cancelled { qa.cancelledJobs += 1 }
        else if bench.issue != nil { qa.failedJobs += 1 }
        else { qa.completedJobs += 1 }
        reportQA()
        #endif
        return cancelled
    }

    #if DEBUG
    // Aggregate coverage and capture times only. No text, audio or identifiers.
    private func reportTimeline() {
        let spans = archive.spans
        let stamp = ISO8601DateFormatter()
        let dated = spans.compactMap(\.date)
        let current = archive.stretches
        let pauses = zip(spans, spans.dropFirst()).compactMap { before, after -> Double? in
            guard let start = before.date, let end = after.date, after.continuity == .pause else { return nil }
            return end.timeIntervalSince(start) - (before.source.end - before.source.start)
        }
        let sessions = archive.groups.filter { $0.draft.kind == .conversation }
        let report: [String: Any] = [
            "process": ProcessInfo.processInfo.processIdentifier, "clips": archive.items.count,
            "spans": spans.count, "dated": dated.count, "latestCapture": dated.max().map(stamp.string) ?? "",
            "pauses": pauses.count, "pauses120": pauses.filter { $0 >= 120 }.count,
            "longestPause": pauses.max() ?? 0, "checks": checks.count, "queued": queuedIDs.count,
            "conversations": sessions.count, "monologues": archive.groups.count - sessions.count,
            "longestConversation": sessions.map(\.draft.duration).max() ?? 0,
            "stretches": current.count, "openRanges": archive.current.count, "openLines": archive.lines.count,
            "longestOpen": current.map { $0.ranges.reduce(0) { $0 + $1.end - $1.start } }.max() ?? 0,
            "pending": current.filter { $0.kind == nil }.count
        ]
        let url = URL.documentsDirectory.appendingPathComponent("timeline-qa.json")
        try? JSONSerialization.data(withJSONObject: report).write(to: url, options: .atomic)
    }

    private struct QA: Encodable {
        var uptime = 0.0
        var state = ""
        var backgroundEntries = 0
        var lastBackgroundEntry: Double?
        var wakes = 0
        var lastWake: Double?
        var lastWakeJobs = 0
        var expirations = 0
        var completions = 0
        var lastCompletion: Double?
        var backgroundJobs = 0
        var staged = 0
        var directRefresh: String?
        var refreshScheduled: Bool?
        var processingScheduled: Bool?
        var completedJobs = 0
        var cancelledJobs = 0
        var failedJobs = 0
        var activeJob: String?
        var lastJob: String?
        var lastJobSeconds: Double?
        var initialBatteryPercent: Int?
        var minimumBatteryPercent: Int?
        var batteryPercent: Int?
        var batteryState = ""
    }
    private var qa = QA()
    private var batteryChanges: AnyCancellable?

    private func reportQA() {
        qa.uptime = ProcessInfo.processInfo.systemUptime
        switch UIApplication.shared.applicationState {
        case .active: qa.state = "active"
        case .inactive: qa.state = "inactive"
        case .background: qa.state = "background"
        @unknown default: qa.state = "unknown"
        }
        let device = UIDevice.current
        switch device.batteryState {
        case .unplugged: qa.batteryState = "unplugged"
        case .charging: qa.batteryState = "charging"
        case .full: qa.batteryState = "full"
        default: qa.batteryState = "unknown"
        }
        if device.batteryLevel >= 0 {
            let percent = Int((device.batteryLevel * 100).rounded())
            qa.initialBatteryPercent = qa.initialBatteryPercent ?? percent
            qa.minimumBatteryPercent = min(qa.minimumBatteryPercent ?? percent, percent)
            qa.batteryPercent = percent
        }
        let url = URL.documentsDirectory.appendingPathComponent("processing-qa.json")
        try? JSONEncoder().encode(qa).write(to: url, options: .atomic)
    }
    #endif
}

struct Archive {
    let items: [Conversation]
    let spans: [TimelineSpan]
    let stretches: [CurrentStretch]
    let current: [SourceRange]
    let lines: [GroupLine]
    let groups: [SavedGroup]
    let latestCapture: Date?
    let index: BrowseIndex
    let recordingDays: [BrowseIndex.RecordingDay]
    let transcripts: TranscriptRows

    // Build these once per archive on the refresh queue. Bluetooth updates,
    // playback and scroll gestures can then reuse the same immutable values.
    init(items: [Conversation] = [], spans: [TimelineSpan] = [],
         stretches: [CurrentStretch] = [], groups: [SavedGroup] = [], pendingReview: Set<SourceRange> = []) {
        self.items = items
        self.spans = spans
        self.stretches = stretches
        self.groups = groups
        current = stretches.flatMap(\.ranges)
        lines = stretches.flatMap(\.lines)
        latestCapture = spans.compactMap { span in
            guard span.position != nil else { return nil }
            return span.date?.addingTimeInterval(span.source.end - span.source.start)
        }.max()
        let index = BrowseIndex(items: items, groups: groups, spans: spans)
        self.index = index
        transcripts = TranscriptRows(index: index, stretches: stretches, spans: spans, pendingReview: pendingReview)
        recordingDays = index.recordingDays()
    }

    func group(for comment: Conversation) -> SavedGroup? {
        groups.first(where: comment.isComment(on:))
    }

    func comments(for group: SavedGroup) -> [Conversation] {
        items.filter { $0.isComment(on: group) }.sorted { $0.clip.created < $1.clip.created }
    }
}
