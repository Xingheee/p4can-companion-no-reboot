import UIKit
import UniformTypeIdentifiers

/// Native half of the original Bluetooth console's JavaScript bridge.
///
/// `BluetoothConsole.html` (the exact page shipped in baicyber's iOS 3.17.1
/// Bluetooth app) calls
/// `window.webkit.messageHandlers.p4.postMessage({path,method,body})` and awaits
/// a JSON object. This router provides the local/native endpoints, and forwards
/// everything else to `P4BLELink`'s HTTP-over-BLE tunnel.
@MainActor
final class P4BluetoothBridge: NSObject {
    typealias JSReply = (Any?, String?) -> Void

    let link: P4BLELink
    private let defaults = UserDefaults.standard

    private static let appearanceKey = "p4can.ble.appearance"
    private static let clusterLayoutKey = "p4can.ble.clusterLayout"
    private static let clusterStyleKey = "p4can.ble.clusterStyle"
    private static let buttonMappingsKey = "p4can.ble.buttonMappings"
    private static let firmwareCacheKey = "p4can.ble.firmwareCache"

    private static let clusterStyles: Set<String> = [
        "tunnel", "burst", "ring", "minimal", "track", "plaid", "hyper", "pulse", "rift",
        "eclipse", "vector", "aurora"
    ]
    private static let buttonActions: Set<String> = [
        "none", "refresh", "ambient", "preheat", "preheat-on", "preheat-off", "left", "right"
    ]
    private static let defaultMappings: [[String]] = [
        ["refresh", "ambient", "preheat"], ["none", "none", "none"],
        ["none", "none", "none"], ["none", "none", "none"]
    ]
    private static let firmwareURL = URL(string: "https://api.github.com/repos/baicyber/P4can-No-Reboot/releases/latest")!

    private var firmwareChecking = false
    private var downloadActive = false
    private var downloadReceived = 0
    private var downloadTotal = 0
    private var downloadName = ""
    private var documentPicker: P4DocumentPicker?

    init(link: P4BLELink) {
        self.link = link
        super.init()
    }

    // MARK: - Entry point

    func handle(_ messageBody: Any, reply: @escaping JSReply) {
        guard let dictionary = messageBody as? [String: Any],
              let path = dictionary["path"] as? String,
              let method = dictionary["method"] as? String
        else {
            reply(failure("无效请求"), nil)
            return
        }
        let body = dictionary["body"] as? String ?? ""
        #if DEBUG
        // UI verification hook: with P4CAN_BLE_PREVIEW=1 the original console
        // page is fed by the local HTTP mock, which lets us exercise the
        // WebView/bridge without a Bluetooth radio. The real BLE state machine
        // is never bypassed when the variable is absent.
        if handlePreviewIfNeeded(path: path, method: method, body: body, reply: reply) {
            return
        }
        #endif
        if path.hasPrefix("/native/ui-update/") {
            handleInterfaceUpdate(path: path, method: method, reply: reply)
            return
        }
        if path == "/native/open-url" {
            handleOpenURL(method: method, body: body, reply: reply)
            return
        }
        if path.hasPrefix("/native/firmware/latest") {
            checkLatestFirmware(force: path.contains("force=1")) { payload, error in
                if let payload {
                    reply(payload, nil)
                } else {
                    reply(self.failure(error ?? "无法读取最新固件版本"), nil)
                }
            }
            return
        }
        if path == "/native/open-author-alipay" {
            handleAuthorAlipay(method: method, body: body, reply: reply)
            return
        }
        if path == "/app/export-reboot-record" || path == "/app/export-boot-csv" {
            handleExport(path: path, body: body, reply: reply)
            return
        }
        if path == "/native/appearance" {
            handleAppearance(method: method, body: body, reply: reply)
            return
        }
        if path == "/native/cluster-awake", method == "POST" {
            handleClusterAwake(body: body, reply: reply)
            return
        }
        if path == "/native/cluster-layout" {
            handleClusterLayout(method: method, body: body, reply: reply)
            return
        }
        if path == "/native/cluster-style" {
            handleClusterStyle(method: method, body: body, reply: reply)
            return
        }
        if path == "/native/button-mappings" {
            handleButtonMappings(method: method, body: body, reply: reply)
            return
        }
        if path == "/native/ota/download-status", method == "GET" {
            var answer = ok()
            answer["active"] = downloadActive
            answer["received"] = downloadReceived
            answer["total"] = downloadTotal
            answer["name"] = downloadName
            reply(answer, nil)
            return
        }
        if path == "/native/ota/download", method == "POST" {
            startFirmwareDownload(reply: reply)
            return
        }
        if path == "/native/ota/pick", method == "POST" {
            pickFirmware(reply: reply)
            return
        }
        // /api/state, /api/scan, /api/connect, /api/disconnect, /api/cmd and
        // /b/api/* all live in the BLE link.
        link.route(path: path, method: method, body: body) { answer in
            reply(answer, nil)
        }
    }

