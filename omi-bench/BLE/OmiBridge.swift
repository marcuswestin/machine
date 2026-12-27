import Combine
import CoreBluetooth
import Foundation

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
    // Omi settings service. Capture mute is writable only by an explicit user action.
    static let settings = CBUUID(string: "19B10010-E8F2-537E-4F6C-D104768A1214")
    static let charging = CBUUID(string: "19B10013-E8F2-537E-4F6C-D104768A1214")
    static let mute = CBUUID(string: "19B10015-E8F2-537E-4F6C-D104768A1214")
}

final class OmiBridge: NSObject, ObservableObject {
    @Published private(set) var remembered: UUID?
    @Published private(set) var verified = false
    @Published private(set) var waiting = false
    private let preference = PendantPreference(defaults: .standard)
    private var retry: DispatchWorkItem?
    private var choosing = false
    private var retryDelay: Double = 2
    @Published private(set) var devices = [OmiDevice]()
    @Published private(set) var status = "Ready to scan"
    @Published private(set) var deviceInfo = ""
    @Published private(set) var storage = ""
    @Published private(set) var warning = ""
    @Published private(set) var connected = false
    @Published private(set) var capturing = false
    @Published private(set) var draining = false
    @Published private(set) var testPassed = false
    @Published private(set) var automatic = false
    @Published private(set) var charging: Bool?
    @Published private(set) var muted: Bool?
    @Published private(set) var mutePending = false
    @Published private(set) var muteError: String?
    @Published private var muteReadPending = false
    private var requestedMute: Bool?
    private var muteTimeout: DispatchWorkItem?

    var canSetMute: Bool {
        // Capture mute uses its own characteristic, independent of storage and live audio.
        connected && verified && !mutePending && !muteReadPending && muted != nil &&
            muteCharacteristic?.properties.contains(.write) == true
    }
    private var cursor: AutomaticCursor?
    private var nextSync = Date.distantPast
    private var batchDeadline = Date.distantPast

    private let spool: Spool?
    private let onRecording: (URL, URL) -> Void
    private let decodeQueue = DispatchQueue(label: "OmiBench.decode", qos: .utility)
    private var central: CBCentralManager?
    private var nearby = [UUID: CBPeripheral]()
    private var peer: CBPeripheral?
    private var control, stream, usage: CBCharacteristic?
    private var chargingCharacteristic, muteCharacteristic: CBCharacteristic?
    private var codec: UInt8?
    private var model, firmware, hardware, charge: String?
    private var info: RingInfo?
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
    private let competingWarning = "Another Omi client may be connected. Close other Omi apps. Transfers resume after 15 seconds of quiet."

    private enum Step {
        case idle, inspect, start, enable, live, stopping, testInfo, testRead
        case drainInfo, read, verify(URL), advance, reconcile
        case arm, automaticInfo, automaticRead, automaticVerify(Data)
    }
    private var step = Step.idle

