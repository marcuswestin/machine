import Combine
import CoreBluetooth
import Foundation
import UserNotifications

struct OmiDevice: Identifiable {
    let id: UUID
    let name: String
}

private enum GATT {
    static let audio = CBUUID(string: "19B10000-E8F2-537E-4F6C-D104768A1214")
    static let stream = CBUUID(string: "19B10001-E8F2-537E-4F6C-D104768A1214")
    static let codec = CBUUID(string: "19B10002-E8F2-537E-4F6C-D104768A1214")
    static let storage = CBUUID(string: "30295780-4301-EABD-2904-2849ADFEAE43")
    static let control = CBUUID(string: "30295781-4301-EABD-2904-2849ADFEAE43")
    static let usage = CBUUID(string: "30295782-4301-EABD-2904-2849ADFEAE43")
    static let info = CBUUID(string: "180A")
    static let model = CBUUID(string: "2A24")
    static let firmware = CBUUID(string: "2A26")
    static let hardware = CBUUID(string: "2A27")
    static let battery = CBUUID(string: "180F")
    static let charge = CBUUID(string: "2A19")
    static let button = CBUUID(string: "23BA7924-0000-1000-7450-346EAC492E92")
    static let gesture = CBUUID(string: "23BA7925-0000-1000-7450-346EAC492E92")
    // Omi haptic.c exposes a separate, optional write-with-response service.
    static let haptic = CBUUID(string: "CAB1AB95-2EA5-4F4D-BB56-874B72CFC984")
    static let pulse = CBUUID(string: "CAB1AB96-2EA5-4F4D-BB56-874B72CFC984")
    // Omi settings service. Capture mute is writable only by an explicit user action.
    static let settings = CBUUID(string: "19B10010-E8F2-537E-4F6C-D104768A1214")
    static let charging = CBUUID(string: "19B10013-E8F2-537E-4F6C-D104768A1214")
    static let mute = CBUUID(string: "19B10015-E8F2-537E-4F6C-D104768A1214")
}