    // MARK: - Small helpers

    private func ok() -> [String: Any] { ["ok": true] }

    private func failure(_ message: String) -> [String: Any] {
        ["ok": false, "error": message]
    }

    private func jsonObject(_ body: String) -> Any? {
        guard let data = body.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func jsonString(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let string = String(data: data, encoding: .utf8) else { return nil }
        return string
    }

    // MARK: - Appearance / cluster / button mappings

    private func handleAppearance(method: String, body: String, reply: JSReply) {
        if method == "GET" {
            var answer = ok()
            answer["mode"] = defaults.string(forKey: Self.appearanceKey) ?? "system"
            reply(answer, nil)
            return
        }
        let mode = (jsonObject(body) as? [String: Any])?["mode"] as? String
        guard method == "POST", let mode, ["system", "light", "dark"].contains(mode) else {
            reply(failure("无效的外观选项"), nil)
            return
        }
        defaults.set(mode, forKey: Self.appearanceKey)
        var answer = ok()
        answer["mode"] = mode
        reply(answer, nil)
    }

    private func handleClusterAwake(body: String, reply: JSReply) {
        guard let awake = (jsonObject(body) as? [String: Any])?["awake"] as? Bool else {
            reply(failure("无效的常亮设置"), nil)
            return
        }
        UIApplication.shared.isIdleTimerDisabled = awake
        reply(ok(), nil)
    }

    private func handleClusterLayout(method: String, body: String, reply: JSReply) {
        if method == "GET" {
            let layout: Any
            if let string = defaults.string(forKey: Self.clusterLayoutKey),
               let data = string.data(using: .utf8),
               let stored = try? JSONSerialization.jsonObject(with: data) {
                layout = stored
            } else {
                layout = ["hidden": [String: Any](), "positions": [String: Any](), "speedOffset": 0]
            }
            var answer = ok()
            answer["layout"] = layout
            reply(answer, nil)
            return
        }
        guard method == "POST",
              let object = jsonObject(body) as? [String: Any],
              let hidden = object["hidden"] as? [String: Any],
              let positions = object["positions"] as? [String: Any],
              hidden.values.allSatisfy({ $0 is Bool }),
              positions.values.allSatisfy({ value in
                  guard let value = value as? String else { return false }
                  return ["auto", "left", "center", "right"].contains(value)
              })
        else {
            reply(failure("无效的仪表台设置"), nil)
            return
        }
        let speedOffset = (object["speedOffset"] as? NSNumber)?.doubleValue ?? 0
        guard (-20...20).contains(speedOffset) else {
            reply(failure("车速偏移超出允许范围"), nil)
            return
        }
        let clean: [String: Any] = [
            "hidden": hidden, "positions": positions, "speedOffset": speedOffset
        ]
        guard let encoded = jsonString(clean) else {
            reply(failure("无效的仪表台设置"), nil)
            return
        }
        defaults.set(encoded, forKey: Self.clusterLayoutKey)
        reply(ok(), nil)
    }

    private func handleClusterStyle(method: String, body: String, reply: JSReply) {
        if method == "GET" {
            var answer = ok()
            answer["style"] = defaults.string(forKey: Self.clusterStyleKey) ?? "tunnel"
            reply(answer, nil)
            return
        }
        let style = (jsonObject(body) as? [String: Any])?["style"] as? String
        guard method == "POST", let style, Self.clusterStyles.contains(style) else {
            reply(failure("无效的码表样式"), nil)
            return
        }
        defaults.set(style, forKey: Self.clusterStyleKey)
        var answer = ok()
        answer["style"] = style
        reply(answer, nil)
    }

    private var storedMappings: [[String]] {
        guard let string = defaults.string(forKey: Self.buttonMappingsKey),
              let data = string.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]],
              rows.count == 4,
              rows.allSatisfy({ $0.count == 3 && $0.allSatisfy(Self.buttonActions.contains) })
        else { return Self.defaultMappings }
        return rows
    }

    private func handleButtonMappings(method: String, body: String, reply: JSReply) {
        if method == "GET" {
            var answer = ok()
            answer["mappings"] = storedMappings
            reply(answer, nil)
            return
        }
        guard method == "POST",
              let rows = jsonObject(body) as? [[String]],
              rows.count == 4,
              rows.allSatisfy({ $0.count == 3 && $0.allSatisfy(Self.buttonActions.contains) }),
              let encoded = jsonString(rows)
        else {
            reply(failure("无效的按键配置"), nil)
            return
        }
        defaults.set(encoded, forKey: Self.buttonMappingsKey)
        var answer = ok()
        answer["mappings"] = rows
        reply(answer, nil)
    }

    // MARK: - Interface update

    /// The original app auto-updates its bundled HTML from a signed GitHub
    /// manifest. That's an app-update mechanism, not BLE control; this port
    /// keeps the bundled v3.17.1 console and tells the page that no newer
    /// interface resource is available.
    private var currentInterface: [String: Any] {
        var answer = ok()
        answer["version"] = 0
        answer["logTitle"] = "日志"
        answer["compactLink"] = false
        return answer
    }

    private func handleInterfaceUpdate(path: String, method: String, reply: JSReply) {
        switch (method, path) {
        case ("POST", "/native/ui-update/ready"), ("GET", "/native/ui-update/current"):
            reply(currentInterface, nil)
        case ("GET", "/native/ui-update/check"), ("GET", "/native/ui-update/check-manual"):
            var answer = currentInterface
            answer["available"] = false
            answer["ignored"] = false
            reply(answer, nil)
        case ("POST", "/native/ui-update/apply"), ("POST", "/native/ui-update/ignore"):
            reply(currentInterface, nil)
        case ("POST", "/native/ui-update/reset"):
            reply(currentInterface, nil)
        default:
            reply(failure("不支持的界面更新操作"), nil)
        }
    }

    // MARK: - Open URL / author

    private func handleOpenURL(method: String, body: String, reply: @escaping JSReply) {
        let raw = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard method == "POST", let url = URL(string: raw),
              url.scheme == "https", url.host == "github.com",
              url.user == nil, url.port == nil,
              let path = url.path as String?, path.hasPrefix("/baicyber/P4can-No-Reboot")
        else {
            reply(failure("链接无效"), nil)
            return
        }
        UIApplication.shared.open(url, options: [:]) { accepted in
            Task { @MainActor in
                reply(accepted ? self.ok() : self.failure("无法打开浏览器"), nil)
            }
        }
    }

    private func handleAuthorAlipay(method: String, body: String, reply: @escaping JSReply) {
        let raw = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard method == "POST", let url = URL(string: raw),
              url.scheme == "https", url.host == "qr.alipay.com",
              url.user == nil, url.port == nil, let path = url.path as String?, !path.isEmpty
        else {
            reply(failure("支付宝收款链接无效"), nil)
            return
        }
        UIApplication.shared.open(url, options: [:]) { accepted in
            Task { @MainActor in
                reply(accepted ? self.ok() : self.failure("无法打开支付宝，请确认已安装支付宝"), nil)
            }
        }
    }

    // MARK: - Exports

    private func handleExport(path: String, body: String, reply: JSReply) {
        guard !body.isEmpty, body.utf8.count <= 65_536,
              let target = topViewController() else {
            reply(failure("无法导出重启记录"), nil)
            return
        }
        let isCSV = path == "/app/export-boot-csv"
        let fileName = isCSV ? "P4-CAN_boot_capture.csv" : "P4-CAN-reboot-record.json"
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("p4can-exports-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent(fileName)
            try Data(body.utf8).write(to: file, options: .atomic)
            let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            if let popover = share.popoverPresentationController {
                popover.sourceView = target.view
                popover.sourceRect = CGRect(x: target.view.bounds.midX, y: target.view.bounds.midY,
                                            width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            target.present(share, animated: true)
            reply(ok(), nil)
        } catch {
            reply(failure(error.localizedDescription), nil)
        }
    }

    // MARK: - Firmware latest / download

    private func checkLatestFirmware(force: Bool,
                                     completion: @escaping (_ payload: [String: Any]?, _ error: String?) -> Void) {
        let now = Date().timeIntervalSince1970
        let cached = defaults.dictionary(forKey: Self.firmwareCacheKey)
        if !force, let cached, now - (cached["fetchedAt"] as? Double ?? 0) < 1500,
           let ota = cached["ota"] as? String, !ota.isEmpty {
            completion(cachedPayload(cached), nil)
            return
        }
        if firmwareChecking {
            if let cached, let ota = cached["ota"] as? String, !ota.isEmpty {
                completion(cachedPayload(cached), nil)
            } else {
                completion(nil, "正在检查固件版本")
            }
            return
        }
        firmwareChecking = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                var request = URLRequest(url: Self.firmwareURL)
                request.timeoutInterval = 12
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("P4-CAN-Companion", forHTTPHeaderField: "User-Agent")
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = object["tag_name"] as? String, !tag.isEmpty,
                      let url = object["html_url"] as? String, url.hasPrefix("https://github.com/")
                else { throw URLError(.badServerResponse) }
                let assets = object["assets"] as? [[String: Any]] ?? []
                var chosen: [String: Any]?
                for asset in assets {
                    let name = asset["name"] as? String ?? ""
                    guard name.hasSuffix("-ota.bin") else { continue }
                    if chosen == nil { chosen = asset }
                    if name.contains("rev3-32m") { chosen = asset; break }
                }
                let payload: [String: Any] = [
                    "tag": tag, "url": url,
                    "ota": chosen?["browser_download_url"] as? String ?? "",
                    "otaName": chosen?["name"] as? String ?? "",
                    "otaSize": chosen?["size"] as? Int ?? 0
                ]
                var cachedObject = payload
                cachedObject["fetchedAt"] = Date().timeIntervalSince1970
                self.defaults.set(cachedObject, forKey: Self.firmwareCacheKey)
                self.firmwareChecking = false
                completion(self.cachedPayload(payload), nil)
            } catch {
                self.firmwareChecking = false
                if let cached, let ota = cached["ota"] as? String, !ota.isEmpty {
                    var stale = self.cachedPayload(cached)
                    stale["stale"] = true
                    completion(stale, nil)
                } else {
                    completion(nil, "无法读取最新固件版本")
                }
            }
        }
    }

    private func cachedPayload(_ cached: [String: Any]) -> [String: Any] {
        var payload = ok()
        for key in ["tag", "url", "ota", "otaName", "otaSize"] {
            if let value = cached[key] { payload[key] = value }
        }
        return payload
    }

    private func startFirmwareDownload(reply: @escaping JSReply) {
        guard link.canUpdate, !downloadActive, documentPicker == nil else {
            reply(failure("请连接支持蓝牙 OTA 的 P4，等待当前操作结束"), nil)
            return
        }
        checkLatestFirmware(force: false) { [weak self] payload, error in
            guard let self else { return }
            if let error { reply(self.failure(error), nil); return }
            guard let payload, payload["stale"] as? Bool != true,
                  let ota = payload["ota"] as? String, let url = URL(string: ota),
                  url.scheme == "https",
                  (url.host == "github.com" || url.host == "objects.githubusercontent.com"),
                  let path = url.path as String?,
                  path.hasPrefix("/baicyber/P4can-No-Reboot/releases/download/")
            else {
                reply(self.failure("没有可下载的固件包"), nil)
                return
            }
            let name = (payload["otaName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? url.lastPathComponent
            self.downloadActive = true
            self.downloadReceived = 0
            self.downloadTotal = payload["otaSize"] as? Int ?? 0
            self.downloadName = name
            self.downloadFirmware(at: url, reply: reply)
        }
    }

    private func downloadFirmware(at url: URL, reply: @escaping JSReply) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 45
                request.setValue("P4-CAN-Companion", forHTTPHeaderField: "User-Agent")
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }
                if http.expectedContentLength > 0 { self.downloadTotal = Int(http.expectedContentLength) }
                var data = Data()
                data.reserveCapacity(max(0, self.downloadTotal))
                var received = 0
                for try await byte in bytes {
                    data.append(byte)
                    received += 1
                    self.downloadReceived = received
                    if received > 8_388_608 { throw NSError(domain: "P4BluetoothBridge", code: 1, userInfo: [NSLocalizedDescriptionKey: "固件文件超过 8 MB"]) }
                }
                self.downloadReceived = received
                self.downloadActive = false
                guard data.count >= 1024, data.first == 0xE9 else {
                    reply(self.failure("下载的固件不是受支持的 ESP OTA 镜像"), nil)
                    return
                }
                self.confirmFirmwareAndFlash(data, reply: reply)
            } catch {
                self.downloadActive = false
                reply(self.failure("下载失败：\(error.localizedDescription)"), nil)
            }
        }
    }

    private func confirmFirmwareAndFlash(_ data: Data, reply: @escaping JSReply) {
        guard let target = topViewController() else {
            reply(failure("无法打开升级确认"), nil)
            return
        }
        let alert = UIAlertController(
            title: "升级 P4-CAN",
            message: "\(downloadName)\n确认固件型号正确。升级期间请保持供电并留在 App 内。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
            reply(["ok": true, "cancelled": true], nil)
        })
        alert.addAction(UIAlertAction(title: "开始升级", style: .default) { [weak self] _ in
            guard let self else { return }
            self.link.beginUpdate(data: data) { answer in reply(answer, nil) }
        })
        target.present(alert, animated: true)
    }

    private func pickFirmware(reply: @escaping JSReply) {
        guard link.canUpdate, documentPicker == nil else {
            reply(failure("请连接支持蓝牙 OTA 的 P4，等待当前操作结束"), nil)
            return
        }
        guard let target = topViewController() else {
            reply(failure("无法打开文件选择器"), nil)
            return
        }
        let picker = P4DocumentPicker { [weak self] result in
            guard let self else { return }
            self.documentPicker = nil
            switch result {
            case .success(nil):
                reply(["ok": true, "cancelled": true], nil)
            case .failure(let error):
                reply(self.failure(error.localizedDescription), nil)
            case .success(let data?):
                guard data.count >= 1024, data.count <= 8_388_608, data.first == 0xE9 else {
                    reply(self.failure("选择的固件不是受支持的 ESP OTA 镜像"), nil)
                    return
                }
                self.downloadName = "已选择的固件"
                self.confirmFirmwareAndFlash(data, reply: reply)
            }
        }
        documentPicker = picker
        picker.present(from: target)
    }

    // MARK: - Top view controller

    #if DEBUG
    private var previewConnected = true

    private func previewStatus() -> [String: String] {
        [
            "fw": "v3.29.3-v99-mock", "up": "2 时 5 分", "heap": "184320", "can": "1",
            "perm": "1", "hs": "1", "fog": "0", "amb": "0", "ambp": "5", "ash": "0",
            "ota": "0", "ws": "0", "wsp": "0"
        ]
    }

    private func previewState() -> [String: Any] {
        let state: [String: Any] = [
            "connected": previewConnected, "apiReady": true, "busy": false,
            "name": "P4-CAN (mock)", "address": "127.0.0.1:8080", "mtu": 247,
            "status": previewStatus(), "error": "", "ota": [
                "active": false, "available": false, "sent": 0, "total": 0, "message": ""
            ],
            "connecting": false,
            "log": ["本机 mock 蓝牙预览", "P4can-No-Reboot v3.29.3-v99-mock"]
        ]
        var answer = ok()
        answer["state"] = state
        return answer
    }

    /// Returns true if this is a bridge API path handled by the DEBUG mock.
    private func handlePreviewIfNeeded(path: String, method: String, body: String,
                                       reply: @escaping JSReply) -> Bool {
        guard ProcessInfo.processInfo.environment["P4CAN_BLE_PREVIEW"] == "1" else { return false }
        guard path == "/api/state" || path.hasPrefix("/api/scan?") || path == "/api/connect"
                || path == "/api/disconnect" || path == "/api/cmd" || path.hasPrefix("/b/api/")
        else { return false }

        if path == "/api/state" {
            reply(previewState(), nil); return true
        }
        if path.hasPrefix("/api/scan?") {
            var answer = ok()
            answer["devices"] = [[
                "address": "00000000-0000-0000-0000-000000000000",
                "name": "P4-CAN (mock)", "rssi": -48
            ]]
            reply(answer, nil); return true
        }
        if path == "/api/connect" {
            previewConnected = true
            var answer = ok()
            answer["link"] = ["address": "127.0.0.1:8080"]
            reply(answer, nil); return true
        }
        if path == "/api/disconnect" {
            previewConnected = false
            reply(ok(), nil); return true
        }
        if path == "/api/cmd" {
            var answer = ok()
            answer["status"] = previewStatus()
            reply(answer, nil); return true
        }

        guard previewConnected else {
            reply(failure("先连接 P4"), nil); return true
        }
        let realPath = String(path.dropFirst(2))  // /b/api/x -> /api/x
        guard let url = URL(string: "http://127.0.0.1:8080" + realPath) else {
            reply(failure("无效 mock 地址"), nil); return true
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 12
        if method == "POST" {
            request.httpBody = Data(body.utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(code) else {
                    reply(self.failure("mock HTTP \(code)"), nil); return
                }
                if realPath.hasPrefix("/api/system/boot-capture.csv") {
                    var answer = self.ok()
                    answer["csv"] = String(data: data, encoding: .utf8) ?? ""
                    reply(answer, nil); return
                }
                if data.isEmpty { reply(self.ok(), nil); return }
                if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    reply(object, nil)
                } else {
                    reply(self.failure("mock 响应不是 JSON"), nil)
                }
            } catch {
                reply(self.failure("mock 未启动：\(error.localizedDescription)"), nil)
            }
        }
        return true
    }
    #endif

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        while let navigation = top as? UINavigationController {
            top = navigation.visibleViewController ?? navigation
        }
        while let tab = top as? UITabBarController {
            top = tab.selectedViewController ?? tab
        }
        return top
    }
}

// MARK: - Document picker

@MainActor
private final class P4DocumentPicker: NSObject, UIDocumentPickerDelegate {
    private let completion: (Result<Data?, Error>) -> Void

    init(completion: @escaping (Result<Data?, Error>) -> Void) {
        self.completion = completion
    }

    func present(from presenter: UIViewController) {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else {
            completion(.success(nil)); return
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            completion(.success(try Data(contentsOf: url)))
        } catch {
            completion(.failure(error))
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        completion(.success(nil))
    }
}
