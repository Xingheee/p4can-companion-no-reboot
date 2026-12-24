@preconcurrency import CoreBluetooth
import Combine
import Foundation

/// A reply is the JSON object that the WebView's `api()` wrapper resolves to.
/// Failures are values (`{ok:false,error:…}`), not rejected promises, matching
/// the original Bluetooth page.
typealias P4BLEReply = ([String: Any]) -> Void

/// Direct Swift port of the P4-CAN Bluetooth link used by the official app.
///
/// Firmware protocol (confirmed against the v3.29.3-v99 OTA image):
/// - service  `5043414e-0001-4e00-8000-00805f9b34fb`
/// - command  `5043414e-0002-…` (write a line, usually with response/ACK)
/// - response `5043414e-0003-…` (notify: a line, a raw body, then `j <id> end`)
/// - OTA      `5043414e-0004-…` (write without response: offset LE32 + bytes)
///
/// Text commands: `who`, `st`, `set perm=1 hs=1 …`, `ota begin …`, `ota status`,
/// `api <id> <METHOD> <path> [len]`, `apib <id> <chunk>`, `apic <id>`.
/// API replies: `j <id> <httpCode> <length>`, raw body bytes, then `j <id> end`.
///
/// The state machine mirrors baicyber's upstream Android `P4Link.java` (v4.0.07).
/// All state and CoreBluetooth callbacks are on the main actor.
@MainActor
final class P4BLELink: NSObject, ObservableObject {
    // MARK: Published state for the connection section and original console

    @Published private(set) var connected = false
    @Published private(set) var apiReady = false
    @Published private(set) var connecting = false
    @Published private(set) var scanning = false
    @Published private(set) var status: [String: String] = [:]
    @Published private(set) var linkError = ""
    @Published private(set) var log: [String] = []
    @Published private(set) var maxPacket = 20
    @Published private(set) var otaAvailable = false
    @Published private(set) var otaInProgress = false
    @Published private(set) var otaSent = 0
    @Published private(set) var otaTotal = 0
    @Published private(set) var otaMessage = ""

    // MARK: BLE identity

    // Use functions, not static stored constants: CoreBluetooth's delegate
    // callbacks are nonisolated and may only read nonisolated declarations.
    nonisolated static func serviceUUID() -> CBUUID {
        CBUUID(string: "5043414e-0001-4e00-8000-00805f9b34fb")
    }
    nonisolated static func commandUUID() -> CBUUID {
        CBUUID(string: "5043414e-0002-4e00-8000-00805f9b34fb")
    }
    nonisolated static func responseUUID() -> CBUUID {
        CBUUID(string: "5043414e-0003-4e00-8000-00805f9b34fb")
    }
    nonisolated static func otaUUID() -> CBUUID {
        CBUUID(string: "5043414e-0004-4e00-8000-00805f9b34fb")
    }

    private let lastDeviceKey = "p4can.ble.lastDevice"
    private let otaMaxInFlight = 6
    private let otaMaxChunk = 480

    // MARK: CoreBluetooth

    private var central: CBCentralManager?
    private var device: CBPeripheral?
    private var writer: CBCharacteristic?
    private var responseChar: CBCharacteristic?
    private var updater: CBCharacteristic?
    private var commandWriteType: CBCharacteristicWriteType = .withResponse
    private var negotiatedMtu = 23
    private var scanMode: ScanMode = .none
    private var autoConnectWanted = false
    private var didTryStartup = false
    private var didDiscoverServices = false

    private enum ScanMode { case none, browse, connect }
    private struct Candidate {
        let peripheral: CBPeripheral
        let rssi: Int
    }
    private var found: [String: Candidate] = [:]
    private var preferredAddress: String?
    private var browseReply: P4BLEReply?
    private var connectReply: P4BLEReply?

    // MARK: Transaction state

    private enum Kind { case hello, status, line, otaBegin, api }
    private final class Request {
        let id: Int
        let kind: Kind
        let reply: P4BLEReply
        let apiId: Int
        let csv: Bool
        var remaining = 0
        var payload = Data()
        var code: Int?

        init(id: Int, kind: Kind, reply: @escaping P4BLEReply, apiId: Int = 0, csv: Bool = false) {
            self.id = id
            self.kind = kind
            self.reply = reply
            self.apiId = apiId
            self.csv = csv
        }
    }
    private struct CmdFrame {
        let data: Data
        let owner: Int
        let done: ((Int) -> Void)?
    }
    private final class FirmwareUpdate {
        let data: Data
        var cursor = 0
        var written = 0
        var chunk: Int
        var primeAttempts = 0
        var waitingForStatus = false
        var primed = false
        var paused = false
        var lastProgress: TimeInterval = Date().timeIntervalSinceReferenceDate

        init(data: Data, chunk: Int) {
            self.data = data
            self.chunk = chunk
        }
    }

    private var current: Request?
    private var requestSeq = 0
    private var sequence = 0
    private var lastWrite: Data?
    private var cmdQueue: [CmdFrame] = []
    private var cmdInFlight: CmdFrame?
    private var cmdRetryHeld = false
    private var pairAttempts = 0
    private var nextStatusAt: TimeInterval = 0
    private var linkEpoch = 0

    private var update: FirmwareUpdate?
    private var otaFinished = false
    private var otaOutstanding = 0

    // Tasks are used as cancellable timers on the main actor.
    private var linkTimer: Task<Void, Never>?
    private var requestTimer: Task<Void, Never>?
    private var pickWork: Task<Void, Never>?
    private var cmdRetryTimer: Task<Void, Never>?
    private var otaTimer: Task<Void, Never>?

