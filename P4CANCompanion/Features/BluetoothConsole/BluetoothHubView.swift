import SwiftUI

/// Fifth top-level tab: a native gateway into the full Bluetooth console.
///
/// The original Bluetooth app is a complete WebView console with its own five
/// tabs (首页 / 车控 / 设备 / 按键 / 网络). Embedding it directly as this tab's
/// root would show two bottom tab bars, so this native hub owns the scan/
/// connect controls and opens the exact original console as a full-screen cover.
struct BluetoothHubView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsConsole = false

    var body: some View {
        _ = environment.language
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NRLayout.sectionSpacing) {
                    BluetoothLinkPanel(link: environment.ble)
                    BluetoothConsoleLauncher(link: environment.ble) {
                        showsConsole = true
                    }
                    BluetoothHubFacts()
                }
                .padding(.horizontal, NRLayout.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .nrContentColumn()
            }
            .background(Color.p4Background.ignoresSafeArea())
            .p4RootPage(L10n.t("蓝牙", "Bluetooth"))
        }
        .fullScreenCover(isPresented: $showsConsole) {
            NavigationStack {
                BluetoothConsoleView(link: environment.ble)
            }
        }
        .task {
            environment.ble.prepare()
            environment.ble.autoConnectIfNeeded()
            #if DEBUG
            // Dev screenshot hook: SIMCTL_CHILD_P4CAN_BLE_CONSOLE=1 opens the
            // exact v3.17.1 console without needing a tap on the hub.
            if ProcessInfo.processInfo.environment["P4CAN_BLE_CONSOLE"] == "1" {
                showsConsole = true
            }
            #endif
        }
    }
}

// MARK: - Scan / connect panel

private struct BluetoothFoundDevice: Identifiable, Equatable {
    let address: String
    let name: String
    let rssi: Int?
    var id: String { address }
}

private struct BluetoothLinkPanel: View {
    @Environment(AppEnvironment.self) private var environment
    @ObservedObject var link: P4BLELink
    @State private var devices: [BluetoothFoundDevice] = []
    @State private var busy = false
    @State private var actionError = ""