final class OmiBridge: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var remembered: UUID?
    @Published private(set) var verified = false
    @Published private(set) var waiting = false
    private let preference = PendantPreference(defaults: .standard)
    private var retry: DispatchWorkItem?
    private var retriedBackgroundConnection = false
    private var choosing = false
    private var retryDelay: Double = 2
    @Published private(set) var devices = [OmiDevice]()
    @Published private(set) var status = "Ready to scan"
    @Published private(set) var deviceInfo = ""
    @Published private(set) var storage = ""
    @Published private(set) var warning = ""
    @Published private(set) var savedBookmarkID: UUID?
    @Published private(set) var fullAlertPending = false
    private static let fullAlertKey = "pendant.fullStorageAlert"
    private static let storageNotice = "pendant.storage"
    private static let batteryNotice = "pendant.battery"
    @Published private(set) var batteryAlertPending = false
    private var batteryAlert = BatteryAlert()
    private var batteryTimer: DispatchWorkItem?
    private var batteryKey: String? { peer.map { "pendant.battery.\($0.identifier)" } }
    private var requestedNotifications = false

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let id = response.notification.request.content.userInfo["actionID"] as? String,
           let uuid = UUID(uuidString: id), response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            DispatchQueue.main.async { [weak self] in
                self?.onActionNotification?(uuid)
                completionHandler()
            }
            return
        }
        guard response.actionIdentifier == "acknowledge" else { completionHandler(); return }
        let identifier = response.notification.request.identifier
        DispatchQueue.main.async { [weak self] in
            if identifier == Self.batteryNotice { self?.acknowledgeBatteryAlert() }
            else if identifier == Self.storageNotice { self?.acknowledgeFullAlert() }
            completionHandler()
        }
    }
    private var fullAlert: FullStorageAlert = {
        guard let data = UserDefaults.standard.data(forKey: fullAlertKey) else { return FullStorageAlert() }
        return (try? JSONDecoder().decode(FullStorageAlert.self, from: data)) ?? FullStorageAlert()
    }()
    private var fullAlertTimer: DispatchWorkItem?
    #if DEBUG
    private var testAlert: FullStorageAlert?
    var canTestFullAlert: Bool {
        verified && hapticCharacteristic != nil && gestureCharacteristic?.isNotifying == true && !fullAlertPending
    }
    #endif
    private(set) var renderFailures = 0
    @Published private(set) var connected = false
    @Published private(set) var capturing = false
    @Published private(set) var draining = false
    @Published private(set) var testPassed = false
    @Published private(set) var automatic = false
    @Published private var release: ReleaseAuthorization?
    @Published private(set) var releaseStatus = "" {
        didSet { releaseTime = nil }
    }
    private(set) var releaseTime: Date?
    var releaseBackedUp: Bool { release != nil }
    var canEnableRelease: Bool {
        releaseBlocker == nil
    }
    var releaseBlocker: String? {
        guard automatic, connected, verified, let cursor, let info,
              cursor.device == peer?.identifier, cursor.ring == info.ring else {
            return "Waiting for the saved pendant and its storage to be verified."
        }
        guard library.selectedFolderName != nil else {
            return "Enable iCloud copies in Storage & iCloud to free pendant space."
        }
        return nil
    }
    @Published private(set) var charging: Bool?
    @Published private(set) var charge: Int?
    #if DEBUG && targetEnvironment(simulator)
    func showChargingFixture() {
        charging = true
        charge = 19
    }
    #endif
    @Published private(set) var muted: Bool?
    @Published private(set) var mutePending = false
    @Published private(set) var muteError: String?
    private var muteReadPending = false
    private var muteFeedback = PendantMuteFeedback()
    private var deferredMute: Bool?
    private var requestedMute: Bool?
    private var muteTimeout: DispatchWorkItem?
    private var nextMuteRead = Date.distantPast

    var canSetMute: Bool {
        // Capture mute uses its own characteristic, independent of storage and live audio.
        connected && verified && !mutePending && muted != nil &&
            muteCharacteristic?.properties.contains(.write) == true
    }
    @Published private var cursor: AutomaticCursor?
    private var monitor = CaptureMonitor()
    var onCaptureCheck: ((CaptureCheck) -> Void)?
    var onBookmark: ((PendantBookmark) -> Bool)?
    var onActionStart: ((PendantBookmark) -> Void)?
    var onActionEnd: ((UUID, Result<ActionCapture, Error>) -> Void)?
    var onActionCancel: ((UUID) -> Void)?
    var onActionNotification: ((UUID) -> Void)?
    private var actionCapture: ActionCapture?
    private var actionPoll: DispatchWorkItem?
    var onImportComplete: (() -> Void)?
    var onBackgroundConnection: (() -> Void)?
    private var foreground = false
    private var backgroundWaiter: CheckedContinuation<Bool, Never>?
    private var backgroundPassID: UUID?
    private var backgroundTimeout: DispatchWorkItem?
    private var quietRetry: DispatchWorkItem?
    private var backgroundDeadline = Date.distantFuture
    private var catchUpHead: UInt64?
    private var handoffDeadline: Date?
    private var nextSync = Date.distantPast
    private var batchDeadline = Date.distantPast
    private var nextReleaseCheck = Date.distantPast
    private var remainingWindows = 0
    private var clipWindows = 0
    // Grow only after a verified batch. An interrupted transfer returns to
    // single-window reads on the next connection.
    private var batchWindows = 1
    private var clipEnd: UInt64?
    private var shouldSampleLatest = false
    private var samplingLatest = false
    private var releasePlanning: Task<Void, Never>?
    private let releaseCatalog = BackedUpPrefix.Catalog()

    private let spool: Spool?
    private let library: RecordingStore
    private let syncLog: SyncLog
    private var savedRecords = 0
    private let onRecording: (URL, URL) -> Void
    private let decodeQueue = DispatchQueue(label: "OmiBench.decode", qos: .utility)
    private var central: CBCentralManager?
    private var nearby = [UUID: CBPeripheral]()
    private var peer: CBPeripheral?
    private var control, stream, usage: CBCharacteristic?
    private var chargingCharacteristic, muteCharacteristic, batteryCharacteristic: CBCharacteristic?
    private var gestureCharacteristic: CBCharacteristic?
    private var tapSequence = PendantTapSequence()
    private var firstPress: PendantBookmark?
    private var tapTimeout: DispatchWorkItem?
    private var hapticCharacteristic: CBCharacteristic?
    private var pendingPulse: DispatchWorkItem?
    private var awaitingPulseAck: PendantPulsePattern?
    private var stageAfterMute: PendantPulsePattern?
    private var motorReadyAt: TimeInterval = 0
    private var pulseSequence: (pattern: PendantPulsePattern, sent: Int)?
    private var lostPendant: UUID?
    private var nextBatteryRead = Date.distantPast
    private var nextChargingRead = Date.distantPast
    private var codec: UInt8?
    private var model, firmware, hardware: String?
    @Published private var info: RingInfo?
    @Published private var batchPercent = 0

    // Automatic import leaves copied records on the pendant. Count only the
    // still available range after the saved cursor, excluding the opt-in record.
    var pendingRecords: UInt64? {
        guard connected, verified, automatic, let info, let cursor,
              cursor.device == peer?.identifier, cursor.ring == info.ring else { return nil }
        return cursor.pendingRecords(in: info)
    }

    var macPendantStatus: MacPendantStatus {
        let available = connected && verified
        let free = available ? info.map { 100 - Int(100 * ($0.write - $0.read) / UInt64($0.capacity)) } : nil
        return MacPendantStatus(charge: available ? charge : nil, charging: available ? charging : nil,
                                connected: available, freePercent: free, pending: pendingRecords,
                                releaseEnabled: releaseBackedUp)
    }

    private func pendingRecords(for span: TimelineSpan, overlapping batch: RingRead? = nil) -> UInt64 {
        guard let cursor, let info, automatic, verified, connected,
              cursor.device == peer?.identifier else { return 0 }
        return cursor.pendingRecords(in: info, for: span, overlapping: batch)
    }

    func awaitingImport(for span: TimelineSpan) -> Bool {
        pendingRecords(for: span) > 0
    }

    // Show the current transfer only for gaps it can help fill.
    func importPercent(for span: TimelineSpan) -> Int? {
        guard case .automaticRead = step, let range,
              pendingRecords(for: span, overlapping: range) > 0 else { return nil }
        return batchPercent
    }

    // A person-initiated catch-up has a fixed end. New audio arriving during
    // the job cannot turn it into an indefinite background recording session.
    struct CatchUp {
        let device: UUID
        let ring: UInt64
        let head: UInt64
        let dropped: UInt64
        let records: UInt64
    }

    var catchUpSnapshot: CatchUp? {
        guard let info, let cursor, let count = pendingRecords, count > 0 else { return nil }
        return CatchUp(device: cursor.device, ring: info.ring, head: info.write,
                       dropped: info.dropped, records: count)
    }

    func remaining(in snapshot: CatchUp) -> UInt64? {
        guard let info, let cursor, automatic, verified, connected,
              cursor.device == snapshot.device, peer?.identifier == snapshot.device,
              info.ring == snapshot.ring, info.dropped == snapshot.dropped, info.write >= snapshot.head
        else { return nil }
        return cursor.pendingRecords(in: info, through: snapshot.head)
    }
    private var tested = [UUID: UInt64]()
    private var timeout, poll, autoStop: DispatchWorkItem?
    private var scanTimer: DispatchWorkItem?
    private var grantAttempts = 0
    private var testing = false
    private var testHead: UInt64?
    private var live = LivePackets()
    private var log = LiveLog()
    private var session = UUID()
    private var range: RingRead?
    private var limit: UInt64 = 0
    private var awaiting: UInt64?
    private var candidates = [URL]()
    private var traffic = CompetingTraffic()
    private var reportedBusy = false
    private let competingWarning = "Waiting for queued Bluetooth packets to clear. Import resumes after 15 seconds of quiet."

    private enum Step {
        case idle, inspect, start, enable, live, stopping, testInfo, testRead
        case drainInfo, read, verify(URL), advance, reconcile
        case arm, automaticInfo, automaticRead, automaticVerify(Data)
        case releasePlan, releaseVerify(RingInfo, BackedUpPrefix), releaseAdvance, releaseReconcile
        case historyRead, historyVerify(Data)
        case actionInfo, actionRead, actionVerify(Data)
    }
    private var step = Step.idle

    #if DEBUG
    private var events = [String]()
    private var infoCount = 0, passCount = 0, windowCount = 0, recordCount = 0, failures = 0, disconnects = 0
    private var foregroundRecords = 0, backgroundRecords = 0
    private var latestRecords = 0
    private var lastInfo: RingInfo?
    private var written: UInt64 = 0, droppedCount: UInt64 = 0, skippedCount: UInt64 = 0, ringChanges = 0
    private var ignored = 0
    private var muteStarted = 0.0
    private var muteMilliseconds = 0, resumeMilliseconds = 0
    private var qaDevice: UUID?
    private var qaArming = false
    private let started = ProcessInfo.processInfo.systemUptime
    #endif

    // Only fixed labels, counts, protocol statuses and elapsed times enter the marker.
    // Never stringify a BLE object, payload, error, device or ring identifier.
    private func trace(_ event: String) {
        #if DEBUG
        let elapsed = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
        let phase: String
        switch step {
        case .idle: phase = "idle"
        case .inspect: phase = "inspect"
        case .arm: phase = "arm"
        case .automaticInfo: phase = "autoInfo"
        case .automaticRead: phase = "autoRead"
        case .automaticVerify: phase = "autoVerify"
        default: phase = "manual"
        }
        events.append("\(elapsed) \(phase) \(event)")
        if events.count > 80 { events.removeFirst() }
        let header = "uptime=\(elapsed) automatic=\(automatic ? 1 : 0) manual=\(!automatic && (capturing || draining) ? 1 : 0) " +
            "info=\(infoCount) passes=\(passCount) windows=\(windowCount) records=\(recordCount) " +
            "foregroundRecords=\(foregroundRecords) backgroundRecords=\(backgroundRecords) " +
            "backlog=\(pendingRecords.map(String.init) ?? "unknown") latestRecords=\(latestRecords) " +
            "failures=\(failures) disconnects=\(disconnects) written=\(written) dropped=\(droppedCount) " +
            "skipped=\(skippedCount) ringChanges=\(ringChanges) ignored=\(ignored) " +
            "charging=\(charging.map { $0 ? 1 : 0 } ?? 2) muted=\(muted.map { $0 ? 1 : 0 } ?? 2) " +
            "chargingNotify=\(chargingCharacteristic?.isNotifying == true ? 1 : 0) " +
            "batteryNotify=\(batteryCharacteristic?.isNotifying == true ? 1 : 0) " +
            "buttonNotify=\(gestureCharacteristic?.isNotifying == true ? 1 : 0) " +
            "releaseAvailable=\(canEnableRelease ? 1 : 0) releaseEnabled=\(releaseBackedUp ? 1 : 0) " +
            "muteMs=\(muteMilliseconds) resumeMs=\(resumeMilliseconds)"
        let file = URL.documentsDirectory.appendingPathComponent("ble-qa.txt")
        try? ([header] + events).joined(separator: "\n").appending("\n").write(to: file, atomically: true, encoding: .utf8)
        #endif
    }

    init(spool root: URL, library: RecordingStore, onRecording: @escaping (URL, URL) -> Void) {
        self.onRecording = onRecording
        self.library = library
        syncLog = SyncLog(root: library.root)
        spool = try? Spool(root)
        super.init()
        guard let spool else { warning = "Local pendant storage unavailable."; return }
        #if DEBUG
        // The launch request only applies to a saved, unpaused selection that
        // predates this launch. Never infer authorization from migrated receipts.
        if CommandLine.arguments.contains("--qa-import") { qaDevice = preference.automatic }
        #endif
        do { try preference.migrate(spool) }
        catch { warning = "Could not verify the previous pendant. Select it again." }
        remembered = preference.id
        do {
            if let saved = try spool.loadCursor(), saved.device == preference.automatic {
                cursor = saved
                automatic = true
            }
        } catch { warning = "Could not restore automatic import. Enable it again." }
        if let cursor, let stored = try? spool.loadRelease(), stored.matches(cursor) {
            release = stored
            releaseStatus = "Waiting to check the oldest pendant audio."
        }
        // Snapshot the IDs before BLE can start another session. Recovery must
        // never render the first part of an active transfer as a finished clip.
        let recovery = Result { try spool.sessions() }
        // iOS can relaunch us for a pending connection before a scene becomes active.
        if automatic { startCentral() }
        trace("started")
        #if DEBUG
        if CommandLine.arguments.contains("--qa-import") {
            if automatic {
                qaDevice = nil
                trace("qaAlreadyEnabled")
            } else {
                trace(qaDevice == nil ? "qaNoSavedDevice" : "qaPending")
            }
        }
        #endif
        // Compare old files off the live decoding queue. A large library can
        // otherwise delay the first new clip and its backup for minutes.
        DispatchQueue.global(qos: .utility).async { [weak self, library] in
            do {
                let sessions = try recovery.get()
                let committed = Set(try library.children(library.root).compactMap { UUID(uuidString: $0.lastPathComponent) })
                for id in sessions where !committed.contains(id) {
                    self?.render(id)
                }
                for id in sessions where committed.contains(id) && library.needsPendantRecovery(id, spool: spool) {
                    self?.render(id)
                }
            } catch {
                DispatchQueue.main.async { self?.warning = error.localizedDescription }
            }
        }
    }

    func stopDiscovery() {
        guard choosing else { return }
        choosing = false
        scanTimer?.cancel()
        if central?.isScanning == true { central?.stopScan() }
        devices.removeAll()
        nearby.removeAll()
        status = "Ready to scan"
    }

    private func startCentral() {
        central = CBCentralManager(delegate: self, queue: .main, options: [
            CBCentralManagerOptionRestoreIdentifierKey: "local.omibench.pendant"
        ])
    }

    func setForeground(_ active: Bool) {
        foreground = active
        if active {
            if !requestedNotifications {
                requestedNotifications = true
                let center = UNUserNotificationCenter.current()
                center.delegate = self
                let action = UNNotificationAction(identifier: "acknowledge", title: "Acknowledge", options: [])
                center.setNotificationCategories([UNNotificationCategory(identifier: Self.storageNotice,
                                                                           actions: [action], intentIdentifiers: [])])
                center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
            retriedBackgroundConnection = false
            scheduleFullAlert()
            scheduleBatteryAlert()
            if catchUpHead == nil { finishBackgroundSync(success: false) }
            refreshPower(force: true)
            if !mutePending { readMute() }
            retry?.cancel()
            retry = nil
            resumeIfNeeded()
            if verified, case .idle = step { refreshLater(after: 0) }
        } else {
            poll?.cancel()
            if backgroundWaiter == nil {
                quietRetry?.cancel()
                quietRetry = nil
            }
            let reconnect = retry != nil && automatic
            retry?.cancel()
            retry = nil
            if reconnect { resumeIfNeeded() }
            // Finish a durable in-flight window when the scene goes away.
            // A Bluetooth wake alone gets a much shorter budget than a task.
            if draining, automatic, backgroundWaiter == nil, handoffDeadline == nil {
                batchDeadline = min(batchDeadline, Date().addingTimeInterval(6))
                remainingWindows = min(remainingWindows, 2)
            }
            stopDiscovery()
            if !automatic, central?.isScanning == true { central?.stopScan() }
        }
    }

    func resumeIfNeeded() {
        guard foreground || automatic, preference.automatic != nil,
              peer == nil, !choosing, retry == nil else { return }
        guard let central else {
            startCentral()
            return
        }
        guard central.state == .poweredOn, let id = preference.automatic else { return }
        waiting = true
        if let device = central.retrievePeripherals(withIdentifiers: [id]).first {
            nearby[id] = device
            connect(id)
        } else {
            status = "Looking for your saved pendant…"
            central.scanForPeripherals(withServices: [GATT.audio])
        }
    }

    func reconnect() {
        guard let remembered, peer == nil else { return }
        preference.remember(remembered)
        retry?.cancel()
        retry = nil
        resumeIfNeeded()
    }

    func forget() {
        disconnect()
        preference.forget()
        remembered = nil
        devices.removeAll()
        nearby.removeAll()
        tested.removeAll()
        status = "Ready to scan"
    }

    private func retryConnection() {
        guard preference.automatic != nil else { return }
        status = "Waiting for your pendant…"
        retry?.cancel()
        guard foreground else { return }
        let task = DispatchWorkItem { [weak self] in
            self?.retry = nil
            self?.resumeIfNeeded()
        }
        retry = task
        DispatchQueue.main.asyncAfter(deadline: .now() + retryDelay, execute: task)
        retryDelay = min(30, retryDelay * 2)
    }

    private func saveVerifiedPeer() {
        guard let peer, codec == 21, info != nil, stream != nil, usage != nil, control?.isNotifying == true else { return }
        if preference.id != peer.identifier {
            preference.remember(peer.identifier)
            remembered = peer.identifier
        }
        let firstVerification = !verified
        if firstVerification { verified = true }
        confirmReconnectionIfReady()
        retryDelay = 2
        // A real connection event may wake the app. Check once, without
        // scheduling a timer to poll an idle pendant in the background.
        if automatic && (backgroundWaiter != nil || (!foreground && firstVerification)) {
            syncNow()
        }
        #if DEBUG
        if firstVerification {
            let report = URL.documentsDirectory.appendingPathComponent("connection-check.txt")
            try? ("Verified saved pendant " + String(ProcessInfo.processInfo.processIdentifier))
                .write(to: report, atomically: true, encoding: .utf8)
        }
        if let target = qaDevice, target == peer.identifier, target == preference.automatic,
           !automatic, !capturing, !draining, case .idle = step {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - started >= 15, traffic.quiet(at: now) else {
                trace("qaWaitingForQuiet")
                return
            }
            qaDevice = nil
            qaArming = true
            trace("qaArmRequested")
            setAutomatic(true)
        }
        #endif
    }

    func scan() {
        guard peer == nil else { return }
        choosing = true
        devices.removeAll()
        nearby.removeAll()
        if let central { centralManagerDidUpdateState(central) }
        else { startCentral() }
    }

    func connect(_ id: UUID) {
        guard peer == nil, let device = nearby[id] else { return }
        choosing = false
        central?.stopScan()
        scanTimer?.cancel()
        peer = device
        waiting = true
        status = remembered == id ? "Connecting to your saved pendant…" : "Connecting…"
        warning = ""
        central?.connect(device)
        if remembered != id { deadline(20) }
    }

    func disconnect() {
        lostPendant = nil
        disableAutomatic()
        preference.pause()
        choosing = false
        retry?.cancel()
        retry = nil
        scanTimer?.cancel()
        if central?.isScanning == true { central?.stopScan() }
        if let peer { central?.cancelPeripheralConnection(peer) }
        reset("Disconnected")
    }

    private func reset(_ message: String, keepWaiting: Bool = false) {
        if let actionCapture {
            onActionEnd?(actionCapture.marker.id, .failure(MacLinkError.disconnected))
            self.actionCapture = nil
        }
        actionPoll?.cancel()
        batchWindows = 1
        if draining && automatic { record(.passFailed) }
        if connected { record(.disconnected) }
        if keepWaiting {
            quietRetry?.cancel()
            quietRetry = nil
        } else {
            finishBackgroundSync(success: false)
        }
        releasePlanning?.cancel()
        releasePlanning = nil
        monitor = CaptureMonitor()
        #if DEBUG
        if qaArming {
            qaArming = false
            trace("qaArmInterrupted")
        }
        if connected { disconnects += 1 }
        #endif
        trace("reset")
        if capturing { finishLive() }
        if draining { finishDrain() }
        timeout?.cancel()
        poll?.cancel()
        autoStop?.cancel()
        peer = nil
        control = nil
        stream = nil
        usage = nil
        info = nil
        model = nil
        hardware = nil
        firmware = nil
        charge = nil
        batteryCharacteristic = nil
        nextBatteryRead = .distantPast
        nextChargingRead = .distantPast
        charging = nil
        if mutePending { muteError = "Connection interrupted. Check the microphone state after reconnecting." }
        muteTimeout?.cancel()
        mutePending = false
        muteReadPending = false
        deferredMute = nil
        nextMuteRead = .distantPast
        requestedMute = nil
        muted = nil
        muteFeedback = PendantMuteFeedback()
        chargingCharacteristic = nil
        muteCharacteristic = nil
        gestureCharacteristic = nil
        finishTapSequence()
        fullAlertTimer?.cancel()
        fullAlertTimer = nil
        fullAlertPending = false
        batteryTimer?.cancel()
        batteryTimer = nil
        batteryAlertPending = false
        batteryAlert = BatteryAlert()
        #if DEBUG
        testAlert = nil
        #endif
        cancelPulses()
        awaitingPulseAck = nil
        motorReadyAt = 0
        hapticCharacteristic = nil
        codec = nil
        step = .idle
        connected = false
        verified = false
        waiting = false
        testPassed = false
        deviceInfo = ""
        storage = ""
        status = message
        range = nil
        awaiting = nil
        testHead = nil
        testing = false
        trace("resetComplete")
    }

    private func fail(_ error: Error) {
        #if DEBUG
        failures += 1
        switch error as? RingError {
        case .unsupported: trace("unsupported")
        case .changed: trace("changed")
        case .incomplete: trace("incomplete")
        case .unverified: trace("unverified")
        case .pressure: trace("pressure")
        case .lost: trace("lost")
        case .rejected(let status): trace("rejected=\(status)")
        case nil: trace("systemError=\((error as NSError).code)")
        }
        #endif
        warning = error.localizedDescription
        if let peer { central?.cancelPeripheralConnection(peer) }
        reset("Disconnected")
        if let reason = error as? RingError, case .unsupported = reason {
            disableAutomatic()
            preference.pause()
        } else { retryConnection() }
    }

    private func deadline(_ seconds: TimeInterval = 8) {
        timeout?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.trace("timeout")
            switch self.step {
            case .advance:
                self.send(Data([0x10]), .reconcile)
            case .releaseAdvance:
                self.send(Data([0x10]), .releaseReconcile)
            case .enable where self.grantAttempts < 3:
                self.enable()
            default: self.fail(RingError.incomplete)
            }
        }
        timeout = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func send(_ data: Data, _ next: Step) {
        guard let peer, let control, control.isNotifying else { fail(RingError.unsupported); return }
        step = next
        trace("send opcode=\(data.first ?? 0) count=\(range.map { $0.end - $0.start } ?? 0)")
        deadline()
        peer.writeValue(data, for: control, type: .withResponse)
    }

    // Some firmware only supports reads. Reuse foreground storage checks
    // for reconciliation, even if a notification was missed.
    private func refreshPower(force: Bool = false) {
        guard let peer else { return }
        let now = Date()
        if let batteryCharacteristic, force || now >= nextBatteryRead {
            nextBatteryRead = now.addingTimeInterval(20)
            peer.readValue(for: batteryCharacteristic)
        }
        if let chargingCharacteristic, force || now >= nextChargingRead {
            nextChargingRead = now.addingTimeInterval(chargingCharacteristic.isNotifying ? 20 : 5)
            peer.readValue(for: chargingCharacteristic)
        }
    }

    private func monitorPower(_ characteristic: CBCharacteristic, on device: CBPeripheral) {
        if !characteristic.properties.intersection([.notify, .indicate]).isEmpty && !characteristic.isNotifying {
            device.setNotifyValue(true, for: characteristic)
        }
        device.readValue(for: characteristic)
    }

    private func showInfo() {
        var fields = [model ?? peer?.name ?? "Omi", firmware.map { "Firmware \($0)" },
                      hardware.map { "Hardware \($0)" }, charge.map { "Battery \($0)%" }]
        if let codec { fields.append(codec == 21 ? "Opus 320" : "Codec \(codec)") }
        if let info { fields.append(String(format: "Custody v1 · 0x%02X · ring %016llX", info.caps, info.ring)) }
        deviceInfo = fields.compactMap { $0 }.joined(separator: " · ")
    }

    private func refreshLater(after seconds: TimeInterval = 15) {
        poll?.cancel()
        guard foreground else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.foreground, case .idle = self.step else { return }
            if self.mutePending { self.refreshLater(); return }
            if self.automatic && Date() >= self.nextSync { self.syncNow() }
            else { self.send(Data([0x10]), .inspect) }
        }
        poll = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func checkStorage() throws {
        guard let spool, let remaining = try spool.root.resourceValues(forKeys: [.volumeAvailableCapacityKey])
                .volumeAvailableCapacity, remaining > 100_000_000 else { throw RingError.pressure }
        if remaining < 2_000_000_000 { warning = "Low iPhone storage. Check available space." }
    }

    private func ready() -> Bool {
        guard !mutePending else { return false }
        guard case .idle = step, info != nil, codec == 21, stream != nil, usage != nil,
              control?.isNotifying == true else {
            warning = "Wait for Opus and custody v1 verification."
            return false
        }
        guard !competingTraffic() else { return false }
        poll?.cancel()
        warning = ""
        return true
    }

    func startTest() { start(test: true) }
    func startCapture() { start(test: false) }

    private func start(test: Bool) {
        #if DEBUG
        qaDevice = nil
        #endif
        guard !automatic else { return }
        guard ready(), test || testPassed else { return }
        guard let info, info.hasRoomForTest else {
            warning = "Pendant nearly full. A live test could overwrite old records."
            refreshLater()
            return
        }
        do { try checkStorage() } catch { fail(error); return }
        testing = test
        if testPassed && test, let id = peer?.identifier {
            tested[id] = nil
            testPassed = false
        }
        session = UUID()
        log = LiveLog()
        live = LivePackets()
        capturing = true
        status = "Checking pendant storage…"
        send(Data([0x10]), .start)
    }

    private func enable() {
        grantAttempts += 1
        send(Data([0x14, 1, 0x0f]), .enable)
    }

    func stop() {
        if draining { disconnect(); return }
        guard capturing, case .live = step, let stream else { disconnect(); return }
        autoStop?.cancel()
        step = .stopping
        deadline()
        peer?.setNotifyValue(false, for: stream)
    }

    private func flushLive() throws {
        guard !log.packets.isEmpty else { return }
        guard let spool, let peer, let info else { throw RingError.incomplete }
        try checkStorage()
        _ = try spool.save(JSONEncoder().encode(log), device: peer.identifier, info: info, start: nil, session: session)
        log = LiveLog()
    }

    private func finishLive() {
        capturing = false
        do {
            try flushLive()
            render(session)
        } catch { warning = error.localizedDescription }
    }

    // Render delivers to the main queue. Drain both in order before asking
    // the inbox to finish its file commits.
    func waitForRendering() async {
        await withCheckedContinuation { continuation in
            decodeQueue.async {
                DispatchQueue.main.async { continuation.resume() }
            }
        }
    }

    private func render(_ id: UUID, test: Bool = false) {
        guard let spool else { return }
        decodeQueue.async { [weak self] in
            do {
                guard let url = try spool.render(id) else { throw StoreError.invalidAudio }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.onRecording(url, spool.raw(id))
                    if test, self.session == id, let device = self.peer?.identifier,
                       let info = self.info, self.testing {
                        self.tested[device] = info.ring
                        self.testPassed = true
                        self.testing = false
                        self.status = "Test matched · review the clip"
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.renderFailures += 1
                    self?.record(.saveFailed)
                    self?.warning = error.localizedDescription
                }
            }
        }
    }

    func drain() {
        guard !automatic, testPassed, ready() else { return }
        draining = true
        limit = 0
        session = UUID()
        status = "Checking offline range…"
        send(Data([0x10]), .drainInfo)
    }

    private func finishDrain() {
        draining = false
        candidates.removeAll()
        range = nil
        awaiting = nil
        if savedRecords > 0 {
            record(.recordsSaved, records: savedRecords)
            savedRecords = 0
        }
        if let spool, spool.store.files.fileExists(atPath: spool.raw(session).path) {
            render(session)
            if automatic { onImportComplete?() }
        }
    }

    func setAutomatic(_ enabled: Bool) {
        #if DEBUG
        qaDevice = nil
        #endif
        guard enabled else {
            disableAutomatic()
            pauseSync()
            return
        }
        guard !automatic, ready() else { return }
        status = "Setting the start of automatic import…"
        send(Data([0x10]), .arm)
    }

    func setReleaseBackedUp(_ enabled: Bool) {
        guard let spool else { return }
        if enabled {
            guard release == nil, canEnableRelease, let cursor else { return }
            let permission = ReleaseAuthorization(cursor: cursor)
            do {
                try spool.saveRelease(permission)
                release = permission
                // A transfer already in progress finishes before the next check.
                releaseStatus = "Waiting to check the oldest pendant audio."
                nextReleaseCheck = .distantPast
                syncNow()
            } catch { releaseStatus = "Could not save permission to free pendant space." }
        } else {
            releasePlanning?.cancel()
            releasePlanning = nil
            switch step {
            case .releasePlan, .releaseVerify, .releaseAdvance, .releaseReconcile, .historyRead, .historyVerify:
                pauseSync()
            default: break
            }
            do {
                try spool.saveRelease(nil)
                release = nil
                releaseStatus = ""
            } catch {
                // A failed revocation must not silently re-arm after launch.
                preference.pause()
                automatic = false
                warning = "Could not remove release permission. Automatic import is paused."
            }
        }
    }

    private func disableAutomatic() {
        if automatic && draining { record(.passFailed) }
        finishBackgroundSync(success: false)
        setReleaseBackedUp(false)
        monitor = CaptureMonitor()
        #if DEBUG
        if qaDevice != nil || qaArming { trace("qaCancelled") }
        qaDevice = nil
        qaArming = false
        #endif
        automatic = false
        cursor = nil
        nextSync = .distantPast
        if connected { status = "Automatic import off" }
        do { try spool?.clearCursor() }
        catch { warning = "Could not remove the automatic import setting." }
    }

    // Reserve only a transfer already on the wire, before the scene goes away.
    // A foreground handoff never initiates a fresh pass or extends its snapshot.
    func startHandoff(maxSeconds: TimeInterval = 12) -> Bool {
        guard foreground, automatic, draining, backgroundWaiter == nil, maxSeconds > 0 else { return false }
        switch step {
        case .automaticInfo, .automaticRead, .automaticVerify:
            let deadline = Date().addingTimeInterval(min(12, maxSeconds))
            handoffDeadline = deadline
            batchDeadline = min(batchDeadline, deadline)
            trace("handoffReserved")
            return true
        default: return false
        }
    }

    @MainActor @discardableResult
    func finishActivePassInBackground(maxSeconds: TimeInterval = 12) async -> Bool {
        guard !foreground, let handoffDeadline, draining, automatic, backgroundWaiter == nil,
              !Task.isCancelled else { return false }
        let remaining = min(maxSeconds, handoffDeadline.timeIntervalSinceNow)
        guard remaining > 0 else { pauseSync(); return false }
        return await waitForPass(maxSeconds: remaining, handoff: true)
    }

    /// One scheduled pass, including time for a pending connection. BLE
    /// callbacks resolve the waiter directly instead of polling the radio.
    @MainActor @discardableResult
    func syncInBackground(maxSeconds: TimeInterval = 35) async -> Bool {
        guard !foreground, automatic, backgroundWaiter == nil, !Task.isCancelled, maxSeconds > 0 else { return false }
        return await waitForPass(maxSeconds: maxSeconds, handoff: false)
    }

    @MainActor func continueImport(_ snapshot: CatchUp) async -> Bool {
        guard let remaining = remaining(in: snapshot), remaining > 0,
              backgroundWaiter == nil, !Task.isCancelled else { return false }
        catchUpHead = snapshot.head
        return await waitForPass(maxSeconds: 90, handoff: false)
    }

    @MainActor private func waitForPass(maxSeconds: TimeInterval, handoff: Bool) async -> Bool {
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                backgroundPassID = id
                backgroundWaiter = continuation
                backgroundDeadline = Date().addingTimeInterval(maxSeconds)
                if peer == nil || !connected { retriedBackgroundConnection = false }
                let timeout = DispatchWorkItem { [weak self] in
                    self?.cancelPass(id)
                }
                backgroundTimeout = timeout
                DispatchQueue.main.asyncAfter(deadline: .now() + maxSeconds, execute: timeout)
                if handoff { return }
                resumeIfNeeded()
                switch step {
                case .automaticRead, .automaticVerify:
                    // A connection wake can already have a READ on the wire.
                    // Extend this pass without issuing a second command or moving its cursor.
                    if let info, let cursor { planPass(info, cursor: cursor, inFlight: true) }
                case .idle where verified:
                    syncNow()
                default: break
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelPass(id) }
        }
    }

    private func cancelPass(_ id: UUID) {
        guard backgroundPassID == id else { return }
        if !foreground { pauseSync() }
        else { finishBackgroundSync(success: false) }
    }

    // Hand a short Bluetooth wake to a scheduled task without cancelling
    // the peripheral or discarding the READ already on the wire.
    func yieldShortPass() {
        guard catchUpHead == nil else { return }
        finishBackgroundSync(success: false)
    }

    private func finishBackgroundSync(success: Bool) {
        backgroundPassID = nil
        handoffDeadline = nil
        quietRetry?.cancel()
        quietRetry = nil
        backgroundTimeout?.cancel()
        backgroundTimeout = nil
        backgroundDeadline = .distantFuture
        catchUpHead = nil
        let waiter = backgroundWaiter
        backgroundWaiter = nil
        waiter?.resume(returning: success)
    }

    func syncNow() {
        if actionCapture != nil { startActionRead(); return }
        guard automatic, connected, !mutePending, case .idle = step, codec == 21, stream != nil, usage != nil,
              control?.isNotifying == true, cursor?.device == peer?.identifier else { return }
        if competingTraffic() {
            waitForQuiet()
            return
        }
        quietRetry?.cancel()
        quietRetry = nil
        poll?.cancel()
        session = UUID()
        draining = true
        record(.passStarted)
        status = "Checking for new audio…"
        send(Data([0x10]), .automaticInfo)
    }

    private func waitForQuiet() {
        guard foreground || backgroundWaiter != nil, quietRetry == nil else { return }
        let delay = traffic.remainingQuietTime(at: ProcessInfo.processInfo.systemUptime)
        guard delay + 2 < backgroundDeadline.timeIntervalSinceNow else {
            finishBackgroundSync(success: false)
            return
        }
        // A burst can outlast the first retry. Recheck the actual quiet interval
        // when this fires, without scheduling a timer for each notification.
        let retry = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.quietRetry = nil
            self.syncNow()
        }
        quietRetry = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: retry)
    }

    func pauseSync() {
        finishBackgroundSync(success: false)
        switch step {
        case .arm, .automaticInfo, .automaticRead, .automaticVerify,
             .releasePlan, .releaseVerify, .releaseAdvance, .releaseReconcile, .historyRead, .historyVerify:
            if let peer { central?.cancelPeripheralConnection(peer) }
            connectionLost("Automatic import paused")
        default: break
        }
    }

    private func planPass(_ current: RingInfo, cursor: AutomaticCursor, inFlight: Bool = false) {
        let pass = AutomaticPass(now: Date(), foreground: foreground || handoffDeadline != nil,
                                 scheduledUntil: backgroundWaiter == nil || handoffDeadline != nil ? nil : backgroundDeadline,
                                 next: cursor.next, write: current.write, through: catchUpHead)
        remainingWindows = pass.windows - (inFlight ? range?.windowCount ?? 1 : 0)
        if !inFlight {
            clipWindows = 0
            clipEnd = nil
            shouldSampleLatest = pass.windows > 2 && handoffDeadline == nil
            samplingLatest = false
        }
        limit = pass.limit
        batchDeadline = min(pass.deadline, handoffDeadline ?? .distantFuture)
    }

    private func nextAutomaticRead(_ current: RingInfo) throws {
        if actionCapture != nil {
            finishDrain()
            step = .idle
            startActionRead()
            return
        }
        guard let peer, let spool, var cursor, automatic else { throw RingError.changed }
        if cursor.next > current.write && cursor.next - current.write > 1 { trace("cursorAhead") }
        let budget = min(remainingWindows, AutomaticPass.windowsPerClip - clipWindows)
        let width = handoffDeadline != nil || (!foreground && backgroundWaiter == nil) ? 1 : batchWindows
        let count = UInt64(max(1, min(budget, width))) * RingRead.window
        let read = try cursor.read(device: peer.identifier, info: current, limit: limit, maxRecords: count)
        if cursor != self.cursor {
            #if DEBUG
            let skipped = cursor.skipped - (self.cursor?.skipped ?? 0)
            skippedCount += skipped
            trace("gap skipped=\(skipped)")
            #endif
            // A gap splits the clip so its packet sequence stays contiguous.
            if spool.store.files.fileExists(atPath: spool.raw(session).path) {
                render(session)
                session = UUID()
            }
            try spool.saveCursor(cursor)
            self.cursor = cursor
        }
        if cursor.skipped > 0 { warning = "\(cursor.skipped) records were no longer available before import." }
        guard var read, remainingWindows > 0, Date() < batchDeadline else {
            finishAutomatic(current)
            return
        }
        try checkStorage()
        // Make progress on the oldest missing audio before sampling the live
        // end. Each pass can take only one sample, followed by FIFO again.
        samplingLatest = false
        if shouldSampleLatest, clipWindows >= 2, handoffDeadline == nil, catchUpHead == nil {
            shouldSampleLatest = false
            if let latest = try cursor.latestRead(device: peer.identifier, info: current) {
                read = latest
                samplingLatest = true
            }
        }
        if clipWindows == AutomaticPass.windowsPerClip || (clipEnd != nil && clipEnd != read.start) {
            // A session must contain only contiguous packets, including after
            // jumping to the newest sample and back to the FIFO frontier.
            finishDrain()
            session = UUID()
            draining = true
            clipWindows = 0
        }
        remainingWindows -= read.windowCount
        clipWindows += read.windowCount
        clipEnd = read.end
        range = read
        batchPercent = 0
        status = "Importing new audio…"
        send(read.command, .automaticRead)
    }

    private func finishAutomatic(_ current: RingInfo) {
        guard let cursor else { fail(RingError.changed); return }
        retriedBackgroundConnection = false
        #if DEBUG
        passCount += 1
        #endif
        trace("passComplete")
        finishDrain()
        record(.passFinished)
        step = .idle
        status = "Automatic import on"
        let backlog = cursor.pendingRecords(in: current) ?? 0
        let delay = AutomaticPass.retryDelay(backlog: backlog, madeProgress: clipWindows > 0)
        nextSync = Date().addingTimeInterval(delay)
        // The final verified read can be the first caught-up observation.
        // Recheck after the transport's idle flush when ending capture.
        let caughtUp = cursor.next == current.write
        observeCapture(current)
        finishBackgroundSync(success: true)
        refreshLater(after: caughtUp && muted == true ? 3 : min(delay, 15))
    }

    private func shouldCheckHistory(_ current: RingInfo, cursor: AutomaticCursor) -> Bool {
        guard let release, release.pending == nil, automatic, verified, release.matches(cursor),
              cursor.device == peer?.identifier, current.ring == cursor.ring,
              ReleaseSchedule.shouldPlan(now: Date(), nextCheck: nextReleaseCheck, read: current.read,
                                         write: current.write, cursor: cursor.next, remainingWindows: remainingWindows,
                                         deadline: batchDeadline, foreground: foreground,
                                         handoff: handoffDeadline != nil || catchUpHead != nil),
              foreground || backgroundWaiter != nil else { return false }
        if library.selectedFolderName == nil {
            releaseStatus = "Waiting for iCloud copies to be enabled."
            return false
        }
        return !competingTraffic()
    }

    private func checkHistory(_ current: RingInfo, through frontier: UInt64) {
        guard let spool, let device = peer?.identifier else { fail(RingError.changed); return }
        record(.backupCheck, head: current.read)
        step = .releasePlan
        releaseStatus = "Checking the oldest saved audio…"
        // Avoid rescanning the library on every pass while an upload is pending.
        nextReleaseCheck = Date().addingTimeInterval(20)
        // A slow provider must leave time for the first import in this pass.
        let planningTimeout = DispatchWorkItem { [weak self, session] in
            guard let self, self.session == session, case .releasePlan = self.step else { return }
            self.releasePlanning?.cancel()
            self.releasePlanning = nil
            self.releaseStatus = "Checking backups took too long. Imports continue and the check will retry."
            self.trace("backupTimeout")
            self.record(.backupTimeout, head: current.read)
            self.resumeImport(current)
        }
        timeout = planningTimeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: planningTimeout)
        releasePlanning = Task.detached(priority: .utility) { [weak self, library, session, releaseCatalog] in
            let result = Result {
                try BackedUpPrefix.plan(spool: spool, store: library, device: device, info: current,
                                        through: frontier, catalog: releaseCatalog)
            }
            guard !Task.isCancelled else { return }
            await self?.receiveReleasePlan(result, session: session, device: device, current: current)
        }
    }

    @MainActor private func receiveReleasePlan(_ result: Result<BackedUpPrefix, Error>, session: UUID,
                                                device: UUID, current: RingInfo) {
        guard self.session == session, case .releasePlan = step else { return }
        timeout?.cancel()
        releasePlanning = nil
        guard release != nil, automatic, verified, peer?.identifier == device,
              foreground || backgroundWaiter != nil, Date() < batchDeadline, !competingTraffic() else {
            finishAutomatic(current)
            return
        }
        switch result {
        case .failure(let error):
            trace("backupError \((error as NSError).domain) \((error as NSError).code)")
            record((error as? StoreError) == .conflict ? .backupMismatch : .backupWaiting, head: current.read)
            releaseStatus = "Waiting for a matching iCloud backup."
            resumeImport(current)
        case .success(let plan):
            if plan.end > current.read || plan.prefetch != nil {
                send(Data([0x10]), .releaseVerify(current, plan))
            } else {
                record(.backupWaiting, head: current.read)
                releaseStatus = "Waiting for \(plan.waitingFor ?? "iCloud confirmation")."
                trace("backupWaiting \(plan.waitingFor ?? "unknown")")
                resumeImport(current)
            }
        }
    }

    private func applyHistory(_ plan: BackedUpPrefix, planned: RingInfo, fresh: RingInfo) throws {
        guard let spool, let cursor, var release, release.matches(cursor), automatic, verified,
              peer?.identifier == cursor.device, fresh.ring == cursor.ring,
              planned.read == fresh.read, planned.dropped == fresh.dropped, fresh.write >= planned.write,
              foreground || backgroundWaiter != nil, !competingTraffic(),
              library.selectedFolderName != nil, (try? plan.matchesFolder(library)) == true,
              Date() < min(batchDeadline, backgroundDeadline) else {
            releaseStatus = "Storage or connection changed. Waiting to check again."
            resumeImport(fresh)
            return
        }
        if plan.end > fresh.read {
            let command = try release.prepare(through: plan.end, planned: planned, fresh: fresh, cursor: cursor)
            try spool.saveRelease(release)
            self.release = release
            releaseStatus = "Freeing verified pendant space…"
            record(.releaseRequested, records: Int(plan.end - fresh.read), head: fresh.read)
            send(command, .releaseAdvance)
        } else if let gap = plan.prefetch {
            guard gap.lowerBound >= fresh.read, gap.upperBound <= min(planned.write, cursor.next) else {
                throw RingError.changed
            }
            try readHistory(gap, info: fresh)
        } else { resumeImport(fresh) }
    }

    private func readHistory(_ gap: Range<UInt64>, info: RingInfo) throws {
        guard let cursor, let release, release.matches(cursor), automatic, verified,
              peer?.identifier == cursor.device, info.ring == cursor.ring,
              foreground || backgroundWaiter != nil, library.selectedFolderName != nil,
              !competingTraffic(), remainingWindows > 0, Date() < batchDeadline else {
            finishAutomatic(info)
            return
        }
        try checkStorage()
        // Leave room for sequential reads and a fresh sample. Never read through
        // an existing session, even if its iCloud upload is still pending.
        let reserve = cursor.next < info.write ? 3 : 0
        let windows = min(4, remainingWindows - reserve)
        guard windows > 0 else { resumeImport(info); return }
        let count = min(UInt64(windows) * RingRead.window, gap.upperBound - gap.lowerBound)
        let read = try RingRead.batch(start: gap.lowerBound, end: gap.lowerBound + count)
        range = read
        remainingWindows -= read.windowCount
        releaseStatus = "Backing up older audio before freeing space…"
        send(read.command, .historyRead)
    }

    private func reconcileRelease(_ current: RingInfo) throws {
        guard var release, let spool, let cursor, release.matches(cursor),
              peer?.identifier == cursor.device else { throw RingError.changed }
        let count = release.pending?.count ?? 0
        do { try release.reconcile(current) }
        catch {
            record(.releaseFailed)
            setReleaseBackedUp(false)
            warning = "Could not confirm the pendant read head. Automatic release is off."
            throw error
        }
        try spool.saveRelease(release)
        self.release = release
        record(.releaseVerified, records: count, head: current.read)
        releaseStatus = "Freed up \(count.formatted()) records"
        releaseTime = Date()
        nextReleaseCheck = .distantPast
    }

    private func resumeImport(_ current: RingInfo) {
        guard foreground || backgroundWaiter != nil, !competingTraffic() else {
            finishAutomatic(current)
            return
        }
        do { try nextAutomaticRead(current) }
        catch { fail(error) }
    }

    private func nextRead(_ info: RingInfo) throws {
        guard let spool, let peer else { throw RingError.incomplete }
        if info.read >= limit {
            finishDrain()
            step = .idle
            status = "Offline transfer complete"
            refreshLater()
            return
        }
        try checkStorage()
        status = "Transferring · \(limit - info.read) records left"
        for url in candidates {
            if let command = try? spool.advance(url, device: peer.identifier, info: info, limit: limit) {
                awaiting = command.number(at: 9)
                send(command, .advance)
                return
            }
        }
        try request(start: info.read, count: min(RingRead.window, limit - info.read), test: false)
    }

    private func request(start: UInt64, count: UInt64, test: Bool) throws {
        let read = try RingRead(start: start, end: start + count)
        range = read
        send(read.command, test ? .testRead : .read)
    }

    private func observeCapture(_ current: RingInfo) {
        guard verified, automatic, !mutePending, !muteReadPending, !competingTraffic() else {
            monitor = CaptureMonitor()
            return
        }
        if let check = monitor.observe(current, cursor: cursor, muted: muted,
                                       time: Date(), uptime: ProcessInfo.processInfo.systemUptime) {
            onCaptureCheck?(check)
        }
    }

    private func receivedInfo(_ bytes: Data) throws {
        if bytes.count != 41 { trace("badInfoLength=\(bytes.count)") }
        let current = try RingInfo(bytes)
        #if DEBUG
        let pressure = "read=\(current.read) write=\(current.write) capacity=\(current.capacity) dropped=\(current.dropped)"
        try? pressure.write(to: URL.documentsDirectory.appendingPathComponent("ring-pressure.txt"),
                            atomically: true, encoding: .utf8)
        infoCount += 1
        let available = cursor?.pendingRecords(in: current) ?? 0
        let sameRing = lastInfo.map { current.ring == $0.ring } ?? true
        let sameScope = cursor.map { current.ring == $0.ring } ?? true
        let priorSample = sameRing ? lastInfo : nil
        let writerDelta = priorSample.map { current.write - min($0.write, current.write) } ?? 0
        let dropDelta = priorSample.map { current.dropped - min($0.dropped, current.dropped) } ?? 0
        let readerDelta = priorSample.map { current.read - min($0.read, current.read) } ?? 0
        let regressed = priorSample.map { current.write < $0.write || current.read < $0.read } ?? false
        if !sameRing { ringChanges += 1 }
        written += writerDelta
        droppedCount += dropDelta
        lastInfo = current
        let inRange = range.map { current.read <= $0.start && current.write >= $0.end } ?? true
        trace("info pending=\(available) sameRing=\(sameRing) scope=\(sameScope) rangeValid=\(inRange) " +
              "written=\(writerDelta) released=\(readerDelta) dropped=\(dropDelta) regressed=\(regressed)")
        #endif
        if let cursor, cursor.ring != current.ring {
            disableAutomatic()
            warning = "Pendant ring changed. Enable automatic import again."
        }
        guard let peer, info == nil || info?.ring == current.ring else {
            trace("connectionRingChanged")
            throw RingError.changed
        }
        let previous = info
        info = current
        if foreground { refreshPower() }
        testPassed = tested[peer.identifier] == current.ring
        showInfo()
        storage = current.usage
        observeFullStorage(current, device: peer.identifier)
        if current.write - current.read >= UInt64(current.capacity) * 8 / 10 {
            warning = "Pendant nearly full. Oldest recordings may be overwritten."
        }
        if let previous, current.dropped != previous.dropped {
            warning = "Pendant lost records. Check the dropped count."
            // A full ring can drop older, unrelated records during a read.
            // Automatic import verifies the exact range again before saving.
            if (draining && !automatic) || testing {
                trace("manualDrop")
                throw RingError.changed
            }
        }
        timeout?.cancel()
        switch step {
        case .inspect:
            step = .idle
            if actionCapture != nil { startActionRead(); return }
            observeCapture(current)
            if !mutePending { readMute() }
            status = codec == 21 ? (automatic ? "Automatic import on" : "Connected") : "Checking codec…"
            refreshLater()
            if foreground, automatic, Date() >= nextSync { syncNow() }
        case .arm:
            guard let spool, preference.automatic == peer.identifier else { throw RingError.changed }
            #if DEBUG
            if qaArming && !traffic.quiet(at: ProcessInfo.processInfo.systemUptime) {
                qaArming = false
                trace("qaArmInterruptedByTraffic")
                step = .idle
                status = "Connected"
                refreshLater()
                return
            }
            #endif
            let cursor = try AutomaticCursor(device: peer.identifier, info: current)
            try spool.saveCursor(cursor)
            self.cursor = cursor
            automatic = true
            nextSync = Date().addingTimeInterval(60)
            #if DEBUG
            if qaArming {
                qaArming = false
                nextSync = Date().addingTimeInterval(15)
                trace("qaArmed")
            }
            #endif
            status = "Automatic import on"
            step = .idle
            refreshLater()
        case .automaticInfo:
            guard let cursor else { throw RingError.changed }
            if actionCapture != nil {
                finishDrain()
                step = .idle
                startActionRead()
                return
            }
            // Automatic imports bypass .inspect. Read the pendant's own
            // microphone state even during a continuous backlog.
            if foreground && !mutePending && Date() >= nextMuteRead { readMute() }
            if competingTraffic() {
                // Unsolicited packets can arrive after INFO was sent. Verify
                // the ring again after the burst has ended before issuing READ.
                draining = false
                step = .idle
                record(.passFailed)
                waitForQuiet()
                return
            }
            if release?.pending != nil { try reconcileRelease(current) }
            planPass(current, cursor: cursor)
            if shouldCheckHistory(current, cursor: cursor) {
                checkHistory(current, through: cursor.next)
            } else {
                try nextAutomaticRead(current)
            }
        case .actionInfo:
            try readAction(current)
        case .actionVerify(let data):
            guard let range else { throw RingError.changed }
            try actionCapture?.append(data, range: range, info: current)
            self.range = nil
            try readAction(current)
        case .automaticVerify(let data):
            guard automatic, let spool, let range, var cursor, cursor.device == peer.identifier,
                  current.read <= range.start, current.write >= range.end else {
                trace("automaticScopeOrRangeChanged")
                throw RingError.changed
            }
            // Do not attribute a batch to a ring until a fresh INFO confirms it.
            trace("save")
            do {
                try spool.saveBatch(data, cursor: &cursor, info: current, range: range,
                                    session: session, latest: samplingLatest)
            } catch {
                record(.saveFailed)
                // A retry on the same connection needs the same recovery as a relaunch.
                do {
                    guard let saved = try spool.loadCursor(), saved.device == peer.identifier else {
                        throw RingError.changed
                    }
                    self.cursor = saved
                } catch {
                    automatic = false
                    self.cursor = nil
                    throw error
                }
                throw error
            }
            savedRecords += Int(range.end - range.start)
            if !samplingLatest, range.windowCount >= batchWindows {
                batchWindows = min(batchWindows * 2, 8)
            }
            #if DEBUG
            windowCount += range.windowCount
            recordCount += Int(range.end - range.start)
            if foreground { foregroundRecords += Int(range.end - range.start) }
            else { backgroundRecords += Int(range.end - range.start) }
            if samplingLatest { latestRecords += Int(range.end - range.start) }
            #endif
            self.cursor = cursor
            if samplingLatest { record(.latestSaved, records: Int(range.end - range.start)) }
            trace("saved")
            self.range = nil
            try nextAutomaticRead(current)
        case .releaseVerify(let planned, let plan):
            try applyHistory(plan, planned: planned, fresh: current)
        case .releaseReconcile:
            try reconcileRelease(current)
            resumeImport(current)
        case .historyVerify(let data):
            guard automatic, let spool, let range, let cursor, let release, release.matches(cursor),
                  peer.identifier == cursor.device, current.ring == cursor.ring,
                  current.read <= range.start, current.write >= range.end, range.end <= cursor.next else {
                throw RingError.changed
            }
            do {
                try spool.saveHistory(data, device: peer.identifier, info: current, range: range, session: session)
            } catch {
                record(.saveFailed, head: range.start)
                throw error
            }
            record(.historySaved, records: Int(range.end - range.start), head: range.start)
            // A history gap and the sequential import must be separate clips.
            finishDrain()
            session = UUID()
            draining = true
            releaseStatus = "Waiting for the oldest audio to upload to iCloud."
            nextReleaseCheck = .distantPast
            resumeImport(current)
        case .start:
            guard current.hasRoomForTest else {
                throw RingError.pressure
            }
            testHead = current.write
            grantAttempts = 0
            enable()
        case .testInfo:
            guard let start = testHead, current.write > start, current.write - start > 2,
                  current.read <= start else { throw RingError.unverified }
            // Skip the first partial record and the trailing boundary after unsubscribe.
            try request(start: start + 1, count: min(RingRead.window, current.write - start - 2), test: true)
        case .drainInfo:
            guard let spool, testPassed else { throw RingError.changed }
            limit = current.write
            candidates = try spool.candidates(device: peer.identifier, info: current)
            try nextRead(current)
        case .verify(let url):
            guard let spool, let expected = range, current.read == expected.start else { throw RingError.changed }
            let command = try spool.advance(url, device: peer.identifier, info: current, limit: limit)
            awaiting = expected.end
            send(command, .advance)
        case .reconcile:
            guard let awaiting, current.read == awaiting else { throw RingError.changed }
            self.awaiting = nil
            range = nil
            try nextRead(current)
        default: throw RingError.incomplete
        }
    }

    private func acknowledge(_ bytes: Data) throws {
        guard bytes.count >= 2 else { throw RingError.incomplete }
        let code = bytes[bytes.startIndex + 1]
        switch step {
        case .enable:
            guard code == 0, bytes.count == 3, bytes[bytes.startIndex + 2] & 2 != 0, let stream else {
                throw RingError.unsupported
            }
            step = .live
            deadline()
            peer?.setNotifyValue(true, for: stream)
        case .advance where code == 0 || code == 10:
            // An ACK has no sequence field. Confirm the actual frontier even on success.
            send(Data([0x10]), .reconcile)
        case .releaseAdvance:
            send(Data([0x10]), .releaseReconcile)
        case .reconcile, .releaseReconcile: break
        default: throw RingError.rejected(code)
        }
    }

    private func receiveControl(_ bytes: Data) throws {
        let idle: Bool
        if case .idle = step { idle = true } else { idle = false }
        // An automatic INFO has no READ on the wire yet. A queued transfer
        // cannot supply it with data or satisfy a later READ.
        let checking: Bool
        if case .automaticInfo = step { checking = true } else { checking = false }
        if RingRead.unsolicited(bytes.first, busy: (draining && !checking) || capturing || range != nil, idle: idle) {
            traffic.observe(at: ProcessInfo.processInfo.systemUptime)
            _ = competingTraffic()
            #if DEBUG
            ignored += 1
            if ignored == 1 || ignored.isMultiple(of: 64) || bytes.first == 2 {
                trace("discardedUnsolicited opcode=\(bytes.first ?? 0) count=\(ignored)")
            }
            #endif
            return
        }
        #if DEBUG
        if bytes.first != 3 && bytes.first != 2 && bytes.first != 6 {
            let status = bytes.count > 1 && (bytes.first == 1 || bytes.first == 4) ? bytes[bytes.startIndex + 1] : 0
            trace("notify opcode=\(bytes.first ?? 0) length=\(bytes.count) status=\(status) received=\(range?.received ?? 0)")
        }
        #endif
        switch bytes.first {
        case 1: try acknowledge(bytes)
        case 2: try receivedInfo(bytes)
        case 6:
            guard bytes.count == 19, bytes.number(at: 1, as: UInt64.self) == info?.ring else {
                throw RingError.changed
            }
            if capturing { log.marks.append(bytes) }
        default:
            guard range != nil else {
                trace("unexpectedNotification opcode=\(bytes.first ?? 0)")
                throw RingError.incomplete
            }
            if let reason = range?.framingIssue(bytes) { trace(reason) }
            let received = try range?.receive(bytes)
            if case .automaticRead = step, let range {
                let expected = Int(range.end - range.start) * RingInfo.bytes
                let percent = range.received * 100 / expected
                // Avoid invalidating the transcript on every Bluetooth packet.
                if percent >= batchPercent + 10 { batchPercent = percent }
            }
            guard let data = received else { deadline(15); return }
            guard let peer, let spool, let info, let range else { throw RingError.incomplete }
            switch step {
            case .testRead:
                guard live.verifies(try RingRecords(data).packets) else { throw RingError.unverified }
                draining = false
                self.range = nil
                timeout?.cancel()
                step = .idle
                status = "Checking test audio…"
                render(session, test: true)
                refreshLater()
            case .read:
                let url = try spool.save(data, device: peer.identifier, info: info, start: range.start, session: session)
                send(Data([0x10]), .verify(url))
            case .automaticRead:
                guard automatic, cursor?.device == peer.identifier, cursor?.ring == info.ring else {
                    throw RingError.changed
                }
                send(Data([0x10]), .automaticVerify(data))
            case .historyRead:
                guard automatic, cursor?.device == peer.identifier, cursor?.ring == info.ring else {
                    throw RingError.changed
                }
                send(Data([0x10]), .historyVerify(data))
            case .actionRead:
                send(Data([0x10]), .actionVerify(data))
            default: throw RingError.incomplete
            }
        }
    }

    private func record(_ event: SyncLog.Event, records: Int = 0, head: UInt64? = nil) {
        syncLog.record(event, records: records, pending: pendingRecords, background: !foreground, head: head)
    }

    private func competingTraffic() -> Bool {
        let busy = traffic.busy(at: ProcessInfo.processInfo.systemUptime)
        if busy != reportedBusy {
            reportedBusy = busy
            record(busy ? .busy : .quiet)
        }
        if busy {
            if warning != competingWarning {
                trace("competingTraffic")
                warning = competingWarning
            }
        } else if warning == competingWarning {
            warning = ""
            trace("trafficQuiet")
        }
        return busy
    }

    private func receiveLive(_ bytes: Data) throws {
        guard capturing else { return }
        do { try live.receive(bytes) }
        catch {
            log.gaps = live.gaps
            throw error
        }
        log.packets.append(LivePacket(received: Date(), bytes: bytes))
        if log.packets.count >= 250 {
            try flushLive()
            if let usage { peer?.readValue(for: usage) }
            if !testing { _ = live.takePackets() }
        }
    }

    private func liveUsage(_ bytes: Data) throws {
        guard capturing, let info else { return }
        guard bytes.count == 16 else { throw RingError.incomplete }
        // Unlike INFO, the live status characteristic contains little-endian uint32s.
        let unread = UInt64(UInt32(bigEndian: bytes.number(at: 4)))
        guard unread <= info.capacity else { throw RingError.changed }
        let percent = 100 * unread / UInt64(info.capacity)
        storage = "\(percent)% full · \(unread) of \(info.capacity) records · \(info.dropped) dropped at start"
        if percent >= 80 {
            warning = "Pendant nearly full. Ending live capture to protect offline audio."
            stop()
        }
    }
}

