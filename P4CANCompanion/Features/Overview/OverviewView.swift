import SwiftUI

/// Refreshed overview for P4can-No-Reboot.
///
/// Hierarchy on purpose: connection → vehicle → live numbers → the No-Reboot
/// mechanism → quick controls → energy and bus health. Secondary dashboard
/// modules stay in their own detail screens behind the other tabs.
struct OverviewView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        _ = environment.language
        return NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: NRLayout.sectionSpacing) {
                        if environment.isOnline || environment.hasRenderableData {
                            content
                        } else {
                            emptyState
                        }
                    }
                    .padding(.horizontal, NRLayout.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .nrContentColumn()
                }
                .refreshable { await environment.refreshOnce() }
                .background(Color.p4Background.ignoresSafeArea())
                .p4RootPage(L10n.t("总览", "Overview"))
                .task {
                    #if DEBUG
                    guard ProcessInfo.processInfo.environment["P4CAN_SCROLL"] == "bottom" else { return }
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo("overview-bottom", anchor: .bottom)
                    }
                    #endif
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            ConnectionSettingsView()
                        } label: {
                            Image(systemName: "network")
                        }
                        .accessibilityLabel(L10n.t("设备连接设置", "Device connection settings"))
                    }
                }
            }
        }
        .task { await pollOverviewAdditions() }
        .id(environment.language)
    }

    // MARK: - Sections

    @ViewBuilder
    private var content: some View {
        OverviewConnectionLine(link: environment.ble)
        if environment.isShowingCachedData || !environment.isOnline {
            overviewOfflineBanner
        }
        if environment.isSetupMode {
            NRInlineBanner(
                systemImage: "gear.badge.questionmark",
                title: L10n.t("Setup 模式", "Setup mode"),
                message: L10n.t("CAN 注入已暂停。请先在设备网页选择车型并重启。",
                                "CAN injection is paused. Choose a vehicle profile on the device page and reboot.")
            )
        }

        OverviewVehicleHeader()
        OverviewInstrumentSection()
        OverviewDriverChips()
        OverviewNoRebootCard()
        NRQuickControlsPanel()
        OverviewEnergySection()
        OverviewCanSection()
        OverviewFooter()
            .id("overview-bottom")
    }

    private var overviewOfflineBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            NRInlineBanner(
                systemImage: environment.isShowingCachedData ? "clock.arrow.circlepath" : "wifi.slash",
                title: environment.isShowingCachedData
                    ? L10n.t("离线预览 · 显示上次缓存", "Offline preview · cached data")
                    : L10n.t("连接已断开 · 显示断开前的数据", "Disconnected · last known data"),
                message: L10n.t("恢复连接后自动刷新。当前设备地址：\(environment.host)",
                                "Refreshes when connected. Current address: \(environment.host)")
            )
            NavigationLink {
                ConnectionSettingsView()
            } label: {
                Label(L10n.t("检查连接设置", "Check connection settings"), systemImage: "network")
                    .font(.footnote.weight(.semibold))
            }
            .padding(.horizontal, 4)
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "car.side.and.exclamationmark")
                    .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(L10n.t("先连接 P4-CAN", "Connect to P4-CAN"))
                    .font(.title.weight(.bold))
                Text(L10n.t("加入设备热点后会自动读取。P4can-No-Reboot 的免重启状态、车辆数据和功能开关都在这里。",
                            "Join the device hotspot and it will load automatically. No-Reboot state, live vehicle data and controls all live here."))
                    .font(.body)
                    .foregroundStyle(Color.nrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    // Supporting copy: keep it readable but leave room for the
                    // actual first action at accessibility text sizes.
                    .dynamicTypeSize(.xSmall ... .xxxLarge)
            }

            NRCard {
                ConnectionAddressForm()
            }

            NavigationLink {
                ConnectionSettingsView()
            } label: {
                Label(L10n.t("没有热点？使用蓝牙连接", "No hotspot? Use Bluetooth"),
                      systemImage: "dot.radiowaves.left.and.right")
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)

            if environment.phase != .idle {
                phaseLine
            }
        }
        .padding(.top, 12)
    }

    private var phaseLine: some View {
        HStack(spacing: 8) {
            if case .connecting = environment.phase {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(.p4Warn)
            }
            Text(phaseText)
                .font(.footnote)
                .foregroundStyle(Color.nrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var phaseText: String {
        switch environment.phase {
        case .idle: return L10n.t("尚未开始", "Not started")
        case .connecting: return L10n.t("正在连接 \(environment.host)…", "Connecting to \(environment.host)…")
        case .offline(let reason): return reason
        case .online: return L10n.t("在线", "Online")
        }
    }

    // MARK: - Polling that only this page needs

    /// The snapshot deliberately stays small. No-Reboot diagnostics, speed and
    /// the auto-blinker gate are fetched here only while the overview is visible.
    /// Reads are throttled and never started when the firmware is known to lack
    /// the endpoint.
    private func pollOverviewAdditions() async {
        while !Task.isCancelled {
            if environment.isOnline {
                _ = await environment.refreshEndpoint(P4Route.feifanStatus, maxAge: 2.8)
                _ = await environment.refreshEndpoint(P4Route.nagStats, maxAge: 0.9)
                _ = await environment.refreshEndpoint(P4Route.blinkAStats, maxAge: 2.8)
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }
}

// MARK: - Connection line

private struct OverviewConnectionLine: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject var link: P4BLELink

    private var hasBluetoothBackup: Bool { link.connected && link.apiReady }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // At the largest sizes the host and clock would each take
                // multiple lines. Keep the state and its dot; the full address
                // and timestamp live one tap away in Connection settings.
                HStack(spacing: 8) {
                    LiveDot(
                        color: environment.isOnline ? .p4OK : (environment.isShowingCachedData ? .p4Warn : .p4Err),
                        isLive: environment.isOnline && !environment.isShowingCachedData
                    )
                    Text(environment.isOnline ? L10n.t("在线", "Online") : L10n.t("离线", "Offline"))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                }
            } else {
                HStack(spacing: 8) {
                    LiveDot(
                        color: environment.isOnline ? .p4OK : (environment.isShowingCachedData ? .p4Warn : .p4Err),
                        isLive: environment.isOnline && !environment.isShowingCachedData
                    )
                    Text(statusText)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(environment.isOnline ? .primary : .secondary)
                    Spacer(minLength: 8)
                    if let lastUpdated = environment.lastUpdated {
                        Text(L10n.t("同步 \(L10n.dateTime(lastUpdated, date: .omitted))",
                                    "Synced \(L10n.dateTime(lastUpdated, date: .omitted))"))
                            .font(.caption)
                            .foregroundStyle(Color.nrSecondaryText)
                            .monospacedDigit()
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let state = environment.isOnline ? L10n.t("在线", "Online") : L10n.t("离线", "Offline")
        let path: String
        if environment.isOnline && environment.activeTransport == .bluetooth {
            path = "\(state) · \(pathName)"
        } else if environment.isOnline && hasBluetoothBackup {
            path = "\(state) · Wi-Fi · \(L10n.t("蓝牙备用", "Bluetooth backup"))"
        } else {
            path = "\(state) · \(pathName) · \(environment.host)"
        }
        var parts = [path]
        if let lastUpdated = environment.lastUpdated {
            parts.append(L10n.t("同步于 \(L10n.dateTime(lastUpdated, date: .omitted))",
                                "Synced at \(L10n.dateTime(lastUpdated, date: .omitted))"))
        }
        return parts.joined(separator: "，")
    }

    private var pathName: String {
        environment.activeTransport == .bluetooth ? L10n.t("蓝牙", "Bluetooth") : "Wi-Fi"
    }

    private var statusText: String {
        if environment.isOnline {
            if environment.isShowingCachedData {
                return L10n.t("在线 · 缓存预览", "Online · cached preview")
            }
            if environment.activeTransport == .bluetooth {
                return L10n.t("在线 · 蓝牙", "Online · Bluetooth")
            }
            if hasBluetoothBackup {
                return L10n.t("在线 · Wi-Fi + 蓝牙备用", "Online · Wi-Fi + Bluetooth backup")
            }
            return L10n.t("在线 · Wi-Fi · \(environment.host)", "Online · Wi-Fi · \(environment.host)")
        }
        return L10n.t("离线 · \(environment.host) / 蓝牙未连接", "Offline · \(environment.host) / Bluetooth not connected")
    }
}

// MARK: - Vehicle header

private struct OverviewVehicleHeader: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(VehicleAppearanceKeys.generation) private var generationID = ""
    @AppStorage(VehicleAppearanceKeys.trim) private var trimCode = ""
    @AppStorage(VehicleAppearanceKeys.paint) private var paintCode = ""
    @AppStorage(VehicleAppearanceKeys.wheel) private var wheelCode = ""

    private var gear: String? {
        let value = environment.group("r79")["gearName"]?.stringValue
        return ["P", "R", "N", "D"].contains(value) ? value : nil
    }

    private var appearance: VehicleAppearance {
        VehicleCatalog.resolve(generationID: generationID, trim: trimCode, paint: paintCode,
                               wheel: wheelCode, deviceGenerationID: environment.vehicleDeviceGenerationID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(environment.profileName ?? environment.deviceName)
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(Color.nrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .dynamicTypeSize(.xSmall ... .xxxLarge)
                }
                Spacer(minLength: 0)
            }

            VehicleHeroImage(appearance: appearance, angle: VehicleAngle.forGear(gear))
                .equatable()
                .frame(maxWidth: .infinity)
                .frame(height: dynamicTypeSize.isAccessibilitySize ? 96 : 150)
                .accessibilityHidden(true)
                .task(id: appearance) {
                    VehicleImageStore.shared.prefetch(
                        VehicleAngle.allCases.map { VehicleCatalog.imageURL(appearance, angle: $0) }
                    )
                }
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let topology = environment.topologyName { parts.append(topology) }
        if let fw = environment.systemStats?["fwVersion"]?.stringValue ?? environment.stat("fwVersion")?.stringValue {
            parts.append(L10n.t("固件 \(fw)", "Firmware \(fw)"))
        }
        if let chip = environment.chipTempC {
            parts.append(L10n.t("芯片 \(String(format: "%.1f", chip)) °C", "Chip \(String(format: "%.1f", chip)) °C"))
        }
        return parts.isEmpty ? L10n.t("正在读取设备信息…", "Reading device info…") : parts.joined(separator: " · ")
    }
}

// MARK: - Instrument strip

private struct OverviewInstrumentSection: View {
    @Environment(AppEnvironment.self) private var environment

    private var gear: String {
        let value = environment.group("r79")["gearName"]?.stringValue
        return ["P", "R", "N", "D"].contains(value) ? (value ?? "—") : "—"
    }

    private var speed: String {
        let nag = environment.endpointValue(P4Route.nagStats)?.objectValue ?? environment.group("nag")
        guard let raw = nag["vehicleSpeedKph"]?.doubleValue,
              let kph = VehicleSpeed.magnitude(reported: raw),
              nag["vehicleSpeedValid"]?.boolValue != false
        else { return "—" }
        return String(format: "%.0f", kph)
    }

    private var torque: String {
        guard let value = environment.group("nag")["torque"]?.doubleValue else { return "—" }
        return String(format: "%.2f", value)
    }

    private var battery: String {
        guard let soc = environment.batterySoc else { return "—" }
        return String(format: "%.0f", soc)
    }

    var body: some View {
        NRInstrumentStrip(gear: gear, speed: speed, torque: torque, battery: battery)
    }
}

private struct OverviewDriverChips: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let nag = environment.group("nag")
        let blink = environment.group("blink")
        P4FlowLayout(spacing: 8, lineSpacing: 8) {
            StatusChip(
                text: L10n.t("AP \(boolText(nag["apActive"]?.boolValue))", "AP \(boolTextEN(nag["apActive"]?.boolValue))"),
                systemImage: "car.side",
                tone: nag["apActive"]?.boolValue == true ? .ok : .neutral
            )
            StatusChip(
                text: L10n.t("NOA \(boolText(blink["noaActive"]?.boolValue))", "NOA \(boolTextEN(blink["noaActive"]?.boolValue))"),
                systemImage: "road.lanes",
                tone: blink["noaActive"]?.boolValue == true ? .ok : .neutral
            )
            StatusChip(
                text: L10n.t("CAN \(onlineCount)/\(max(environment.canBuses.count, 1))",
                             "CAN \(onlineCount)/\(max(environment.canBuses.count, 1))"),
                systemImage: "cable.connector",
                tone: onlineCount == environment.canBuses.count && !environment.canBuses.isEmpty ? .ok : .warn
            )
            if environment.isBluetoothEnabled {
                StatusChip(text: L10n.t("S3XY 蓝牙已开", "S3XY Bluetooth on"),
                           systemImage: "dot.radiowaves.left.and.right", tone: .ok)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var onlineCount: Int { environment.canBuses.filter(\.isOnline).count }

    private func boolText(_ value: Bool?) -> String {
        guard let value else { return "—" }
        return value ? L10n.t("激活", "Active") : L10n.t("待命", "Standby")
    }

    private func boolTextEN(_ value: Bool?) -> String {
        guard let value else { return "—" }
        return value ? "active" : "standby"
    }
}

// MARK: - No-Reboot card (signature)

private struct OverviewNoRebootCard: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var root: P4JSON? { environment.endpointValue(P4Route.feifanStatus) }
    private var telemetry: NoRebootTelemetry { NoRebootTelemetry(root: root) }

    var body: some View {
        let telemetry = telemetry
        NRCard {
            VStack(alignment: .leading, spacing: 16) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        overviewNoRebootTitle
                        overviewNoRebootPhase
                    }
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        overviewNoRebootTitle
                        Spacer(minLength: 8)
                        overviewNoRebootPhase
                    }
                }

                if !telemetry.present {
                    Text(environment.feifanSupported == false
                         ? L10n.t("当前固件没有提供 No-Reboot 诊断接口。刷入 P4can-No-Reboot 后这里会显示补发状态。",
                                  "This firmware doesn't expose the No-Reboot diagnostic interface. Flash P4can-No-Reboot to see replay state here.")
                         : L10n.t("正在读取 No-Reboot 状态…", "Reading No-Reboot state…"))
                        .font(.footnote)
                        .foregroundStyle(Color.nrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(NRNoRebootPresentation.summary(telemetry.phase))
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    NRBootReplayRail(telemetry: telemetry)

                    HStack(spacing: 0) {
                        OverviewReplayCount(label: L10n.t("车端 0x331", "Stock 0x331"), value: "\(telemetry.stockRx)")
                        Divider().frame(height: 30)
                        OverviewReplayCount(label: L10n.t("补发成功", "Replayed"), value: "\(telemetry.replayOk)")
                        Divider().frame(height: 30)
                        OverviewReplayCount(label: L10n.t("让位", "Yielded"), value: "\(telemetry.replayBusy)")
                    }
                    .padding(.vertical, 3)

                    Button {
                        environment.selectTab(2)
                        Haptics.impact()
                    } label: {
                        HStack(spacing: 6) {
                            Text(L10n.t("查看免重启与诊断", "Open no-reboot diagnostics"))
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.right")
                                .font(.footnote.weight(.semibold))
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L10n.t("切换到免重启标签", "Switches to the No-Reboot tab"))
                }
            }
        }
    }

    private var overviewNoRebootTitle: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.headline)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("P4can-No-Reboot")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.nrSecondaryText)
                    .dynamicTypeSize(.xSmall ... .xxxLarge)
                Text(L10n.t("TLSSC 免重启", "TLSSC no-reboot"))
                    .font(.title3.weight(.bold))
            }
        }
    }

    @ViewBuilder
    private var overviewNoRebootPhase: some View {
        if telemetry.present {
            OverviewNoRebootPhaseChip(phase: telemetry.phase)
        } else if environment.feifanSupported == false {
            StatusChip(text: L10n.t("固件不支持", "Not available"), systemImage: "minus.circle", tone: .neutral)
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

private struct OverviewNoRebootPhaseChip: View {
    let phase: NoRebootTelemetry.Phase

    var body: some View {
        StatusChip(
            text: NRNoRebootPresentation.text(phase),
            systemImage: NRNoRebootPresentation.symbol(phase),
            tone: NRNoRebootPresentation.tone(phase)
        )
    }
}

private struct OverviewReplayCount: View {
    let label: String
    let value: String

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
            Text(label)
                .font(.caption2)
                .foregroundStyle(Color.nrSecondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Quick controls

struct NRQuickControlsPanel: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var blinkOn: Bool?
    @State private var busyKey: String?
    var showsHeader = true

    private var nagOn: Bool { environment.nagConfig?["enabled"]?.boolValue ?? false }
    private var nagAvailable: Bool { environment.nagConfig != nil && environment.isOnline }
    private var blinkAvailable: Bool {
        blinkOn != nil && environment.capability("advancedEapSupported") != false && environment.isOnline
    }
    private var blinkEnabled: Bool { blinkOn ?? environment.endpointValue(P4Route.blinkAStats)?["enabled"]?.boolValue ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsHeader {
                NRSectionHeader(title: L10n.t("快捷控制", "Quick controls"),
                                detail: L10n.t("改动会写入设备并回读", "Written and read back"))
            }
            NRCard(padding: 0) {
                VStack(spacing: 0) {
                    NRQuickToggle(
                        title: L10n.t("NAG 抑制", "Nag Killer"),
                        subtitle: nagOn ? L10n.t("已开启，AP 期间抑制方向盘提醒", "On · reduces wheel reminders during AP")
                            : L10n.t("已关闭，恢复原厂提醒", "Off · factory reminders remain"),
                        systemImage: "steeringwheel",
                        tint: P4Palette.blue,
                        isOn: nagOn,
                        isAvailable: nagAvailable,
                        isBusy: busyKey != nil,
                        onChange: { toggleNag($0) }
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    Divider().padding(.leading, 66)

                    NRQuickToggle(
                        title: L10n.t("自动转向灯", "Auto Blinker"),
                        subtitle: blinkEnabled ? L10n.t("已开启，NOA 变道时自动打灯", "On · signals for NOA lane changes")
                            : (blinkOn == nil ? L10n.t("读取中…", "Loading…") : L10n.t("已关闭", "Off")),
                        systemImage: "arrow.triangle.turn.up.right.diamond.fill",
                        tint: P4Palette.green,
                        isOn: blinkEnabled,
                        isAvailable: blinkAvailable,
                        isBusy: busyKey != nil,
                        onChange: { toggleBlink($0) }
                    )
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                if environment.isOnline {
                    let response = await environment.refreshEndpoint(P4Route.blinkAStats, maxAge: 2.8)
                    // A concurrent endpoint read can legitimately return nil
                    // (in-flight guard). Keep the last known value instead of
                    // flipping the switch to "unsupported" for one cycle.
                    if let next = response?["enabled"]?.boolValue, blinkOn != next {
                        blinkOn = next
                    }
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func toggleNag(_ next: Bool) {
        guard busyKey == nil else { return }
        busyKey = "nag"
        Task {
            await environment.command(
                next ? L10n.t("打开 NAG 抑制", "Turn on Nag Killer")
                     : L10n.t("关闭 NAG 抑制", "Turn off Nag Killer"),
                path: P4Route.nagUpdate,
                query: [P4Param("enabled", next ? "1" : "0")]
            )
            _ = await environment.refreshEndpoint(P4Route.nagConfig)
            busyKey = nil
        }
    }

    private func toggleBlink(_ next: Bool) {
        guard busyKey == nil else { return }
        busyKey = "blink"
        Task {
            await environment.command(
                next ? L10n.t("打开自动转向灯", "Turn on Auto Blinker")
                     : L10n.t("关闭自动转向灯", "Turn off Auto Blinker"),
                path: next ? P4Route.blinkAEnable : P4Route.blinkADisable
            )
            let value = await environment.refreshEndpoint(P4Route.blinkAStats)
            if let next = value?["enabled"]?.boolValue { blinkOn = next }
            busyKey = nil
        }
    }
}

// MARK: - Energy

private struct OverviewEnergySection: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let soc = environment.batterySoc, soc > 0 || environment.batteryReportSupported {
            VStack(alignment: .leading, spacing: 12) {
                NRSectionHeader(title: L10n.t("能源", "Energy"))
                if environment.batteryReportSupported {
                    NavigationLink {
                        BatteryDetailView()
                    } label: {
                        energyCard(soc: soc)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L10n.t("查看电池健康度和趋势", "Shows battery health and history"))
                } else {
                    energyCard(soc: soc)
                }
            }
        }
    }

    private func energyCard(soc: Double) -> some View {
        let fraction = min(max(soc / 100, 0), 1)
        let tone: Color = soc <= 15 ? .p4Err : (soc <= 25 ? .p4Warn : .p4OK)
        return NRCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.t("电池", "Battery"))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    if environment.batteryRangeKm != nil {
                        Text(L10n.t("预计续航 \(rangeText)", "Est. range \(rangeText)"))
                            .font(.footnote)
                            .foregroundStyle(Color.nrSecondaryText)
                    }
                    if environment.batteryReportSupported {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.nrTertiaryText)
                            .accessibilityHidden(true)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.0f", soc))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .monospacedDigit()
                    Text("%")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(Color.nrSecondaryText)
                    Spacer(minLength: 0)
                    if let health = environment.batteryHealthPct {
                        Text(L10n.t("健康度 \(String(format: "%.0f", health))%", "Health \(String(format: "%.0f", health))%"))
                            .font(.footnote)
                            .foregroundStyle(Color.nrSecondaryText)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(L10n.t("剩余电量 \(String(format: "%.0f", soc))%",
                                            "Battery \(String(format: "%.0f", soc)) percent"))

                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.09))
                        Capsule().fill(tone).frame(width: max(geometry.size.width * fraction, 8))
                    }
                }
                .frame(height: 8)
                .accessibilityHidden(true)
            }
        }
    }

    private var rangeText: String {
        guard let range = environment.batteryRangeKm else { return "—" }
        return "\(String(format: "%.0f", range)) km"
    }
}