    // MARK: Lifecycle

    override init() {
        super.init()
    }

    /// Create the central manager. On the simulator this becomes `.unsupported`
    /// without prompting — the UI then explains that Bluetooth needs a phone.
    func prepare() {
        #if DEBUG
        // Screenshot-only: exercise the "connected over Bluetooth while Wi-Fi
        // stays active" layout without a BLE radio. Never compiled in release.
        if ProcessInfo.processInfo.environment["P4CAN_BLE_UI_CONNECTED"] == "1" {
            connected = true
            apiReady = true
            maxPacket = 191
            otaAvailable = true
            status = [
                "fw": "v3.29.3-v99 (mock)", "up": "7200s", "heap": "184320", "can": "1",
                "perm": "0", "hs": "0", "fog": "0", "amb": "1", "ambp": "5", "ash": "0",
                "ota": "0", "ws": "0", "wsp": "0"
            ]
            return
        }
        #endif
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main, options: [
                CBCentralManagerOptionShowPowerAlertKey: false
            ])
        }
    }

    /// Try to reconnect to the last P4-CAN once per launch (unless the user
    /// already connected from the connection screen). Mirrors the original app's startup scan.
    func autoConnectIfNeeded() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["P4CAN_BLE_UI_CONNECTED"] == "1" {
            prepare()
            return
        }
        #endif
        // First use must be explicit (a scan/connect tap from the connection
        // screen), otherwise merely launching the app would show the iOS
        // Bluetooth permission prompt. Once a device has connected, reconnect
        // quietly on later launches and keep it alongside Wi-Fi.
        guard UserDefaults.standard.string(forKey: lastDeviceKey) != nil else { return }
        autoConnectWanted = true
        prepare()
        resumeHost()
    }

    private func resumeHost() {
        guard let central else { return }
        guard central.state == .poweredOn else {
            updateBluetoothAvailabilityError()
            return
        }
        if didTryStartup { return }
        didTryStartup = true
        linkError = ""
        beginScan(.connect, reply: nil)
    }

    private func updateBluetoothAvailabilityError() {
        guard let central else { return }
        switch central.state {
        case .poweredOff:
            linkError = "请开启手机蓝牙"
        case .unauthorized:
            linkError = "请在手机设置中允许本 App 使用蓝牙"
        case .unsupported:
            linkError = "本机不支持蓝牙"
        default:
            break
        }
    }

    func resetConnection() {
        resetTo("已断开", error: false)
    }

    /// Called when the console's WebView goes away. The link stays initialized
    /// for the connection UI; the caller decides whether to disconnect.
    func cancelTransientWork() {
        pickWork?.cancel()
        cancelLinkTimer()
        requestTimer?.cancel()
    }

    // MARK: - CoreBluetooth: scan / connect

    private func beginScan(_ mode: ScanMode, reply: P4BLEReply?) {
        guard let central else {
            reply?(failure("本机不支持蓝牙"))
            return
        }
        guard central.state == .poweredOn else {
            updateBluetoothAvailabilityError()
            if mode == .browse, let reply { reply(failure(linkError.isEmpty ? "请开启手机蓝牙" : linkError)) }
            else { resetTo(linkError.isEmpty ? "请开启手机蓝牙" : linkError, error: true) }
            return
        }
        if scanMode != .none || device != nil {
            if mode == .browse, let reply {
                reply(failure(central.state == .poweredOn ? "请先断开当前蓝牙连接" : linkError))
            } else {
                resetTo(linkError.isEmpty ? "蓝牙正忙" : linkError, error: true)
            }
            return
        }
        scanMode = mode
        browseReply = mode == .browse ? reply : nil
        found.removeAll()
        pickWork?.cancel()
        pickWork = nil
        linkError = ""
        scanning = true
        central.scanForPeripherals(
            withServices: [Self.serviceUUID()],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        linkDeadline(8) { [weak self] in self?.finishScan() }
    }

    private func finishScan() {
        let mode = scanMode
        guard mode != .none else { return }
        pickWork?.cancel()
        pickWork = nil
        scanMode = .none
        scanning = false
        central?.stopScan()
        if mode == .browse {
            let reply = browseReply
            browseReply = nil
            let devices: [[String: Any]] = found.values.sorted { $0.rssi > $1.rssi }.map { item in
                [
                    "address": item.peripheral.identifier.uuidString,
                    "name": "P4-CAN",
                    "rssi": item.rssi
                ]
            }
            var answer = ok()
            answer["devices"] = devices
            reply?(answer)
        } else {
            resetTo("未扫到 P4-CAN，请确认设备已上电并断开 F50 蓝牙", error: true)
        }
    }

    private func handleDiscovered(peripheral: CBPeripheral, rssi: Int?) {
        guard scanMode != .none, let rssi else { return }
        let address = peripheral.identifier.uuidString
        let candidate = Candidate(peripheral: peripheral, rssi: rssi)
        if let old = found[address] {
            found[address] = old.rssi == rssi ? old : candidate
        } else {
            found[address] = candidate
        }
        if scanMode == .connect, pickWork == nil {
            pickWork = schedule(after: 1.6) { [weak self] in self?.pickCandidateForConnect() }
        }
    }

    private func pickCandidateForConnect() {
        pickWork = nil
        guard scanMode == .connect else { return }
        let saved = UserDefaults.standard.string(forKey: lastDeviceKey)
        let target = preferredAddress ?? saved
        var candidate: Candidate?
        if let target { candidate = found[target] }
        if candidate == nil {
            candidate = found.values.max { $0.rssi < $1.rssi }
        }
        preferredAddress = nil
        guard let candidate else { return }
        scanMode = .none
        scanning = false
        central?.stopScan()
        cancelLinkTimer()
        connect(candidate.peripheral)
    }

    private func connect(_ peripheral: CBPeripheral) {
        guard let central else { return }
        device = peripheral
        didDiscoverServices = false
        negotiatedMtu = 23
        maxPacket = 20
        linkEpoch += 1
        connecting = true
        linkError = ""
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
        linkDeadline(20) { [weak self] in
            guard let self, self.device === peripheral else { return }
            self.resetTo("连接超时，请确认 F50 已断开蓝牙", error: true)
        }
    }

    private func attachKnown() -> Bool {
        guard let central else { return false }
        let known = central.retrieveConnectedPeripherals(withServices: [Self.serviceUUID()])
        if let first = known.first {
            record("设备已被系统连上，直接接管")
            connect(first)
            return true
        }
        return false
    }

    private func connectToKnownIdentifier(_ id: String) -> Bool {
        guard let central, let uuid = UUID(uuidString: id) else { return false }
        let matches = central.retrievePeripherals(withIdentifiers: [uuid])
        if let first = matches.first {
            connect(first)
            return true
        }
        return false
    }

    // MARK: - GATT

    private func discoverServicesNow() {
        guard let device, let central, !didDiscoverServices else { return }
        didDiscoverServices = true
        central.stopScan()
        scanning = false
        scanMode = .none
        device.discoverServices([Self.serviceUUID()])
    }

    private func didDiscoverCharacteristics(for service: CBService) {
        guard let device else { return }
        let chars = service.characteristics ?? []
        guard let cmd = chars.first(where: { $0.uuid == Self.commandUUID() }),
              let response = chars.first(where: { $0.uuid == Self.responseUUID() }),
              cmd.properties.contains(.write) || cmd.properties.contains(.writeWithoutResponse)
        else {
            resetTo("固件缺少 P4-CAN 蓝牙特征", error: true)
            return
        }
        writer = cmd
        responseChar = response
        commandWriteType = cmd.properties.contains(.write) ? .withResponse : .withoutResponse
        updater = chars.first(where: {
            $0.uuid == Self.otaUUID() && $0.properties.contains(.writeWithoutResponse)
        })
        otaAvailable = updater != nil

        let byResponse = device.maximumWriteValueLength(for: .withResponse)
        let byNoResponse = device.maximumWriteValueLength(for: .withoutResponse)
        negotiatedMtu = max(23, max(byResponse, byNoResponse) + 3)
        maxPacket = min(191, max(20, negotiatedMtu - 3))

        device.setNotifyValue(true, for: response)
    }

    private func startHello() {
        raw(kind: .hello, line: "who", timeout: 32) { [weak self] reply in
            guard let self else { return }
            guard let text = reply["reply"] as? String else {
                self.resetTo((reply["error"] as? String) ?? "固件握手失败", error: true)
                return
            }
            self.cancelLinkTimer()
            self.connected = true
            self.connecting = false
            self.apiReady = text.contains("api=1")
            for token in text.split(separator: " ") {
                if token.hasPrefix("mtu="), let mtu = Int(token.dropFirst(4)), mtu >= 23 {
                    self.negotiatedMtu = mtu
                    self.maxPacket = min(191, max(20, mtu - 3))
                }
            }
            self.nextStatusAt = 0
            self.record("已直连 P4-CAN")
            self.device?.delegate = self
            self.publishOta()
            let reply = self.connectReply
            self.connectReply = nil
            if let reply {
                var answer = self.ok()
                answer["link"] = ["address": "P4-CAN"]
                reply(answer)
            }
        }
    }

    // MARK: - Notify handling

    private func trimLine(_ data: Data) -> String {
        P4BLEProtocol.trimLine(data)
    }

    private func handleNotify(_ data: Data) {
        guard let request = current else {
            if update != nil { receiveUpdate(trimLine(data)) }
            return
        }
        if request.remaining > 0 {
            guard data.count <= request.remaining else {
                complete(failure("固件响应长度异常"))
                return
            }
            request.payload.append(data)
            request.remaining -= data.count
            return
        }

        let line = trimLine(data)
        if line.hasPrefix("err") {
            complete(failure(line))
            return
        }
        switch request.kind {
        case .hello:
            if line.hasPrefix("ok who ") {
                var answer = ok()
                answer["reply"] = line
                complete(answer)
            }
        case .status:
            if let parsed = P4BLEProtocol.parseStatus(line) {
                status = parsed
                complete(ok())
            }
        case .line, .otaBegin:
            if line.hasPrefix("ok") {
                var answer = ok()
                answer["reply"] = line
                complete(answer)
            }
        case .api:
            let parts = line.split(separator: " ").map(String.init)
            guard parts.count >= 3, parts[0] == "j", Int(parts[1]) == request.apiId else { return }
            if let header = P4BLEProtocol.parseAPIHeader(line, expectedID: request.apiId),
               request.code == nil {
                request.code = header.code
                request.remaining = header.length
            } else if parts.count == 3, parts[2] == "end", request.code != nil {
                evaluateAPIPayload(request)
            }
        }
    }

    private func evaluateAPIPayload(_ request: Request) {
        let text = String(data: request.payload, encoding: .utf8) ?? ""
        let code = request.code ?? 0
        guard (200..<300).contains(code) else {
            var message: String?
            if let object = try? JSONSerialization.jsonObject(with: request.payload) as? [String: Any],
               let raw = object["error"] as? String, !raw.isEmpty {
                message = raw
            }
            complete(failure(message ?? "固件返回 HTTP \(code)"))
            return
        }
        if request.csv {
            if text.hasPrefix("event,time_ms,detail") {
                var answer = ok()
                answer["csv"] = text
                complete(answer)
            } else {
                complete(failure("固件未返回上电时序 CSV"))
            }
            return
        }
        if request.payload.isEmpty {
            complete(ok())
            return
        }
        if let object = try? JSONSerialization.jsonObject(with: request.payload) as? [String: Any] {
            complete(object)
        } else {
            complete(failure("固件响应不是 JSON"))
        }
    }

    // MARK: - Request lifecycle

    private func complete(_ reply: [String: Any]) {
        requestTimer?.cancel()
        requestTimer = nil
        guard let request = current else { return }
        current = nil
        cmdQueue.removeAll { $0.owner == request.id }
        request.reply(reply)
    }

    private func start(kind: Kind, frames: [Data], timeout: TimeInterval, apiId: Int = 0, csv: Bool = false, reply: @escaping P4BLEReply) {
        guard current == nil, device != nil, writer != nil else {
            reply(failure("蓝牙未连接或通道正忙"))
            return
        }
        guard frames.allSatisfy({ $0.count <= maxPacket }) else {
            reply(failure("请求超过 P4 当前蓝牙单包长度"))
            return
        }
        requestSeq += 1
        let request = Request(id: requestSeq, kind: kind, reply: reply, apiId: apiId, csv: csv)
        current = request
        pairAttempts = 0
        for data in frames {
            enqueueCmd(CmdFrame(data: data, owner: request.id) { [weak self] result in
                self?.frameDone(request, result: result)
            })
        }
        requestTimer = schedule(after: timeout) { [weak self] in
            guard let self, self.current === request else { return }
            if kind == .api {
                self.enqueueCmd(CmdFrame(data: Data("apic \(request.apiId)\n".utf8), owner: -1, done: nil))
            }
            self.complete(self.failure("固件响应超时"))
        }
    }

    private func frameDone(_ request: Request, result: Int) {
        guard current === request else { return }
        if result != 0 {
            complete(failure("蓝牙写入失败（错误 \(result)）"))
            return
        }
        if request.kind == .hello {
            // The firmware may take a moment after notifications are enabled;
            // send one more "who" while the same request is still open.
            Task { @MainActor [weak self, weak request] in
                try? await Task.sleep(for: .seconds(2))
                guard let self, let request, self.current === request else { return }
                self.enqueueCmd(CmdFrame(data: Data("who\n".utf8), owner: -1, done: nil))
            }
        }
    }

    private func raw(kind: Kind, line: String, timeout: TimeInterval, reply: @escaping P4BLEReply) {
        start(kind: kind, frames: [Data((line + "\n").utf8)], timeout: timeout, reply: reply)
    }

    // MARK: - Command write queue

    private func enqueueCmd(_ frame: CmdFrame) {
        cmdQueue.append(frame)
        pumpCmd()
    }

    private func pumpCmd() {
        guard !cmdRetryHeld, cmdInFlight == nil, let device, let writer, !cmdQueue.isEmpty else { return }
        cmdRetryTimer?.cancel()
        cmdRetryTimer = nil
        var frame = cmdQueue.removeFirst()
        // A copy with the callback must stay in cmdInFlight for handleCmdWrite.
        if frame.data.count > maxPacket {
            frame = CmdFrame(data: Data(frame.data.prefix(maxPacket)), owner: frame.owner, done: frame.done)
        }
        cmdInFlight = frame
        device.writeValue(frame.data, for: writer, type: commandWriteType)
        if commandWriteType == .withoutResponse {
            // No didWriteValue callback for no-response writes. Pace them and
            // treat a dispatched write as done. (Normal firmware offers
            // with-response writes for the command characteristic.)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(20))
                guard let self, self.cmdInFlight?.owner == frame.owner,
                      self.cmdInFlight?.data == frame.data else { return }
                self.handleCmdWrite(error: nil)
            }
        }
    }

    private func handleCmdWrite(error: Error?) {
        guard let frame = cmdInFlight else {
            pumpCmd()
            return
        }
        cmdInFlight = nil
        if let error {
            let ns = error as NSError
            let pairingError = (ns.domain == CBATTErrorDomain &&
                                [CBATTError.Code.insufficientAuthentication.rawValue,
                                 CBATTError.Code.insufficientEncryption.rawValue].contains(ns.code)) ||
                               (ns.domain == CBErrorDomain && ns.code == CBError.Code.peerRemovedPairingInformation.rawValue)
            if pairingError, current != nil, pairAttempts < 8 {
                pairAttempts += 1
                if pairAttempts >= 3 { record("等待手机完成蓝牙配对（第 \(pairAttempts) 次重写）") }
                cmdRetryHeld = true
                let epoch = linkEpoch
                cmdRetryTimer = schedule(after: 1.2) { [weak self] in
                    guard let self, epoch == self.linkEpoch, self.device != nil, self.writer != nil else { return }
                    self.cmdRetryHeld = false
                    self.cmdQueue.insert(frame, at: 0)
                    self.pumpCmd()
                }
                return
            }
            complete(failure(pairingError
                             ? "手机蓝牙配对未完成：到 设置 > 蓝牙 里取消配对 P4-CAN 后再连接"
                             : "蓝牙写入失败（错误 \(error.localizedDescription)）"))
            pumpCmd()
            return
        }
        frame.done?(0)
        pumpCmd()
        if update != nil { pumpUpdate() }
    }

    private func removeQueuedFrames(owner: Int) {
        cmdQueue.removeAll { $0.owner == owner }
    }

    // MARK: - State snapshot

    private func ok() -> [String: Any] { ["ok": true] }

    private func failure(_ message: String) -> [String: Any] {
        ["ok": false, "error": message]
    }

    /// `GET /api/state` answer consumed by the original Bluetooth page.
    func stateObject() -> [String: Any] {
        let linking = !connected && (scanMode != .none || device != nil)
        let ota: [String: Any] = [
            "active": update != nil,
            "available": updater != nil,
            "sent": otaSent,
            "total": otaTotal,
            "message": otaMessage
        ]
        let state: [String: Any] = [
            "connected": connected,
            "apiReady": apiReady,
            "busy": current != nil || update != nil,
            "name": connected ? "P4-CAN" : "",
            "address": connected ? "蓝牙直连" : "",
            "mtu": maxPacket + 3,
            "status": status,
            "error": linkError,
            "ota": ota,
            "connecting": linking,
            "log": log
        ]
        return ["ok": true, "state": state]
    }

    private func publishOta() {
        otaInProgress = update != nil
        otaAvailable = updater != nil
    }

    private func record(_ message: String) {
        log.append(message)
        if log.count > 30 { log.removeFirst(log.count - 30) }
    }

    // MARK: - Timers

    private func schedule(after seconds: Double, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            action()
        }
    }

    private func scheduleMilliseconds(_ ms: Int, _ action: @escaping @MainActor () -> Void) -> Task<Void, Never> {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(ms))
            guard !Task.isCancelled else { return }
            action()
        }
    }

    private func linkDeadline(_ seconds: Double, action: @escaping @MainActor () -> Void) {
        cancelLinkTimer()
        linkTimer = schedule(after: seconds, action)
    }

    private func cancelLinkTimer() {
        linkTimer?.cancel()
        linkTimer = nil
    }

    // MARK: - Public routes used by the WebView bridge

    func route(path: String, method: String, body: String, reply: @escaping P4BLEReply) {
        // (The native/path routes are handled one layer above.)
        if update != nil, !(method == "GET" && path == "/api/state") {
            reply(failure("固件升级中，请保持蓝牙连接"))
            return
        }
        if method == "GET", path == "/api/state" {
            reply(stateObject())
            if connected, update == nil, current == nil,
               Date().timeIntervalSinceReferenceDate >= nextStatusAt {
                nextStatusAt = Date().timeIntervalSinceReferenceDate + 3
                raw(kind: .status, line: "st", timeout: 5) { _ in }
            }
            return
        }
        if method == "GET", path.hasPrefix("/api/scan?") {
            beginScan(.browse, reply: reply)
            return
        }
        if method == "POST", path == "/api/connect" {
            routeConnect(body: body, reply: reply)
            return
        }
        if method == "POST", path == "/api/disconnect" {
            resetTo("已断开", error: false)
            reply(ok())
            return
        }
        if method == "POST", path == "/api/cmd" {
            routeCommand(body: body, reply: reply)
            return
        }
        if path.hasPrefix("/b/api/") {
            api(method: method, path: String(path.dropFirst(2)), body: body, reply: reply)
            return
        }
        reply(failure("该操作不适用于蓝牙直连"))
    }

    private func routeConnect(body: String, reply: @escaping P4BLEReply) {
        guard let central else { reply(failure("本机不支持蓝牙")); return }
        let address = (try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["address"] as? String
        guard central.state == .poweredOn else {
            updateBluetoothAvailabilityError()
            reply(failure(linkError.isEmpty ? "请开启手机蓝牙" : linkError))
            return
        }
        if connected { reply(failure("蓝牙已连接")); return }
        if device != nil || scanMode != .none {
            if scanMode == .browse {
                reply(failure("正在扫描设备，请稍后重试")); return
            }
            if let address { preferredAddress = address }
            connectReply = reply
            return
        }
        connectReply = reply
        if let address, let candidate = found[address] {
            preferredAddress = nil
            scanMode = .none
            scanning = false
            central.stopScan()
            connect(candidate.peripheral)
            return
        }
        if let address {
            preferredAddress = address
            if connectToKnownIdentifier(address) { return }
            // retrievePeripherals may know it even before scanning; otherwise scan.
        } else if attachKnown() {
            return
        }
        beginScan(.connect, reply: nil)
    }

    private func routeCommand(body: String, reply: @escaping P4BLEReply) {
        let object = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
        let line = object?["line"] as? String ?? ""
        let allowed = line.range(
            of: #"^set ((hs|fog|amb|perm|ash)=[01]|ambp=[0-9]+)( ((hs|fog|amb|perm|ash)=[01]|ambp=[0-9]+))*$"#,
            options: .regularExpression
        ) != nil
        guard allowed else { reply(failure("不支持该命令")); return }
        raw(kind: .line, line: line, timeout: 5) { [weak self] response in
            guard let self else { return }
            if response["ok"] as? Bool != true { reply(response); return }
            self.nextStatusAt = Date().timeIntervalSinceReferenceDate + 3
            self.raw(kind: .status, line: "st", timeout: 5) { response in
                if response["ok"] as? Bool != true {
                    reply(self.failure("命令已发送，但未读到固件状态"))
                    return
                }
                var answer = self.ok()
                answer["status"] = self.status
                reply(answer)
            }
        }
    }

    // MARK: - HTTP-over-BLE API tunnel

    private func api(method: String, path: String, body: String, reply: @escaping P4BLEReply) {
        guard connected, apiReady else {
            reply(failure("P4-CAN 蓝牙控制通道未就绪")); return
        }
        let apiId = (sequence % 99) + 1
        guard let frames = P4BLEProtocol.apiRequestFrames(
            method: method, path: path, body: body, apiId: apiId, maxPacket: maxPacket
        ) else {
            reply(failure("请求超过 P4 当前蓝牙单包长度或格式不受支持")); return
        }
        sequence = apiId
        start(kind: .api, frames: frames, timeout: 25,
              apiId: apiId, csv: path == "/api/system/boot-capture.csv", reply: reply)
    }

    // MARK: - Reset

    private func resetTo(_ message: String, error: Bool) {
        linkEpoch += 1
        pickWork?.cancel(); pickWork = nil
        preferredAddress = nil
        if update != nil { finishUpdate(error: message, abort: false) }
        central?.stopScan()
        scanMode = .none
        scanning = false
        if let device, let central {
            central.cancelPeripheralConnection(device)
        }
        device = nil
        writer = nil
        responseChar = nil
        updater = nil
        otaAvailable = false
        connected = false
        apiReady = false
        connecting = false
        otaFinished = false
        didDiscoverServices = true
        status = [:]
        linkError = error ? message : ""
        cancelLinkTimer()
        requestTimer?.cancel(); requestTimer = nil
        cmdRetryTimer?.cancel(); cmdRetryTimer = nil
        cmdQueue.removeAll()
        cmdInFlight = nil
        cmdRetryHeld = false
        if let request = current {
            current = nil
            request.reply(failure(message))
        }
        let reply = connectReply
        connectReply = nil
        if let reply { reply(failure(message)) }
        if let browse = browseReply {
            browseReply = nil
            browse(failure(message))
        }
        record(message)
        publishOta()
    }

    // MARK: - OTA (port of FirmwareUpdate flow)

    var canUpdate: Bool { connected && updater != nil && update == nil }

    func beginUpdate(data: Data, reply: @escaping P4BLEReply) {
        guard canUpdate, device != nil, let updater else {
            reply(failure("蓝牙 OTA 通道未就绪")); return
        }
        guard current == nil, cmdInFlight == nil, cmdQueue.isEmpty else {
            reply(failure("蓝牙正忙，请稍后重试")); return
        }
        let overhead = 4
        let mtuLimit = max(20, negotiatedMtu - 3) - overhead
        var chunk = min(otaMaxChunk, mtuLimit)
        if let device {
            let length = device.maximumWriteValueLength(for: .withoutResponse)
            if updater.properties.contains(.writeWithoutResponse) {
                chunk = min(chunk, max(0, length - overhead))
            }
        }
        guard chunk >= 16 else {
            reply(failure("蓝牙写入长度不足")); return
        }
        let fu = FirmwareUpdate(data: data, chunk: min(chunk, otaMaxChunk))
        otaFinished = false
        otaSent = 0
        otaTotal = data.count
        otaMessage = "正在准备升级"
        otaOutstanding = 0
        update = fu
        publishOta()
        let crc = P4BLEProtocol.crc32Hex(data)
        raw(kind: .otaBegin, line: "ota begin size=\(data.count) crc=\(crc)", timeout: 5) { [weak self] response in
            guard let self else { return }
            guard self.update === fu else {
                reply(self.failure(self.otaMessage.isEmpty ? "升级已中止" : self.otaMessage)); return
            }
            guard let text = response["reply"] as? String else {
                let message = (response["error"] as? String) ?? "固件拒绝升级"
                self.finishUpdate(error: message, abort: true)
                reply(self.failure(message)); return
            }
            for token in text.split(separator: " ") where token.hasPrefix("mtu=") {
                if let mtu = Int(token.dropFirst(4)), mtu >= 23 {
                    fu.chunk = min(fu.chunk, max(16, mtu - 7))
                }
            }
            self.record("开始蓝牙 OTA")
            self.otaMessage = "正在检查首包"
            reply(self.ok())
            self.publishOta()
            self.pumpUpdate()
        }
    }

    private func queryUpdate() {
        guard let fu = update, !fu.waitingForStatus else { return }
        fu.waitingForStatus = true
        otaCommand("ota status")
        otaTimer?.cancel()
        otaTimer = schedule(after: 5) { [weak self] in
            self?.finishUpdate(error: "没有收到固件升级状态，升级中止", abort: true)
        }
    }

    private func otaCommand(_ line: String) {
        enqueueCmd(CmdFrame(data: Data((line + "\n").utf8), owner: -1, done: nil))
    }

    private func pumpUpdate() {
        guard let fu = update, let device, current == nil,
              !fu.paused, !fu.waitingForStatus, cmdInFlight == nil, cmdQueue.isEmpty else { return }

        if !fu.primed {
            if fu.cursor == 0 {
                if otaOutstanding == 0 {
                    sendUpdateFrame(fu, 0)
                    otaTimer?.cancel()
                    otaTimer = scheduleMilliseconds(550) { [weak self] in self?.queryUpdate() }
                    return
                }
                otaTimer?.cancel()
                otaTimer = scheduleMilliseconds(200) { [weak self] in self?.pumpUpdate() }
                return
            }
            otaTimer?.cancel()
            otaTimer = scheduleMilliseconds(200) { [weak self] in self?.pumpUpdate() }
            return
        }

        let now = Date().timeIntervalSinceReferenceDate
        if now - fu.lastProgress > (fu.cursor == fu.data.count ? 45 : 12) {
            queryUpdate()
            return
        }
        var sent = 0
        while sent < 24, device.canSendWriteWithoutResponse,
              otaOutstanding < otaMaxInFlight,
              fu.cursor < fu.data.count {
            let remainingBeforeWindow = 4096 - (fu.cursor - fu.written)
            let count = min(fu.chunk, fu.data.count - fu.cursor, remainingBeforeWindow)
            guard count > 0, sendUpdateFrame(fu, count) else { break }
            sent += 1
        }
        if fu.cursor == fu.data.count {
            otaMessage = "文件已发送，等待固件校验与重启"
            publishOta()
        }
        otaTimer?.cancel()
        otaTimer = scheduleMilliseconds(fu.cursor == fu.data.count ? 500 : 75) { [weak self] in self?.pumpUpdate() }
    }

    @discardableResult
    private func sendUpdateFrame(_ fu: FirmwareUpdate, _ requested: Int) -> Bool {
        guard let device, let updater, fu.cursor < fu.data.count else { return false }
        let count = min(requested > 0 ? requested : fu.chunk, fu.data.count - fu.cursor)
        guard count > 0 else { return false }
        let offset = fu.cursor
        var frame = Data()
        frame.append(UInt8(offset & 0xff))
        frame.append(UInt8((offset >> 8) & 0xff))
        frame.append(UInt8((offset >> 16) & 0xff))
        frame.append(UInt8((offset >> 24) & 0xff))
        frame.append(fu.data.subdata(in: offset..<(offset + count)))
        device.writeValue(frame, for: updater, type: .withoutResponse)
        fu.cursor += count
        otaOutstanding += 1
        // There is no didWrite callback for no-response writes. Once the
        // peripheral says it can accept data again, or after a short pace,
        // release the in-flight budget.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(45))
            guard let self, self.otaOutstanding > 0 else { return }
            self.otaOutstanding -= 1
            self.pumpUpdate()
        }
        return true
    }

    private func receiveUpdate(_ line: String) {
        guard let fu = update else { return }
        if line.hasPrefix("ok ota done") {
            otaSent = otaTotal
            finishUpdate(error: nil, abort: false)
            return
        }
        if line.hasPrefix("err ota") {
            if let range = line.range(of: "expect=") {
                let digits = line[range.upperBound...].prefix { $0.isNumber }
                if let expect = Int(digits), expect >= 0, expect <= fu.cursor, fu.primed {
                    fu.cursor = expect
                    fu.written = min(fu.written, expect)
                    fu.paused = true
                    if !fu.waitingForStatus {
                        otaTimer?.cancel()
                        otaTimer = scheduleMilliseconds(200) { [weak self] in
                            guard let self, let fu = self.update else { return }
                            fu.paused = false
                            self.pumpUpdate()
                        }
                    }
                    return
                }
            }
            finishUpdate(error: line, abort: true)
            return
        }
        let isStatus = line.hasPrefix("ok ota status ")
        guard let parsed = P4BLEProtocol.parseOTAProgress(line), parsed.total == fu.data.count else { return }
        let progress = parsed.sent
        if isStatus, fu.waitingForStatus {
            otaTimer?.cancel()
            fu.waitingForStatus = false
            fu.paused = false
            if !fu.primed {
                if progress == 0 {
                    fu.primeAttempts += 1
                    if fu.primeAttempts >= 4 {
                        finishUpdate(error: "固件没有写入首包", abort: true); return
                    }
                    fu.chunk = max(16, fu.chunk / 2)
                    fu.cursor = 0
                    pumpUpdate(); return
                }
                fu.primed = true
            } else if progress <= fu.written {
                finishUpdate(error: progress == fu.data.count ? "未收到升级完成确认，请重新连接检查固件版本" : "固件写入进度停止", abort: true)
                return
            }
            fu.cursor = progress
        } else if isStatus {
            return
        }
        if progress > fu.written {
            fu.written = progress
            otaSent = progress
            fu.lastProgress = Date().timeIntervalSinceReferenceDate
            otaMessage = "正在写入固件"
            publishOta()
        }
        if !fu.primed || fu.waitingForStatus { return }
        pumpUpdate()
    }

    private func finishUpdate(error: String?, abort: Bool) {
        guard update != nil else { return }
        update = nil
        otaTimer?.cancel(); otaTimer = nil
        otaOutstanding = 0
        nextStatusAt = Date().timeIntervalSinceReferenceDate + 2
        if let error {
            otaMessage = "升级失败：\(error)"
            if abort { otaCommand("ota abort") }
        } else {
            otaMessage = "升级完成，等待 P4 重启并重连"
            otaFinished = true
        }
        record(otaMessage)
        publishOta()
    }
}