extension OmiBridge: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        // A restored subscription has no matching in-memory request. Recheck
        // the service and ring before reading and never restart live capture.
        let devices = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for device in devices where automatic && device.identifier == preference.automatic &&
            device.identifier == cursor?.device && device.state != .disconnected {
            peer = device
            device.delegate = self
            waiting = true
            trace("restored")
            record(.restored)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .unknown { return }
        guard central.state == .poweredOn else {
            if verified { lostPendant = peer?.identifier }
            reset("Bluetooth unavailable")
            warning = "Check Bluetooth and app permissions."
            return
        }
        if let peer, !connected {
            switch peer.state {
            case .connected: self.centralManager(central, didConnect: peer)
            case .connecting: break
            default: reset("Disconnected"); resumeIfNeeded()
            }
            return
        }
        guard peer == nil else { return }
        if !foreground && !automatic {
            if central.isScanning { central.stopScan() }
            return
        }
        warning = ""
        if !choosing { resumeIfNeeded(); return }
        status = "Scanning for Omi…"
        #if DEBUG
        try? "Scanning \(ProcessInfo.processInfo.processIdentifier)".write(to: URL.documentsDirectory.appendingPathComponent("scan-check.txt"), atomically: true, encoding: .utf8)
        #endif
        central.scanForPeripherals(withServices: [GATT.audio])
        scanTimer?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            central.stopScan()
            self.choosing = false
            self.status = self.devices.isEmpty ? "No pendants found" : "Choose your pendant"
        }
        scanTimer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: item)
    }

    func centralManager(_ central: CBCentralManager, didDiscover device: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if !choosing {
            guard device.identifier == preference.automatic, peer == nil else { return }
            nearby[device.identifier] = device
            connect(device.identifier)
            return
        }
        guard nearby[device.identifier] == nil else { return }
        nearby[device.identifier] = device
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? device.name ?? "Omi"
        devices.append(OmiDevice(id: device.identifier, name: name))
    }

    func centralManager(_ central: CBCentralManager, didConnect device: CBPeripheral) {
        guard device == peer else { central.cancelPeripheralConnection(device); return }
        guard !connected else { return }
        connected = true
        trace("connected")
        record(.connected)
        if automatic && !foreground && backgroundWaiter == nil { onBackgroundConnection?() }
        waiting = false
        deadline(20)
        device.delegate = self
        status = "Reading device and storage…"
        device.discoverServices([GATT.audio, GATT.storage, GATT.info, GATT.battery,
                                 GATT.settings, GATT.button, GATT.haptic])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?) {
        guard device == peer else { return }
        connectionLost(error?.localizedDescription ?? "Connection failed")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?) {
        guard device == peer else { return }
        if verified { lostPendant = device.identifier }
        connectionLost("Disconnected")
    }

    private func connectionLost(_ message: String) {
        // Keep a scheduled wake alive across one failed discovery. A transfer
        // already on the wire must end so its saved clips can be committed.
        let retry = !foreground && automatic && !retriedBackgroundConnection
        let keepWaiting = retry && !draining && backgroundWaiter != nil &&
            backgroundDeadline.timeIntervalSinceNow > 4
        reset(message, keepWaiting: keepWaiting)
        if retry {
            retriedBackgroundConnection = true
            // Core Bluetooth owns this pending connection until the pendant
            // returns to range. There is no recurring background timer.
            resumeIfNeeded()
        } else if foreground { retryConnection() }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
        guard device == peer else { return }
        if let error { fail(error); return }
        guard let services = device.services, services.contains(where: { $0.uuid == GATT.audio }),
              services.contains(where: { $0.uuid == GATT.storage }) else { fail(RingError.unsupported); return }
        for service in services {
            let requested: [CBUUID]?
            switch service.uuid {
            case GATT.settings: requested = [GATT.charging, GATT.mute]
            case GATT.button: requested = [GATT.gesture]
            case GATT.haptic: requested = [GATT.pulse]
            default: requested = nil
            }
            device.discoverCharacteristics(requested, for: service)
        }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard device == peer else { return }
        if service.uuid == GATT.haptic {
            guard error == nil, let pulse = service.characteristics?.first(where: { $0.uuid == GATT.pulse }),
                  pulse.properties.contains(.write) else { trace("hapticUnavailable"); return }
            hapticCharacteristic = pulse
            trace("hapticReady")
            scheduleFullAlert()
            confirmReconnectionIfReady()
            return
        }
        if service.uuid == GATT.button {
            guard error == nil, let gesture = service.characteristics?.first(where: { $0.uuid == GATT.gesture }),
                  gesture.properties.contains(.notify) else { trace("buttonUnavailable"); return }
            gestureCharacteristic = gesture
            // Never read this characteristic. It retains the last gesture across connections.
            if !gesture.isNotifying { device.setNotifyValue(true, for: gesture) }
            return
        }
        if service.uuid == GATT.settings {
            if error != nil { trace("settingsUnavailable"); return }
            for characteristic in service.characteristics ?? [] where characteristic.properties.contains(.read) {
                switch characteristic.uuid {
                case GATT.charging:
                    chargingCharacteristic = characteristic
                    monitorPower(characteristic, on: device)
                case GATT.mute:
                    muteCharacteristic = characteristic
                    readMute()
                default: continue
                }
            }
            return
        }
        if let error { fail(error); return }
        for characteristic in service.characteristics ?? [] {
            switch characteristic.uuid {
            case GATT.control:
                control = characteristic
                if characteristic.isNotifying {
                    if case .idle = step { send(Data([0x10]), .inspect) }
                } else { device.setNotifyValue(true, for: characteristic) }
            case GATT.stream: stream = characteristic
            case GATT.usage: usage = characteristic
            case GATT.charge:
                if characteristic.properties.contains(.read) {
                    batteryCharacteristic = characteristic
                    monitorPower(characteristic, on: device)
                }
            case GATT.codec, GATT.model, GATT.hardware, GATT.firmware:
                device.readValue(for: characteristic)
            default: break
            }
        }
        saveVerifiedPeer()
    }

    func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard device === peer else { return }
        if characteristic === gestureCharacteristic {
            trace(characteristic.isNotifying ? "buttonNotificationsOn" : "buttonUnavailable")
            scheduleFullAlert()
            return
        }
        if characteristic === chargingCharacteristic || characteristic === batteryCharacteristic {
            trace(characteristic.isNotifying ? "powerNotificationsOn" : "powerReadOnly")
            return
        }
        guard characteristic === control || characteristic === stream else { return }
        if let error { fail(error); return }
        switch characteristic.uuid {
        case GATT.control where characteristic.isNotifying:
            if case .idle = step { send(Data([0x10]), .inspect) }
        case GATT.stream where characteristic.isNotifying:
            guard case .live = step else { fail(RingError.incomplete); return }
            timeout?.cancel()
            status = testing ? "Recording disposable test · 30 s" : "Receiving live audio"
            if testing {
                let item = DispatchWorkItem { [weak self] in self?.stop() }
                autoStop = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: item)
            }
        case GATT.stream:
            guard case .stopping = step else { fail(RingError.incomplete); return }
            timeout?.cancel()
            do {
                try live.finish()
                try flushLive()
                capturing = false
                if testing {
                    status = "Checking disposable ring records…"
                    draining = true
                    send(Data([0x10]), .testInfo)
                } else {
                    render(session)
                    status = "Live capture ended"
                    step = .idle
                    refreshLater()
                }
            } catch { fail(error) }
        default: fail(RingError.incomplete)
        }
    }

    func toggleMute() {
        guard canSetMute, let muted else { return }
        if muteReadPending {
            // Keep the control responsive during a routine status read.
            deferredMute = !muted
        } else {
            setMuted(!muted)
        }
    }

    private func setMuted(_ value: Bool) {
        guard canSetMute, let peer, let muteCharacteristic, muted != value else { return }
        monitor = CaptureMonitor()
        mutePending = true
        requestedMute = value
        muted = nil
        muteError = nil
        #if DEBUG
        muteStarted = ProcessInfo.processInfo.systemUptime
        #endif
        trace("muteWrite")
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.mutePending else { return }
            // An ATT callback may still arrive. Retire this characteristic until
            // rediscovery so it cannot satisfy a later write or readback.
            self.muteCharacteristic = nil
            self.muteReadPending = false
            self.finishMute(nil, error: "Microphone change timed out. Reconnect to check its state.")
        }
        muteTimeout = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: deadline)
        // capture_mute_gatt.h requires exactly one byte at offset zero. ATT success
        // means the setting was persisted. Confirm its actual state with a fresh read.
        peer.writeValue(Data([value ? 1 : 0]), for: muteCharacteristic, type: .withResponse)
    }

    private func readMute() {
        guard let peer, let muteCharacteristic, !muteReadPending else { return }
        nextMuteRead = Date().addingTimeInterval(5)
        muteReadPending = true
        peer.readValue(for: muteCharacteristic)
    }

    private func finishMute(_ value: Bool?, error: String?) {
        #if DEBUG
        if error == nil, let value {
            let ms = Int((ProcessInfo.processInfo.systemUptime - muteStarted) * 1000)
            if value { muteMilliseconds = ms } else { resumeMilliseconds = ms }
        }
        #endif
        muteTimeout?.cancel()
        requestedMute = nil
        mutePending = false
        muted = value
        muteError = error
        trace(error == nil ? "muteVerified" : "muteUnverified")
        if error == nil, value == true { checkAfterMute() }
    }

    private func checkAfterMute() {
        if automatic, case .idle = step {
            // A confirmed mute can leave a final partial record in the ring.
            // Use the existing read-only import path to check it promptly.
            nextSync = Date()
            refreshLater(after: 2)
        }
    }

    private func observeFullStorage(_ current: RingInfo, device: UUID) {
        let previous = fullAlert
        fullAlert.observe(device: device, info: current)
        if previous != fullAlert { saveFullAlert() }
        #if DEBUG
        if testAlert != nil {
            guard fullAlert.pending else { return }
            testAlert = nil
            fullAlertTimer?.cancel()
            fullAlertTimer = nil
            fullAlertPending = false
        }
        #endif
        if fullAlertPending != fullAlert.pending {
            fullAlertPending = fullAlert.pending
            if fullAlertPending {
                finishTapSequence()
                cancelPulses()
                record(.storageFull, head: current.read)
                notifyStorage(percent: 100 * (current.write - current.read) / UInt64(current.capacity))
            } else {
                fullAlertTimer?.cancel()
                fullAlertTimer = nil
            }
        }
        scheduleFullAlert()
    }

    private func saveFullAlert() {
        if let data = try? JSONEncoder().encode(fullAlert) {
            UserDefaults.standard.set(data, forKey: Self.fullAlertKey)
        }
    }

    private func notifyStorage(percent: UInt64) {
        let content = UNMutableNotificationContent()
        content.title = "Pendant storage is \(percent)% full"
        content.body = "Check imports and iCloud backup. Tap the pendant or acknowledge this alert to stop the buzzes."
        content.categoryIdentifier = Self.storageNotice
        content.interruptionLevel = .timeSensitive
        content.sound = .default
        let request = UNNotificationRequest(identifier: Self.storageNotice, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func observeBattery() {
        guard let charge, let charging, let key = batteryKey else { return }
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode(BatteryAlert.self, from: data) {
            batteryAlert = saved
        }
        let before = batteryAlert
        let threshold = batteryAlert.observe(charge, charging: charging)
        if before != batteryAlert { saveBatteryAlert() }
        batteryAlertPending = batteryAlert.pending
        if let threshold {
            let content = UNMutableNotificationContent()
            content.title = "Pendant battery at \(charge)%"
            content.body = threshold == 50 ? "Half of the pendant’s charge remains." : "Charge the pendant soon. Tap it or acknowledge this alert to stop the buzzes."
            content.sound = .default
            if threshold <= 25 {
                content.categoryIdentifier = Self.storageNotice
                content.interruptionLevel = .timeSensitive
            }
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.batteryNotice, content: content, trigger: nil))
        }
        if charging || !batteryAlertPending {
            batteryTimer?.cancel()
            batteryTimer = nil
            if charging { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.batteryNotice]) }
        } else {
            scheduleBatteryAlert()
        }
    }

    private func saveBatteryAlert() {
        if let key = batteryKey, let data = try? JSONEncoder().encode(batteryAlert) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func scheduleBatteryAlert() {
        guard batteryAlertPending, !fullAlertPending, batteryTimer == nil, let peer, peer.state == .connected,
              let pulse = hapticCharacteristic, gestureCharacteristic?.isNotifying == true else { return }
        peer.writeValue(Data([1]), for: pulse, type: .withResponse)
        trace("batteryAlertBuzz")
        let timer = DispatchWorkItem { [weak self] in
            self?.batteryTimer = nil
            self?.scheduleBatteryAlert()
        }
        batteryTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.1, execute: timer)
    }

    func acknowledgeBatteryAlert() {
        batteryTimer?.cancel()
        batteryTimer = nil
        batteryAlertPending = false
        batteryAlert.acknowledge()
        saveBatteryAlert()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.batteryNotice])
    }

    // Repeated INFO notifications must not restart an active burst.
    private func scheduleFullAlert() {
        guard fullAlertPending, fullAlertTimer == nil, gestureCharacteristic?.isNotifying == true,
              let peer, peer.state == .connected,
              let pulse = hapticCharacteristic else { return }
        let now = Date()
        var delay = fullAlert.remainingDelay(at: now)
        #if DEBUG
        if let testAlert { delay = testAlert.remainingDelay(at: now) }
        #endif
        if delay == 0 {
            peer.writeValue(Data([3]), for: pulse, type: .withResponse)
            #if DEBUG
            if testAlert != nil {
                delay = testAlert?.nextDelay(at: now) ?? 0.7
            } else {
                delay = fullAlert.nextDelay(at: now)
                saveFullAlert()
            }
            #else
            delay = fullAlert.nextDelay(at: now)
            saveFullAlert()
            #endif
            trace("storageFullBuzz nextMs=\(Int(delay * 1000))")
        }
        let timer = DispatchWorkItem { [weak self] in
            self?.fullAlertTimer = nil
            self?.scheduleFullAlert()
        }
        fullAlertTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: timer)
    }

    func acknowledgeFullAlert() {
        fullAlertTimer?.cancel()
        fullAlertTimer = nil
        fullAlertPending = false
        scheduleBatteryAlert()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.storageNotice])
        center.removeDeliveredNotifications(withIdentifiers: [Self.storageNotice])
        #if DEBUG
        if testAlert != nil {
            testAlert = nil
            trace("storageTestAcknowledged")
            return
        }
        #endif
        fullAlert.acknowledge()
        saveFullAlert()
        record(.storageAcknowledged, head: info?.read)
        trace("storageFullAcknowledged")
    }

    #if DEBUG
    func testFullStorageAlert() {
        guard canTestFullAlert, let peer, let info else { return }
        testAlert = FullStorageAlert(testDevice: peer.identifier, ring: info.ring)
        fullAlertPending = true
        finishTapSequence()
        cancelPulses()
        trace("storageTestStarted")
        notifyStorage(percent: 95)
        scheduleFullAlert()
    }
    #endif

    private func confirmReconnectionIfReady() {
        guard verified, let peer, lostPendant == peer.identifier, hapticCharacteristic != nil else { return }
        lostPendant = nil
        guard !fullAlertPending else { return }
        trace("hapticReconnected")
        playPulses(.reconnect)
    }

    private func cancelPulses() {
        pendingPulse?.cancel()
        pendingPulse = nil
        pulseSequence = nil
        stageAfterMute = nil
    }

    private func receiveTap(from device: CBPeripheral) {
        let now = ProcessInfo.processInfo.systemUptime
        if let deadline = tapSequence.deadline, now >= deadline { finishTapSequence() }
        tapTimeout?.cancel()
        tapTimeout = nil
        let stage = tapSequence.press(at: now)
        if stage == 1 {
            // CV1 3.0.26 reports a tap after eight 40 ms polls from press-down.
            let delay = firmware == "3.0.26" ? 0.32 : 0.6
            firstPress = PendantBookmark(device: device.identifier, ring: info?.ring,
                                         date: Date().addingTimeInterval(-delay))
            if let firstPress, onActionStart != nil {
                actionCapture = ActionCapture(marker: firstPress)
                onActionStart?(firstPress)
                startActionRead()
            }
        } else {
            cancelActionRead()
        }
        if hapticCharacteristic != nil {
            let feedback = PendantPulsePattern.stage(stage)
            if pulseSequence?.pattern.kind == .microphone {
                stageAfterMute = feedback
            } else {
                playPulses(feedback)
            }
        } else {
            openTapWindow(after: 0)
        }
        trace("tapStage \(stage)")
        if stage == 4 { finishTapSequence() }
    }

    private func openTapWindow(after motorTime: TimeInterval) {
        guard tapSequence.stage > 0 else { return }
        let tenths = UserDefaults.standard.object(forKey: "pendant.tapWindowTenths") as? Int ?? 20
        let window = Double(min(30, max(5, tenths))) / 10
        let now = ProcessInfo.processInfo.systemUptime
        tapSequence.feedbackEnded(at: now + motorTime, window: window)
        guard let deadline = tapSequence.deadline else { return }
        trace("tapWindow ms=\(Int(window * 1000))")
        tapTimeout?.cancel()
        let timer = DispatchWorkItem { [weak self] in self?.finishTapSequence() }
        tapTimeout = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline - now), execute: timer)
    }

    private func finishTapSequence() {
        tapTimeout?.cancel()
        tapTimeout = nil
        guard let stage = tapSequence.finish(), let firstPress else { return }
        self.firstPress = nil
        let bookmark = firstPress.atStage(stage)
        if stage == 1, actionCapture?.marker.id == bookmark.id {
            actionCapture?.confirmed = true
            startActionRead()
        }
        if onBookmark?(bookmark) == true {
            trace("buttonBookmarkSaved stage=\(stage)")
            savedBookmarkID = bookmark.id
        } else {
            warning = "Could not save the bookmark."
        }
    }

    private func startActionRead() {
        guard case .idle = step, let action = actionCapture else { return }
        actionPoll?.cancel()
        guard muted != true, connected, verified, codec == 21, !competingTraffic() else {
            finishActionRead(.failure(muted == true ? ActionCaptureError.muted : ActionCaptureError.unavailable))
            return
        }
        guard Date().timeIntervalSince(action.marker.date) < 15 else {
            finishActionRead(.failure(ActionCaptureError.timeout))
            return
        }
        poll?.cancel()
        send(Data([0x10]), .actionInfo)
    }

    private func readAction(_ current: RingInfo) throws {
        guard var capture = actionCapture else { resumeAfterAction(); return }
        let now = Date()
        let age = now.timeIntervalSince(capture.marker.date)
        let available = try capture.read(current, at: now)
        actionCapture = capture
        let afterTap = capture.duration - capture.anchor
        if capture.confirmed && (age >= 12 || (afterTap >= 1.5 && capture.trailingQuiet >= 0.5)) {
            finishActionRead(capture.bytes.isEmpty ? .failure(ActionCaptureError.noAudio) : .success(capture))
            return
        }
        if let available, age < 12 {
            range = available
            send(available.command, .actionRead)
            return
        }
        step = .idle
        let poll = DispatchWorkItem { [weak self] in self?.startActionRead() }
        actionPoll = poll
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: poll)
    }

    private func cancelActionRead() {
        guard let capture = actionCapture else { return }
        actionCapture = nil
        actionPoll?.cancel()
        onActionCancel?(capture.marker.id)
        if case .idle = step { resumeAfterAction() }
    }

    private func finishActionRead(_ result: Result<ActionCapture, Error>) {
        guard let capture = actionCapture else { return }
        actionCapture = nil
        actionPoll?.cancel()
        onActionEnd?(capture.marker.id, result)
        resumeAfterAction()
    }

    private func resumeAfterAction() {
        step = .idle
        range = nil
        if automatic && (foreground || backgroundWaiter != nil) { syncNow() }
        else { refreshLater() }
    }

    private func playPulses(_ pattern: PendantPulsePattern) {
        cancelPulses()
        pulseSequence = (pattern, 0)
        if pattern.initialDelay > 0 {
            schedulePulse(after: pattern.initialDelay)
        } else {
            sendPulse()
        }
    }

    private func sendPulse() {
        pendingPulse = nil
        guard let sequence = pulseSequence, let peer, let pulse = hapticCharacteristic,
              peer.state == .connected, !fullAlertPending, awaitingPulseAck == nil else { return }
        let remaining = motorReadyAt - ProcessInfo.processInfo.systemUptime
        if remaining > 0 {
            schedulePulse(after: Int(ceil(remaining * 1000)))
            return
        }
        awaitingPulseAck = sequence.pattern
        pulseSequence?.sent += 1
        peer.writeValue(Data([sequence.pattern.command]), for: pulse, type: .withResponse)
        trace("hapticPulse \(sequence.sent + 1) ms=\(sequence.pattern.duration)")
    }

    private func schedulePulse(after milliseconds: Int) {
        let task = DispatchWorkItem { [weak self] in self?.sendPulse() }
        pendingPulse = task
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(milliseconds), execute: task)
    }

    func peripheral(_ device: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peer else { return }
        if characteristic === hapticCharacteristic {
            trace(error == nil ? "hapticAcknowledged" : "hapticFailed")
            guard let acknowledged = awaitingPulseAck else { return }
            awaitingPulseAck = nil
            if error == nil {
                motorReadyAt = ProcessInfo.processInfo.systemUptime + Double(acknowledged.intervalAfterAck) / 1000
            }
            guard let sequence = pulseSequence, pendingPulse == nil else { return }
            // A replacement can be ready while the previous write is still in flight.
            if sequence.sent == 0 {
                sendPulse()
                return
            }
            if error != nil {
                cancelPulses()
                openTapWindow(after: 0)
                return
            }
            if sequence.sent == sequence.pattern.count {
                pulseSequence = nil
                let duration = Double(sequence.pattern.duration) / 1000
                switch sequence.pattern.kind {
                case .microphone:
                    if let stageAfterMute { playPulses(stageAfterMute) }
                case .stage:
                    openTapWindow(after: duration)
                case .reconnect:
                    break
                }
            } else {
                schedulePulse(after: sequence.pattern.intervalAfterAck)
            }
            return
        }
        if characteristic === muteCharacteristic {
            guard mutePending, !muteReadPending else { return }
            if error != nil { finishMute(nil, error: "The pendant could not confirm the microphone change.") }
            else { trace("muteAcknowledged"); readMute() }
        } else if characteristic === control, let error { fail(error) }
    }

    func peripheral(_ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peer else { return }
        if characteristic.uuid == GATT.gesture {
            guard characteristic === gestureCharacteristic, characteristic.isNotifying, error == nil,
                  let bytes = characteristic.value else { return }
            if PendantButtonEvent.isSingleTap(bytes) {
                if fullAlertPending { acknowledgeFullAlert() }
                else if batteryAlertPending { acknowledgeBatteryAlert() }
                else { receiveTap(from: device) }
            } else if PendantButtonEvent.isDoubleTap(bytes) {
                finishTapSequence()
                trace("buttonDoubleTap")
                toggleMute()
            } else if PendantButtonEvent.isHoldRelease(bytes) {
                // CV1 3.0.26 can emit a release immediately after a tap.
                trace("buttonReleaseIgnored")
            }
            return
        }
        if characteristic === batteryCharacteristic {
            let value: Int?
            if error == nil, let bytes = characteristic.value, bytes.count == 1, let level = bytes.first, level <= 100 {
                value = Int(level)
            } else {
                value = nil
            }
            if charge != value {
                charge = value
                showInfo()
                observeBattery()
            }
            trace("batteryRead")
            return
        }
        if characteristic === chargingCharacteristic || characteristic === muteCharacteristic {
            let value: Bool?
            if error == nil, let bytes = characteristic.value, bytes.count == 1, let state = bytes.first, state <= 1 {
                value = state == 1
            } else { value = nil }
            if characteristic === chargingCharacteristic {
                if charging != value {
                    charging = value
                    observeBattery()
                    // A charger transition can also change the reported level.
                    if let batteryCharacteristic { device.readValue(for: batteryCharacteristic) }
                }
            } else {
                guard muteReadPending else { return }
                muteReadPending = false
                if let pattern = muteFeedback.confirm(value), !fullAlertPending, hapticCharacteristic != nil {
                    finishTapSequence()
                    trace(value == true ? "hapticMuted" : "hapticUnmuted")
                    playPulses(pattern)
                }
                if let requestedMute {
                    let message = requestedMute == value ? nil : "The pendant did not confirm the requested microphone state."
                    finishMute(value, error: message)
                } else {
                    if muted != value {
                        muted = value
                        monitor = CaptureMonitor()
                        if value == true { checkAfterMute() }
                    }
                    if value != nil { muteError = nil }
                    if let target = deferredMute {
                        deferredMute = nil
                        if value != nil { setMuted(target) }
                    }
                }
            }
            trace("settingsRead")
            return
        }
        switch characteristic.uuid {
        case GATT.charging, GATT.mute: return
        case GATT.control where characteristic !== control,
             GATT.stream where characteristic !== stream,
             GATT.usage where characteristic !== usage:
            trace("staleCharacteristic")
            return
        default: break
        }
        if let error { fail(error); return }
        guard let bytes = characteristic.value else { fail(RingError.incomplete); return }
        do {
            switch characteristic.uuid {
            case GATT.control: try receiveControl(bytes)
            case GATT.stream: try receiveLive(bytes)
            case GATT.usage: try liveUsage(bytes)
            case GATT.codec:
                codec = bytes.first
                guard codec == 21 else { throw RingError.unsupported }
                if info != nil { status = "Connected" }
            case GATT.model: model = String(data: bytes, encoding: .utf8)
            case GATT.hardware: hardware = String(data: bytes, encoding: .utf8)
            case GATT.firmware:
                firmware = String(data: bytes, encoding: .utf8)
                if let firmware, firmware.count < 20, firmware.allSatisfy({ $0.isNumber || $0 == "." }) {
                    trace("firmware \(firmware)")
                }
            default: break
            }
            if characteristic.uuid == GATT.codec || (characteristic.uuid == GATT.control && bytes.first == 2) {
                saveVerifiedPeer()
            }
            showInfo()
        } catch { fail(error) }
    }
}
