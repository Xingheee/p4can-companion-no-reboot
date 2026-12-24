import SwiftUI

/// Bluetooth is a second path into the same P4-CAN, not a section of the app.
/// This section lives inside the native "Device connection" screen and sits
/// directly below the Wi-Fi address form. Both can stay connected at once;
/// the footer states the Wi-Fi-first policy that `P4APIClient` implements.
struct BluetoothConnectionSection: View {
    @Environment(AppEnvironment.self) private var environment
    @ObservedObject var link: P4BLELink
    @State private var devices: [Candidate] = []
    @State private var busy = false
    @State private var actionError = ""

    private struct Candidate: Identifiable, Equatable {
        let address: String
        let name: String
        let rssi: Int?
        var id: String { address }
    }

    private var isWorking: Bool { busy || link.connecting || link.scanning }

    var body: some View {
        Section {
            statusRow

            if link.connected {
                if let fw = link.status["fw"], !fw.isEmpty {
                    LabeledContent(L10n.t("固件", "Firmware"), value: fw)
                }
                LabeledContent(L10n.t("单包 / MTU", "Packet / MTU"),
                               value: "\(link.maxPacket) B / \(link.maxPacket + 3)")
                Button(role: .destructive) {
                    disconnect()
                } label: {
                    Label(L10n.t("断开蓝牙", "Disconnect Bluetooth"), systemImage: "xmark.circle")
                }
            } else if isWorking {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(link.connecting ? L10n.t("正在连接 P4-CAN…", "Connecting to P4-CAN…")
                                        : L10n.t("正在查找附近的 P4-CAN…", "Looking for a nearby P4-CAN…"))
                        .foregroundStyle(Color.nrSecondaryText)
                }
                Button(L10n.t("取消", "Cancel")) { disconnect() }
            } else {
                Button {
                    connect(address: nil)
                } label: {
                    Label(L10n.t("连接 P4-CAN", "Connect to P4-CAN"), systemImage: "link")
                        .fontWeight(.semibold)
                }
                Button {
                    scan()
                } label: {
                    Label(L10n.t("扫描蓝牙设备", "Scan for Bluetooth devices"),
                          systemImage: "dot.radiowaves.left.and.right")
                }
            }

            if let message = displayedError {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Color.nrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }

            if !devices.isEmpty && !link.connected {
                Divider()
                ForEach(devices) { device in
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: "wave.3.right.circle")
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.name)
                                .font(.body.weight(.semibold))
                            Text(device.address + (device.rssi.map { " · \($0) dBm" } ?? ""))
                                .font(.caption.monospaced())
                                .foregroundStyle(Color.nrSecondaryText)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Button(L10n.t("连接", "Connect")) {
                            connect(address: device.address)
                        }
                        .buttonStyle(.bordered)
                        .disabled(busy)
                    }
                    .frame(minHeight: 44)
                }
            }
        } header: {
            Text(L10n.t("蓝牙 · 备用链路", "Bluetooth · backup link"))
        } footer: {
            Text(L10n.t("蓝牙与 Wi-Fi 可以同时连接。两者都在线时，所有设备请求优先走 Wi-Fi；Wi-Fi 不可用时自动改走蓝牙，恢复后自动切回。",
                        "Bluetooth and Wi-Fi can stay connected together. While both are online, every device request uses Wi-Fi first; if Wi-Fi is unavailable it falls back to Bluetooth and returns to Wi-Fi when it recovers."))
        }
        .task {
            link.prepare()
            link.autoConnectIfNeeded()
        }
        .task(id: link.connected) {
            guard link.connected else { return }
            // The head unit sends `fw` in its `st` status line; refresh once on
            // this screen without changing the link state.
            _ = await withCheckedContinuation { continuation in
                link.route(path: "/api/state", method: "GET", body: "") { _ in
                    continuation.resume()
                }
            }
        }
    }

    private var displayedError: String? {
        if !actionError.isEmpty { return actionError }
        return link.linkError.isEmpty ? nil : link.linkError
    }

    private var statusTint: Color {
        if link.connected { return link.apiReady ? .p4OK : .p4Warn }
        if !link.linkError.isEmpty { return .p4Warn }
        return .secondary
    }

    private var statusSymbol: String {
        if link.connected { return link.apiReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill" }
        return isWorking ? "dot.radiowaves.left.and.right" : "bluetooth"
    }

    private var statusTitle: String {
        if link.connected {
            return link.apiReady
                ? L10n.t("已连接 · 可承载设备请求", "Connected · can carry device requests")
                : L10n.t("已连接 · 控制通道未就绪", "Connected · control channel not ready")
        }
        if isWorking { return L10n.t("正在连接蓝牙", "Connecting Bluetooth") }
        return L10n.t("未连接", "Not connected")
    }

    private var statusDetail: String {
        if link.connected {
            if !link.apiReady {
                return L10n.t("固件没有报告 api=1。请刷入支持蓝牙控制通道的 P4can-No-Reboot。",
                              "The firmware did not report api=1. Flash a P4can-No-Reboot build with the Bluetooth control channel.")
            }
            return L10n.t("和 Wi-Fi 同时在线；仅在 Wi-Fi 不可用时承载请求。",
                          "Stays online alongside Wi-Fi and carries requests only when Wi-Fi is unavailable.")
        }
        return L10n.t("配对一次后会记住 P4-CAN，下次启动自动连接。首次使用请扫描或直接连接。",
                      "After the first pairing the app remembers P4-CAN and reconnects on launch. Scan or connect for first use.")
    }

    private var statusRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: statusSymbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(statusTint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(statusTitle)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(statusDetail)
                    .font(.footnote)
                    .foregroundStyle(Color.nrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if isWorking {
                ProgressView()
                    .accessibilityLabel(L10n.t("正在连接蓝牙", "Connecting Bluetooth"))
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Actions

    private func connect(address: String?) {
        guard !busy else { return }
        actionError = ""
        busy = true
        let body: String
        if let address, let data = try? JSONSerialization.data(withJSONObject: ["address": address]) {
            body = String(data: data, encoding: .utf8) ?? "{}"
        } else {
            body = "{}"
        }
        link.route(path: "/api/connect", method: "POST", body: body) { reply in
            busy = false
            if reply["ok"] as? Bool != true {
                actionError = (reply["error"] as? String) ?? L10n.t("蓝牙连接失败", "Bluetooth connection failed")
            } else {
                devices = []
            }
        }
    }

    private func scan() {
        guard !link.scanning, !link.connecting, !busy else { return }
        actionError = ""
        devices = []
        busy = true
        link.route(path: "/api/scan?timeout=8", method: "GET", body: "") { reply in
            busy = false
            if reply["ok"] as? Bool == true {
                let raw = reply["devices"] as? [[String: Any]] ?? []
                devices = raw.compactMap { item in
                    guard let address = item["address"] as? String else { return nil }
                    return Candidate(
                        address: address,
                        name: (item["name"] as? String) ?? "P4-CAN",
                        rssi: item["rssi"] as? Int
                    )
                }
                if devices.isEmpty { actionError = L10n.t("附近没有发现 P4-CAN", "No P4-CAN found nearby") }
            } else {
                actionError = (reply["error"] as? String) ?? L10n.t("扫描失败", "Scan failed")
            }
        }
    }

    private func disconnect() {
        actionError = ""
        busy = false
        link.route(path: "/api/disconnect", method: "POST", body: "") { _ in }
    }
}