    #if DEBUG
    private var events = [String]()
    private var infoCount = 0, passCount = 0, windowCount = 0, recordCount = 0, failures = 0, disconnects = 0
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
            "failures=\(failures) disconnects=\(disconnects) written=\(written) dropped=\(droppedCount) " +
            "skipped=\(skippedCount) ringChanges=\(ringChanges) ignored=\(ignored) " +
            "charging=\(charging.map { $0 ? 1 : 0 } ?? 2) muted=\(muted.map { $0 ? 1 : 0 } ?? 2) " +
            "muteMs=\(muteMilliseconds) resumeMs=\(resumeMilliseconds)"
        let file = URL.documentsDirectory.appendingPathComponent("ble-qa.txt")
        try? ([header] + events).joined(separator: "\n").appending("\n").write(to: file, atomically: true, encoding: .utf8)
        #endif
    }

    init(spool root: URL, onRecording: @escaping (URL, URL) -> Void) {
        self.onRecording = onRecording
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
        decodeQueue.async { [weak self] in
            do {
                for id in try spool.sessions() { self?.render(id) }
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

    func resumeIfNeeded() {
        guard preference.automatic != nil, peer == nil, !choosing, retry == nil else { return }
        guard let central else {
            self.central = CBCentralManager(delegate: self, queue: .main)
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
        verified = true
        retryDelay = 2
        #if DEBUG
        let report = URL.documentsDirectory.appendingPathComponent("connection-check.txt")
        try? ("Verified saved pendant " + String(ProcessInfo.processInfo.processIdentifier))
            .write(to: report, atomically: true, encoding: .utf8)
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
        else { central = CBCentralManager(delegate: self, queue: .main) }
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

    private func reset(_ message: String) {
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
        charging = nil
        if mutePending { muteError = "Connection interrupted. Check the microphone state after reconnecting." }
        muteTimeout?.cancel()
        mutePending = false
        muteReadPending = false
        requestedMute = nil
        muted = nil
        chargingCharacteristic = nil
        muteCharacteristic = nil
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

    private func showInfo() {
        var fields = [model ?? peer?.name ?? "Omi", firmware.map { "Firmware \($0)" },
                      hardware.map { "Hardware \($0)" }, charge.map { "Battery \($0)%" }]
        if let codec { fields.append(codec == 21 ? "Opus 320" : "Codec \(codec)") }
        if let info { fields.append(String(format: "Custody v1 · 0x%02X · ring %016llX", info.caps, info.ring)) }
        deviceInfo = fields.compactMap { $0 }.joined(separator: " · ")
    }

    private func refreshLater() {
        poll?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, case .idle = self.step else { return }
            if self.mutePending { self.refreshLater(); return }
            if self.automatic && Date() >= self.nextSync { self.syncNow() }
            else { self.send(Data([0x10]), .inspect) }
        }
        poll = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: item)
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

    private func render(_ id: UUID, test: Bool = false) {
        guard let spool else { return }
        decodeQueue.async { [weak self] in
            do {
                guard let url = try spool.render(id) else { return }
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
            } catch { DispatchQueue.main.async { self?.warning = error.localizedDescription } }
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
        if let spool, spool.store.files.fileExists(atPath: spool.raw(session).path) { render(session) }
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

    private func disableAutomatic() {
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

    func syncNow() {
        guard automatic, connected, !mutePending, case .idle = step, codec == 21, stream != nil, usage != nil,
              control?.isNotifying == true, cursor?.device == peer?.identifier else { return }
        if competingTraffic() {
            send(Data([0x10]), .inspect)
            return
        }
        poll?.cancel()
        session = UUID()
        draining = true
        status = "Checking for new audio…"
        send(Data([0x10]), .automaticInfo)
    }

    func pauseSync() {
        switch step {
        case .arm, .automaticInfo, .automaticRead, .automaticVerify:
            if let peer { central?.cancelPeripheralConnection(peer) }
            reset("Automatic import paused")
            retryConnection()
        default: break
        }
    }

    private func nextAutomaticRead(_ current: RingInfo) throws {
        guard let peer, let spool, var cursor, automatic else { throw RingError.changed }
        if cursor.next > current.write && cursor.next - current.write > 1 { trace("cursorAhead") }
        let read = try cursor.read(device: peer.identifier, info: current, limit: limit)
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
        guard let read, Date() < batchDeadline else {
            #if DEBUG
            passCount += 1
            #endif
            trace("passComplete")
            finishDrain()
            step = .idle
            status = "Automatic import on"
            nextSync = Date().addingTimeInterval(cursor.next < current.write ? 15 : 60)
            refreshLater()
            return
        }
        try checkStorage()
        range = read
        status = "Importing new audio…"
        send(read.command, .automaticRead)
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

    private func receivedInfo(_ bytes: Data) throws {
        if bytes.count != 41 { trace("badInfoLength=\(bytes.count)") }
        let current = try RingInfo(bytes)
        #if DEBUG
        infoCount += 1
        let available = cursor.map { current.write - min($0.next, current.write) } ?? 0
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
        testPassed = tested[peer.identifier] == current.ring
        showInfo()
        storage = current.usage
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
            if let chargingCharacteristic { peer.readValue(for: chargingCharacteristic) }
            if !mutePending { readMute() }
            status = codec == 21 ? (automatic ? "Automatic import on" : "Connected") : "Checking codec…"
            refreshLater()
            if !competingTraffic(), automatic, Date() >= nextSync { syncNow() }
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
            // Bound a pass to at most 12 windows and roughly 20 seconds.
            limit = cursor.next + min(current.write - min(cursor.next, current.write), RingRead.window * 12)
            batchDeadline = Date().addingTimeInterval(20)
            try nextAutomaticRead(current)
        case .automaticVerify(let data):
            guard automatic, let spool, let range, var cursor, cursor.device == peer.identifier,
                  current.read <= range.start, current.write >= range.end else {
                trace("automaticScopeOrRangeChanged")
                throw RingError.changed
            }
            // Do not attribute a batch to a ring until a fresh INFO confirms it.
            trace("save")
            let url = try spool.save(data, device: peer.identifier, info: current, start: range.start, session: session)
            trace("verify")
            try cursor.confirm(url, spool: spool, info: current, range: range)
            try spool.saveCursor(cursor)
            #if DEBUG
            windowCount += 1
            recordCount += Int(range.end - range.start)
            #endif
            trace("saved")
            self.cursor = cursor
            self.range = nil
            try nextAutomaticRead(current)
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
        case .reconcile: break
        default: throw RingError.rejected(code)
        }
    }

    private func receiveControl(_ bytes: Data) throws {
        let idle: Bool
        if case .idle = step { idle = true } else { idle = false }
        if RingRead.unsolicited(bytes.first, busy: draining || capturing || range != nil, idle: idle) {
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
            guard let data = try range?.receive(bytes) else { deadline(15); return }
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
            default: throw RingError.incomplete
            }
        }
    }

    private func competingTraffic() -> Bool {
        let busy = traffic.busy(at: ProcessInfo.processInfo.systemUptime)
        if busy {
            if warning != competingWarning { trace("competingTraffic") }
            warning = competingWarning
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
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            reset("Bluetooth unavailable")
            warning = "Check Bluetooth and app permissions."
            return
        }
        guard peer == nil else { return }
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
        connected = true
        trace("connected")
        waiting = false
        deadline(20)
        device.delegate = self
        status = "Reading device and storage…"
        device.discoverServices([GATT.audio, GATT.storage, GATT.info, GATT.battery, GATT.settings])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?) {
        if device == peer { reset(error?.localizedDescription ?? "Connection failed"); retryConnection() }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?) {
        if device == peer { reset("Disconnected"); retryConnection() }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
        guard device == peer else { return }
        if let error { fail(error); return }
        guard let services = device.services, services.contains(where: { $0.uuid == GATT.audio }),
              services.contains(where: { $0.uuid == GATT.storage }) else { fail(RingError.unsupported); return }
        for service in services {
            let requested = service.uuid == GATT.settings ? [GATT.charging, GATT.mute] : nil
            device.discoverCharacteristics(requested, for: service)
        }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard device == peer else { return }
        if service.uuid == GATT.settings {
            if error != nil { trace("settingsUnavailable"); return }
            for characteristic in service.characteristics ?? [] where characteristic.properties.contains(.read) {
                switch characteristic.uuid {
                case GATT.charging: chargingCharacteristic = characteristic
                case GATT.mute: muteCharacteristic = characteristic
                default: continue
                }
                if characteristic === muteCharacteristic { readMute() }
                else { device.readValue(for: characteristic) }
            }
            return
        }
        if let error { fail(error); return }
        for characteristic in service.characteristics ?? [] {
            switch characteristic.uuid {
            case GATT.control:
                control = characteristic
                device.setNotifyValue(true, for: characteristic)
            case GATT.stream: stream = characteristic
            case GATT.usage: usage = characteristic
            case GATT.codec, GATT.model, GATT.hardware, GATT.firmware, GATT.charge:
                device.readValue(for: characteristic)
            default: break
            }
        }
        saveVerifiedPeer()
    }

    func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard device === peer, characteristic === control || characteristic === stream else { return }
        if let error { fail(error); return }
        switch characteristic.uuid {
        case GATT.control where characteristic.isNotifying:
            send(Data([0x10]), .inspect)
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

    func setMuted(_ value: Bool) {
        guard canSetMute, let peer, let muteCharacteristic, muted != value else { return }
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
    }

    func peripheral(_ device: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peer else { return }
        if characteristic === muteCharacteristic {
            guard mutePending, !muteReadPending else { return }
            if error != nil { finishMute(nil, error: "The pendant could not confirm the microphone change.") }
            else { trace("muteAcknowledged"); readMute() }
        } else if characteristic === control, let error { fail(error) }
    }

    func peripheral(_ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard device === peer else { return }
        if characteristic === chargingCharacteristic || characteristic === muteCharacteristic {
            let value: Bool?
            if error == nil, let bytes = characteristic.value, bytes.count == 1, let state = bytes.first, state <= 1 {
                value = state == 1
            } else { value = nil }
            if characteristic === chargingCharacteristic { charging = value }
            else {
                guard muteReadPending else { return }
                muteReadPending = false
                if let requestedMute {
                    let message = requestedMute == value ? nil : "The pendant did not confirm the requested microphone state."
                    finishMute(value, error: message)
                } else {
                    muted = value
                    if value != nil { muteError = nil }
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
            case GATT.charge: charge = bytes.first.map { String($0) }
            case GATT.model: model = String(data: bytes, encoding: .utf8)
            case GATT.hardware: hardware = String(data: bytes, encoding: .utf8)
            case GATT.firmware: firmware = String(data: bytes, encoding: .utf8)
            default: break
            }
            if characteristic.uuid == GATT.codec || (characteristic.uuid == GATT.control && bytes.first == 2) {
                saveVerifiedPeer()
            }
            showInfo()
        } catch { fail(error) }
    }
}