// MARK: - HTTP-over-BLE client used by the native app transport

extension P4BLELink {
    /// True only when the tunnel has completed the `who` handshake and reported
    /// `api=1`. The connection section and console use the same condition.
    var transportReady: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["P4CAN_BLE_HYBRID_MOCK"] == "1" { return true }
        #endif
        return connected && apiReady
    }

    /// Perform an API call through the existing JSON response path. This is
    /// used by `P4APIClient` as its Bluetooth fallback, so native controls keep
    /// working without Wi-Fi. `pathWithQuery` starts with `/api/…`.
    func hybridRequestJSON(method: String, pathWithQuery: String, body: String = "") async -> Result<P4JSON, P4APIError> {
        #if DEBUG
        // DEBUG-only end-to-end exercise of the Wi-Fi → BLE fallback policy:
        // once the Wi-Fi request fails, P4APIClient calls this method. With
        // P4CAN_BLE_HYBRID_MOCK=1 the "BLE tunnel" is backed by the local HTTP
        // mock so the app itself can demonstrate switching and Wi-Fi priority.
        // Release builds never take this branch.
        if ProcessInfo.processInfo.environment["P4CAN_BLE_HYBRID_MOCK"] == "1" {
            guard let url = URL(string: "http://127.0.0.1:8080" + pathWithQuery) else {
                return .failure(P4APIError(message: "无效的 mock 地址"))
            }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.timeoutInterval = 10
            if !body.isEmpty {
                request.httpBody = Data(body.utf8)
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(code) else {
                    return .failure(P4APIError(message: "mock HTTP \(code)", status: code))
                }
                let json = try JSONDecoder().decode(P4JSON.self, from: data)
                return .success(json)
            } catch {
                return .failure(P4APIError(message: "BLE mock 不可用：\(error.localizedDescription)"))
            }
        }
        #endif
        return await withCheckedContinuation { continuation in
            route(path: "/b" + pathWithQuery, method: method, body: body) { answer in
                if answer["ok"] as? Bool == false {
                    let message = (answer["error"] as? String) ?? "蓝牙请求失败"
                    let isAuth = message == "auth-required" || message.contains("encrypted-link-required")
                    continuation.resume(returning: .failure(P4APIError(
                        message: message,
                        status: isAuth ? 401 : nil,
                        deviceError: isAuth ? message : nil
                    )))
                    return
                }
                guard let data = try? JSONSerialization.data(withJSONObject: answer),
                      let json = try? JSONDecoder().decode(P4JSON.self, from: data)
                else {
                    continuation.resume(returning: .failure(P4APIError(message: "蓝牙响应不是 JSON")))
                    return
                }
                continuation.resume(returning: .success(json))
            }
        }
    }
}