// MARK: - CAN health

private struct OverviewCanSection: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if !environment.canBuses.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                NRSectionHeader(
                    title: L10n.t("CAN 总线", "CAN buses"),
                    detail: L10n.t("\(environment.canBuses.filter(\.isOnline).count)/\(environment.canBuses.count) 在线",
                                   "\(environment.canBuses.filter(\.isOnline).count)/\(environment.canBuses.count) online")
                )
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150), spacing: 12, alignment: .top)],
                    spacing: 12
                ) {
                    ForEach(environment.canBuses) { bus in
                        NRCANBusTile(bus: bus)
                    }
                }
            }
        }
    }
}

private struct NRCANBusTile: View {
    let bus: CanBusSnapshot

    var body: some View {
        let tone = P4BusState.color(for: bus.stateText)
        NRCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text(bus.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.nrSecondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Image(systemName: P4BusState.symbol(for: bus.stateText))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tone)
                        .accessibilityHidden(true)
                    Text(bus.isOnline ? L10n.t("在线", "Online") : L10n.t("未在线", "Not online"))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    Text(bus.stateText)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Color.nrSecondaryText)
                        .lineLimit(1)
                }
                Text("RX \(count(bus.rxCount)) · TX \(count(bus.txAccepted))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Color.nrSecondaryText)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func count(_ value: Int64?) -> String {
        guard let value else { return "—" }
        return P4Format.number(value)
    }
}

// MARK: - Footer

private struct OverviewFooter: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        HStack(spacing: 8) {
            Text("P4CAN Companion")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.nrTertiaryText)
            Text("No-Reboot")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.nrTertiaryText)
            Spacer(minLength: 0)
            if let fw = environment.systemStats?["fwVersion"]?.stringValue {
                Text(fw)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(Color.nrTertiaryText)
            }
        }
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
    }
}