    private var isBusy: Bool { link.connecting || link.scanning || busy }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NRSectionHeader(title: L10n.t("蓝牙直连", "Bluetooth direct"),
                            detail: link.connected ? L10n.t("已连接", "Connected") : L10n.t("未连接", "Not connected"))
            NRCard {
                VStack(alignment: .leading, spacing: 16) {
                    statusLine

                    if let error = actionError.isEmpty ? (link.linkError.isEmpty ? nil : link.linkError) : actionError {
                        NRInlineBanner(
                            systemImage: "exclamationmark.triangle",
                            title: L10n.t("蓝牙连接提示", "Bluetooth link notice"),
                            message: error
                        )
                    }

                    actionButtons

                    if !devices.isEmpty && !link.connected {
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.t("扫描到的设备", "Devices found"))
                                .font(.subheadline.weight(.semibold))
                            ForEach(devices) { device in
                                deviceRow(device)
                            }
                        }
                    }
                }
            }
        }
        .task(id: link.connected) {
            guard link.connected else { return }
            // Triggers the normal `st` status refresh once the console has not
            // done so yet; no timers are needed here because the hub observes
            // the published fields.
            _ = await withCheckedContinuation { continuation in
                link.route(path: "/api/state", method: "GET", body: "") { _ in
                    continuation.resume()
                }
            }
        }
    }

    private var statusLine: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(statusColor.opacity(0.14))
                    .frame(width: 46, height: 46)
                Image(systemName: statusSymbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(statusColor)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(statusTitle)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(statusDetail)
                    .font(.footnote)
                    .foregroundStyle(Color.nrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if isBusy {
                ProgressView()
                    .accessibilityLabel(L10n.t("正在连接或扫描", "Connecting or scanning"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var statusColor: Color {
        if link.connected { return link.apiReady ? .p4OK : .p4Warn }
        if !link.linkError.isEmpty { return .p4Warn }
        return isBusy ? .p4Info : .secondary
    }

    private var statusSymbol: String {
        if link.connected { return link.apiReady ? "checkmark.circle.fill" : "exclamationmark.triangle.fill" }
        if isBusy { return "dot.radiowaves.left.and.right" }
        return "bluetooth"
    }

    private var statusTitle: String {
        if link.connected {
            return link.apiReady
                ? L10n.t("已直连 P4-CAN", "Connected to P4-CAN")
                : L10n.t("已连接，控制通道未就绪", "Connected, control channel not ready")
        }
        if isBusy {
            return link.connecting
                ? L10n.t("正在连接 P4-CAN…", "Connecting to P4-CAN…")
                : L10n.t("正在查找 P4-CAN…", "Looking for P4-CAN…")
        }
        return L10n.t("未通过蓝牙连接", "Not connected over Bluetooth")
    }

    private var statusDetail: String {
        if link.connected {
            if !link.apiReady {
                return L10n.t("固件没有报告 api=1。请刷入支持蓝牙控制通道的 P4can-No-Reboot。",
                              "The firmware did not report api=1. Flash a P4can-No-Reboot build with the Bluetooth control channel.")
            }
            let fw = link.status["fw"] ?? "—"
            let mtu = link.maxPacket + 3
            return L10n.t("固件 \(fw) · MTU \(mtu) · 可接收单包 \(link.maxPacket) B",
                          "Firmware \(fw) · MTU \(mtu) · \(link.maxPacket) B per packet")
        }
        if isBusy {
            return L10n.t("保持 P4-CAN 上电并让 F50 网关释放蓝牙。首次连接最多约需 20 秒。",
                          "Keep P4-CAN powered and let any F50 gateway release Bluetooth. A first connection can take about 20 s.")
        }
        return L10n.t("加入设备热点不是必须的；蓝牙和 Wi-Fi 可以同时使用。",
                      "The device hotspot isn't required; Bluetooth and Wi-Fi can be used together.")
    }

    @ViewBuilder
    private var actionButtons: some View {
        if link.connected {
            HStack(spacing: 12) {
                Button {
                    Task { await refreshStatus() }
                } label: {
                    Label(L10n.t("刷新状态", "Refresh"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                Spacer(minLength: 0)
                Button(role: .destructive) {
                    disconnect()
                } label: {
                    Label(L10n.t("断开", "Disconnect"), systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
            }
        } else if isBusy {
            HStack(spacing: 12) {
                Button(L10n.t("取消", "Cancel")) { disconnect() }
                    .buttonStyle(.bordered)
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    connect(address: nil)
                } label: {
                    Label(L10n.t("连接 P4-CAN", "Connect to P4-CAN"), systemImage: "link")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    scan()
                } label: {
                    Label(L10n.t("扫描蓝牙设备", "Scan for Bluetooth devices"), systemImage: "dot.radiowaves.left.and.right")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func deviceRow(_ device: BluetoothFoundDevice) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "wave.3.right.circle")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.subheadline.weight(.semibold))
                Text(device.address + (device.rssi.map { " · \($0) dBm" } ?? ""))
                    .font(.caption)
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
        .accessibilityElement(children: .combine)
    }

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
        guard !link.scanning, !link.connecting else { return }
        actionError = ""
        devices = []
        busy = true
        link.route(path: "/api/scan?timeout=8", method: "GET", body: "") { reply in
            busy = false
            if reply["ok"] as? Bool == true {
                let raw = reply["devices"] as? [[String: Any]] ?? []
                devices = raw.compactMap { item in
                    guard let address = item["address"] as? String else { return nil }
                    return BluetoothFoundDevice(
                        address: address,
                        name: (item["name"] as? String) ?? "P4-CAN",
                        rssi: item["rssi"] as? Int
                    )
                }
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

    @MainActor
    private func refreshStatus() async {
        _ = await withCheckedContinuation { continuation in
            link.route(path: "/api/state", method: "GET", body: "") { _ in
                continuation.resume()
            }
        }
    }
}

// MARK: - Console launcher

private struct BluetoothConsoleLauncher: View {
    @ObservedObject var link: P4BLELink
    let open: () -> Void

    private var included: [String] {
        [
            L10n.t("首页 · 链路 / 概览 / 快捷控制", "Home · Link / Overview / Quick controls"),
            L10n.t("车控 · 灯光 / 座椅 / 预热 / 行车 / 辅助 / 维护", "Drive · Lighting / Seats / Preheat / Driving / Assist / Service"),
            L10n.t("设备 · Wi-Fi / S3XY / 外观 / 仪表台", "Device · Wi-Fi / S3XY / Appearance / Cluster"),
            L10n.t("按键 · 虚拟 S3XY 按键与手势映射", "Keys · Virtual S3XY buttons and gesture mappings"),
            L10n.t("网络 · 固件 OTA / 更新 / 日志 / 需求板", "Net · Firmware OTA / Update / Logs / Requests")
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NRSectionHeader(title: L10n.t("完整蓝牙车控台", "Full Bluetooth console"),
                            detail: L10n.t("原版 v3.17.1 页面", "Original v3.17.1 page"))
            NRCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L10n.t("直接使用 baicyber 蓝牙 App v3.17.1 的完整车控台，通过 Swift 原生 BLE 直连驱动，不再经过 F50 网关。",
                                "The complete console from baicyber's Bluetooth app v3.17.1, driven by this app's native Swift BLE link instead of an F50 gateway."))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(included, id: \.self) { line in
                            Label {
                                Text(verbatim: line)
                                    .font(.footnote)
                                    .foregroundStyle(Color.nrSecondaryText)
                            } icon: {
                                Image(systemName: "checkmark.circle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                    }

                    Button {
                        Haptics.impact()
                        open()
                    } label: {
                        Label(L10n.t("打开完整蓝牙车控台", "Open full Bluetooth console"),
                              systemImage: "rectangle.portrait.and.arrow.forward")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)

                    Text(L10n.t("控制台以全屏打开，保留原版的五个底部标签，所以不会和主页面的标签栏叠在一起。",
                                "The console opens full-screen and keeps its own five bottom tabs, so it never stacks a second tab bar on the main shell."))
                        .font(.caption)
                        .foregroundStyle(Color.nrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Safety / setup notes

private struct BluetoothHubFacts: View {
    private var facts: [String] {
        [
            L10n.t("先把 P4-CAN 上电。若有 F50 网关占着蓝牙，请先断开它。",
                   "Power up P4-CAN first. If an F50 gateway is holding Bluetooth, disconnect it."),
            L10n.t("iPhone 系统蓝牙必须打开；首次使用会请求蓝牙权限。",
                   "iPhone Bluetooth must be on; permission is requested on first use."),
            L10n.t("在控制台里连接后，固件需报告 api=1 才能使用车控；旧的 ble1 固件只支持链路命令。",
                   "After connecting, the firmware must report api=1 for vehicle controls; older ble1 firmware only supports link commands."),
            L10n.t("蓝牙控制链路和 Wi-Fi 热点可以同时存在；关掉 Wi-Fi 热点不影响 BLE。",
                   "The Bluetooth link and Wi-Fi hotspot can coexist; turning off the hotspot does not affect BLE."),
            L10n.t("OTA 使用独立的 5043414e-0004 特征；升级时请保持供电并留在 App 内。",
                   "OTA uses the separate 5043414e-0004 characteristic; keep power on and stay in the app while updating.")
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NRSectionHeader(title: L10n.t("连接前", "Before connecting"))
            NRCard {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(facts, id: \.self) { fact in
                        Label {
                            Text(verbatim: fact)
                                .font(.footnote)
                                .foregroundStyle(Color.nrSecondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.tint)
                        }
                    }
                }
            }
        }
    }
}