// MARK: - CoreBluetooth delegate callbacks

// The manager and peripherals use the main queue. `assumeIsolated` enters the
// main actor synchronously instead of passing non-Sendable CoreBluetooth
// objects across a concurrency boundary (same pattern as TSL9BLE).
extension P4BLELink: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            self.updateBluetoothAvailabilityError()
            if central.state == .poweredOn {
                if self.autoConnectWanted { self.resumeHost() }
            } else if central.state != .unknown {
                self.scanning = false
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let rssi = RSSI.intValue
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? ""
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let matches = name == "P4-CAN" || services.contains(Self.serviceUUID())
        guard matches, rssi != 127 else { return }
        MainActor.assumeIsolated {
            self.handleDiscovered(peripheral: peripheral, rssi: rssi)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: self.lastDeviceKey)
            self.didDiscoverServices = false
            self.negotiatedMtu = 23
            self.maxPacket = 20
            self.connecting = true
            self.cancelLinkTimer()
            self.discoverServicesNow()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            self.resetTo("蓝牙连接失败：\(error?.localizedDescription ?? "未知错误")", error: true)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            let wasFinished = self.otaFinished
            if wasFinished {
                self.resetTo("固件已写入，等待 P4 重启", error: false)
                self.otaFinished = false
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    guard let self, self.connected == false, self.device == nil, self.autoConnectWanted else { return }
                    self.didTryStartup = false
                    self.resumeHost()
                }
            } else if error != nil {
                self.resetTo("P4-CAN 已断开蓝牙（错误 \(error!.localizedDescription)）", error: true)
            } else {
                self.resetTo("P4-CAN 已断开蓝牙", error: true)
            }
        }
    }
}

extension P4BLELink: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            guard error == nil,
                  let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID() }) else {
                self.resetTo("找不到 P4-CAN 服务", error: true); return
            }
            peripheral.discoverCharacteristics(
                [Self.commandUUID(), Self.responseUUID(), Self.otaUUID()], for: service
            )
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            guard error == nil else {
                self.resetTo("找不到 P4-CAN 服务", error: true); return
            }
            self.didDiscoverCharacteristics(for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard self.device === peripheral, characteristic.uuid == Self.responseUUID() else { return }
            if let error {
                self.resetTo("无法订阅固件响应：\(error.localizedDescription)", error: true)
                return
            }
            if characteristic.isNotifying {
                self.startHello()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == Self.responseUUID(), let data = characteristic.value else { return }
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            self.handleNotify(data)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            if characteristic.uuid == Self.commandUUID() {
                self.handleCmdWrite(error: error)
            } else if characteristic.uuid == Self.otaUUID() {
                self.otaOutstanding = max(0, self.otaOutstanding - 1)
                self.pumpCmd()
                if self.update != nil { self.pumpUpdate() }
            }
        }
    }

    nonisolated func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard self.device === peripheral else { return }
            self.pumpCmd()
            if self.update != nil { self.pumpUpdate() }
        }
    }
}
