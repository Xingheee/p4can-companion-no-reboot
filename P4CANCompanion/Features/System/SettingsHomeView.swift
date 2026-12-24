import SwiftUI

/// Refreshed settings tab. Grouped around what people came to do — connect,
/// change the car, update the firmware, manage No-Reboot gates — instead of a
/// long pile of technical sections. Platform-native pickers and confirmations
/// replace bespoke controls; an app-specific appearance switch is intentionally
/// absent, because appearance belongs to the system.
struct SettingsHomeView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var pendingAction: MaintenanceAction?
    @State private var showsBluetooth = false
    @State private var opensConnectionForDebug = false

    private var connectionSubtitle: String {
        let path = environment.activeTransport == .bluetooth ? L10n.t("蓝牙", "Bluetooth") : "Wi-Fi"
        return environment.isOnline
            ? "\(path) · \(environment.host)"
            : "\(L10n.t("离线", "Offline")) · \(environment.host)"
    }

    var body: some View {
        _ = environment.language
        return NavigationStack {
            List {
                deviceSection
                vehicleSection
                noRebootSection
                firmwareSection
                if environment.wifiUplinkSupported == true {
                    WifiRelayPowerSections()
                }
                appSection
                hardwareSection
                maintenanceSection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.p4Background.ignoresSafeArea())
            .p4RootPage(L10n.t("设置", "Settings"))
            .refreshable { await environment.refreshOnce() }
            .task {
                #if DEBUG
                // Screenshot hook: open the unified connection screen directly.
                // Check this before any awaited call so a slow old endpoint
                // cannot delay navigation.
                if ProcessInfo.processInfo.environment["P4CAN_CONNECTION_SCREEN"] == "1" {
                    opensConnectionForDebug = true
                    return
                }
                #endif
                // Remove the log row immediately when an old firmware answers 404.
                _ = await environment.refreshEndpoint(P4Route.eapNrStats)
            }
            .fullScreenCover(isPresented: $opensConnectionForDebug) {
                NavigationStack { ConnectionSettingsView() }
            }
            .sheet(isPresented: $showsBluetooth) {
                BluetoothView()
                    .environment(environment)
            }
            .confirmationDialog(
                pendingAction.map { L10n.t("确认「\($0.title)」？", "Confirm: \($0.title)") } ?? "",
                isPresented: Binding(
                    get: { pendingAction != nil },
                    set: { if !$0 { pendingAction = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button(L10n.t("确认执行", "Confirm"), role: .destructive) {
                    if let action = pendingAction {
                        Task { await environment.command(action.title, path: action.path) }
                    }
                    pendingAction = nil
                }
                Button(L10n.t("取消", "Cancel"), role: .cancel) { pendingAction = nil }
            } message: {
                Text(pendingAction?.message ?? "")
            }
        }
        .id(environment.language)
    }

    // MARK: - Device

    private var deviceSection: some View {
        Section {
            NavigationLink {
                ConnectionSettingsView()
            } label: {
                IconRow(
                    title: L10n.t("设备连接", "Device connection"),
                    subtitle: connectionSubtitle,
                    systemImage: "network",
                    tint: P4Palette.blue
                )
            }

            if environment.accessStatus != nil {
                NavigationLink {
                    AccessSettingsView()
                } label: {
                    IconRow(
                        title: L10n.t("连接密码", "Connection password"),
                        subtitle: environment.accessStatus?.configured == true
                            ? L10n.t("已设置 · 仅已授权设备可读写", "Set · authorized devices only")
                            : L10n.t("未设置", "Not set"),
                        systemImage: "lock.fill",
                        tint: P4Palette.indigo
                    )
                }
            }

            NavigationLink {
                WirelessView()
            } label: {
                IconRow(
                    title: L10n.t("无线", "Wireless"),
                    subtitle: L10n.t("Wi-Fi 热点、联网与 S3XY 蓝牙", "Wi-Fi hotspot, network and S3XY Bluetooth"),
                    systemImage: "wifi",
                    tint: P4Palette.blue
                )
            }

            if environment.dashboardLanguageSupported == true, environment.deviceFamily != .t2can {
                NavigationLink {
                    DashboardLanguageView()
                } label: {
                    IconRow(
                        title: L10n.t("设备网页语言", "Device dashboard language"),
                        subtitle: L10n.t("只改变 P4 网页，不改变 App 语言", "Changes the P4 dashboard, not the app"),
                        systemImage: "character.bubble.fill",
                        tint: P4Palette.indigo
                    )
                }
            }
        } header: {
            Text(L10n.t("设备", "Device"))
        } footer: {
            Text(L10n.t("连接密码由固件校验，保存在系统钥匙串中。Wi-Fi 与蓝牙连接方式都在「设备连接」里管理。",
                        "The firmware checks the connection password and it is kept in the system Keychain. Wi-Fi and Bluetooth links are managed under Device connection."))
        }
    }

    // MARK: - Vehicle

    private var vehicleSection: some View {
        Section {
            NavigationLink {
                VehicleProfileChangeView()
            } label: {
                IconRow(
                    title: environment.profileName ?? L10n.t("选择车型", "Choose vehicle"),
                    subtitle: L10n.t("车型档案 · 拓扑 \(environment.topologyName ?? "—")",
                                     "Profile · topology \(environment.topologyName ?? "—")"),
                    systemImage: "car.side.fill",
                    tint: P4Palette.red
                )
            }
            NavigationLink {
                VehicleAppearanceView()
            } label: {
                IconRow(
                    title: L10n.t("车辆外观", "Vehicle appearance"),
                    subtitle: L10n.t("总览页的车型、车漆与轮毂", "Model, paint and wheels on Overview"),
                    systemImage: "paintpalette.fill",
                    tint: P4Palette.purple
                )
            }
        } header: {
            Text(L10n.t("车辆", "Vehicle"))
        }
    }

    // MARK: - No-Reboot

    private var noRebootSection: some View {
        Section {
            NavigationLink {
                SafetyGatesView()
            } label: {
                IconRow(
                    title: L10n.t("安全前提", "Safety gates"),
                    subtitle: L10n.t("封禁车辆 · TLSSC 恢复 · 补发前提", "Banned Car · TLSSC Restore · replay prerequisites"),
                    systemImage: "checklist",
                    tint: P4Palette.orange
                )
            }

            if environment.endpointValue(P4Route.eapNrStats) != nil {
                NavigationLink {
                    EapNrLogView()
                } label: {
                    IconRow(
                        title: L10n.t("免重启动作日志", "No-reboot event log"),
                        subtitle: L10n.t("上电、唤醒、补发与让位记录", "Power-ups, wake-ups, replays and yields"),
                        systemImage: "list.bullet.rectangle",
                        tint: P4Palette.indigo
                    )
                }
            }

            if environment.rebootRecordSupported == true {
                NavigationLink {
                    RebootRecordView()
                } label: {
                    IconRow(
                        title: L10n.t("重启记录", "Reboot record"),
                        subtitle: L10n.t("P4 复位原因与历史 · 可导出", "P4 reset reasons and history · exportable"),
                        systemImage: "clock.arrow.circlepath",
                        tint: P4Palette.indigo
                    )
                }
            }

            if environment.captureSupported == true {
                NavigationLink {
                    CaptureView()
                } label: {
                    IconRow(
                        title: L10n.t("只读抓包", "Read-only capture"),
                        subtitle: L10n.t("记录收到的 CAN 帧 · 导出 CSV", "Record received CAN frames · export CSV"),
                        systemImage: "waveform.path.ecg.rectangle",
                        tint: P4Palette.teal
                    )
                }
            }

            if environment.moduleSwitchSupported == true {
                ModuleSwitchRow()
            }
        } header: {
            Text("P4can-No-Reboot")
        } footer: {
            Text(L10n.t("「免重启」标签展示 TLSSC 补发的实时状态与计数。这里管理相关前提、日志和抓包。",
                        "The No-Reboot tab shows live replay state and counters. Manage prerequisites, logs and captures here."))
        }
    }

    // MARK: - Firmware

    private var firmwareSection: some View {
        Section {
            LabeledContent {
                Text(firmware)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Color.nrSecondaryText)
            } label: {
                Label(L10n.t("当前固件", "Firmware"), systemImage: "cpu")
                    .labelStyle(.p4Row)
            }
            .p4RowTint(P4Palette.gray)

            if environment.chipTempSupported == true {
                LabeledContent {
                    Text(DashboardChipTemp.text(environment.chipTempC))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(DashboardChipTemp.tone(environment.chipTempC) == .ok
                                         ? Color.nrSecondaryText : DashboardChipTemp.tone(environment.chipTempC).color)
                } label: {
                    Label(L10n.t("芯片温度", "Chip temperature"), systemImage: "thermometer.medium")
                        .labelStyle(.p4Row)
                }
                .p4RowTint(P4Palette.orange)
            }

            NavigationLink {
                FirmwareUpdateView()
            } label: {
                IconRow(
                    title: L10n.t("固件升级", "Firmware update"),
                    subtitle: L10n.t("上传应用 .bin 文件", "Install an application .bin"),
                    systemImage: "arrow.down.circle.fill",
                    tint: P4Palette.cyan
                )
            }

            if environment.newFeaturesSupported == true {
                NavigationLink {
                    CanGpioView()
                } label: {
                    IconRow(
                        title: L10n.t("CAN GPIO 设置", "CAN GPIO"),
                        subtitle: L10n.t("三路 TX / RX 引脚 · 重启生效", "TX / RX pins for CAN · reboot to apply"),
                        systemImage: "cable.connector",
                        tint: P4Palette.teal
                    )
                }
            }

            if environment.newFeaturesSupported == true, environment.serviceModeSupported != false {
                NavigationLink {
                    ServiceModeView()
                } label: {
                    IconRow(
                        title: L10n.t("维护模式 · Service Mode", "Service Mode"),
                        subtitle: L10n.t("维修诊断用 · 会开启完整 EAP", "For service diagnostics · enables full EAP"),
                        systemImage: "wrench.and.screwdriver.fill",
                        tint: P4Palette.gray
                    )
                }
            }

            NavigationLink {
                FirmwareChangelogView()
            } label: {
                IconRow(
                    title: L10n.t("固件内更新记录", "Firmware changelog"),
                    subtitle: L10n.t("查看当前固件版本说明", "Notes for the current firmware"),
                    systemImage: "doc.text.fill",
                    tint: P4Palette.gray
                )
            }
        } header: {
            Text(L10n.t("固件", "Firmware"))
        } footer: {
            Text(L10n.t("升级会中断连接并重启设备；请保持供电。GPIO 与维护模式仅对支持该接口的固件显示。",
                        "Updating disconnects the device and reboots it. Keep it powered. GPIO and Service Mode only appear when the firmware supports them."))
        }
    }

    private var firmware: String {
        environment.systemStats?["fwVersion"]?.stringValue
            ?? environment.profileStatus?["fwVersion"]?.stringValue
            ?? "—"
    }

    // MARK: - App

    private var appSection: some View {
        Section {
            Picker(selection: Binding(
                get: { environment.language },
                set: { environment.setLanguage($0) }
            )) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.displayName).tag(language)
                }
            } label: {
                Label(L10n.t("界面语言", "App language"), systemImage: "globe")
                    .labelStyle(.p4Row)
            }
            .p4RowTint(P4Palette.blue)

            Picker(selection: Binding(
                get: { environment.pollIntervalMs },
                set: { environment.setPollInterval($0) }
            )) {
                ForEach(AppEnvironment.pollIntervalOptions, id: \.self) { milliseconds in
                    Text("\(milliseconds) ms").tag(milliseconds)
                }
            } label: {
                Label(L10n.t("刷新间隔", "Refresh interval"), systemImage: "clock.arrow.2.circlepath")
                    .labelStyle(.p4Row)
            }
            .p4RowTint(P4Palette.teal)

            Toggle(isOn: Binding(
                get: { environment.liveActivityEnabled },
                set: { environment.setLiveActivity($0) }
            )) {
                Label(L10n.t("锁屏 / 灵动岛实时状态", "Live Activity"), systemImage: "platter.filled.top.and.arrow.up.iphone")
                    .labelStyle(.p4Row)
            }
            .p4RowTint(P4Palette.pink)

            if environment.liveActivityEnabled {
                Toggle(isOn: Binding(
                    get: { environment.liveActivityShowsCar },
                    set: { environment.setLiveActivityShowsCar($0) }
                )) {
                    Label(L10n.t("实时活动显示车图", "Show car in Live Activity"), systemImage: "car.side.fill")
                        .labelStyle(.p4Row)
                }
                .p4RowTint(P4Palette.red)
            }

            if UIApplication.shared.supportsAlternateIcons {
                NavigationLink {
                    AppIconView()
                } label: {
                    IconRow(
                        title: L10n.t("App 图标", "App icon"),
                        subtitle: L10n.t("更换主屏幕图标配色", "Change Home Screen icon colors"),
                        systemImage: "app.badge.fill",
                        tint: P4Palette.indigo
                    )
                }
            }
        } header: {
            Text(L10n.t("App", "App"))
        } footer: {
            Text(L10n.t("外观跟随系统浅色 / 深色设置。实时活动开启后，App 会在后台继续刷新设备；这会增加耗电。",
                        "Appearance follows the system Light/Dark setting. Live Activities keep refreshing in the background, which uses more battery."))
        }
    }

    // MARK: - Hardware

    private var hardwareSection: some View {
        Section {
            Button {
                showsBluetooth = true
            } label: {
                IconRow(
                    title: L10n.t("S3XY 按键", "S3XY buttons"),
                    subtitle: environment.isS3XYEnabled
                        ? L10n.t("扫描、配对与按键动作", "Scan, pair and button actions")
                        : L10n.t("固件 S3XY 功能未开启", "S3XY feature is off on the firmware"),
                    systemImage: "dot.radiowaves.left.and.right",
                    tint: P4Palette.green
                )
            }
            .buttonStyle(.plain)

            if environment.deviceFamily != .t2can {
                NavigationLink {
                    TSL9View()
                } label: {
                    IconRow(
                        title: "TSL9",
                        subtitle: L10n.t("只读蓝牙模块：车速、挡位与电量", "Read-only BLE module: speed, gear and battery"),
                        systemImage: "antenna.radiowaves.left.and.right",
                        tint: P4Palette.cyan
                    )
                }
            }
        } header: {
            Text(L10n.t("扩展硬件", "Hardware"))
        } footer: {
            Text(L10n.t("S3XY 页面以全屏方式打开，避免与设置页的导航栈叠加。",
                        "The S3XY page opens full-screen so it doesn't stack another navigation hierarchy on Settings."))
        }
    }

    // MARK: - Maintenance

    private var maintenanceSection: some View {
        Section {
            NavigationLink {
                DiagnosticsView()
            } label: {
                IconRow(
                    title: L10n.t("诊断 / 恢复", "Diagnostics / recovery"),
                    subtitle: L10n.t("计数器、启动抓包与系统日志", "Counters, boot capture and system logs"),
                    systemImage: "stethoscope",
                    tint: P4Palette.pink
                )
            }

            ForEach(MaintenanceAction.allCases) { action in
                Button {
                    pendingAction = action
                } label: {
                    Label(action.title, systemImage: action.symbol)
                        .foregroundStyle(.primary)
                }
                .accessibilityHint(action.isDestructive ? L10n.t("不可撤销，会先确认", "Cannot be undone; asks for confirmation") : "")
                .p4RowTint(action.isDestructive ? P4Palette.red : P4Palette.orange)
            }
        } header: {
            Text(L10n.t("维护", "Maintenance"))
        } footer: {
            Text(L10n.t("重启或重置会断开连接。请先确认自己知道这次操作的影响；出厂设置不可撤销。",
                        "Reboot and reset disconnect the device. Make sure you know the impact; factory reset can't be undone."))
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            LabeledContent(L10n.t("P4CAN Companion", "P4CAN Companion"), value: environment.appVersionText)
            LabeledContent(L10n.t("固件接口", "Firmware API"), value: "P4can-No-Reboot")
            Link(destination: URL(string: "https://github.com/baicyber/P4can-No-Reboot")!) {
                Label(L10n.t("P4can-No-Reboot 项目", "P4can-No-Reboot project"), systemImage: "link")
            }
            Link(destination: URL(string: "https://github.com/Kaiser-DMr/p4can-companion")!) {
                Label(L10n.t("P4CAN Companion 项目", "P4CAN Companion project"), systemImage: "link")
            }
            Link(destination: URL(string: "https://github.com/dickwu/apple-design-skill")!) {
                Label(L10n.t("Apple Design Skill", "Apple Design Skill"), systemImage: "paintbrush.pointed")
            }
        } header: {
            Text(L10n.t("关于", "About"))
        } footer: {
            Text(L10n.t("与 Tesla, Inc. 无关联。CAN 注入有风险，仅限驻车或封闭场地使用。源自 P4CAN Companion（GPL-3.0）。",
                        "Not affiliated with Tesla, Inc. CAN injection is risky; parked or closed-course use only. Derived from P4CAN Companion (GPL-3.0)."))
        }
    }
}

// MARK: - Maintenance actions

private enum MaintenanceAction: String, CaseIterable, Identifiable {
    case reboot
    case resetSettings
    case resetNVSKeepBLE
    case factoryReset

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reboot: return L10n.t("重启设备", "Reboot device")
        case .resetSettings: return L10n.t("重置功能设置", "Reset feature settings")
        case .resetNVSKeepBLE: return L10n.t("重置设置 · 保留 S3XY", "Reset setup · keep S3XY")
        case .factoryReset: return L10n.t("恢复出厂设置", "Factory reset")
        }
    }

    var message: String {
        switch self {
        case .reboot:
            return L10n.t("设备将重启，连接会短暂中断；Wi-Fi 未开启自动加入时需手动重连。",
                          "The device will reboot and the link will drop briefly. Reconnect to Wi-Fi if Auto-Join is off.")
        case .resetSettings:
            return L10n.t("功能设置恢复默认；车型、Wi-Fi、S3XY 配对与 BUS OFF 证据保留。",
                          "Feature settings return to defaults. Vehicle, Wi-Fi, S3XY pairings and BUS OFF evidence are preserved.")
        case .resetNVSKeepBLE:
            return L10n.t("回到车型选择；车型、Wi-Fi、功能与诊断标记清除，S3XY 配对与映射保留。",
                          "Returns to profile setup. Vehicle, Wi-Fi, features and diagnostics are cleared; S3XY pairings and mappings are kept.")
        case .factoryReset:
            return L10n.t("清除全部设置、Wi-Fi 与 S3XY 配对，回到首次开箱设置。此操作不可撤销。",
                          "Erases all settings, Wi-Fi and S3XY pairings. Returns to first-run setup. This cannot be undone.")
        }
    }

    var path: String {
        switch self {
        case .reboot: return P4Route.systemReboot
        case .resetSettings: return P4Route.systemResetSettings
        case .resetNVSKeepBLE: return P4Route.systemResetNVSKeepBLE
        case .factoryReset: return P4Route.systemFactoryReset
        }
    }

    var symbol: String {
        switch self {
        case .reboot: return "arrow.clockwise"
        case .resetSettings: return "arrow.counterclockwise"
        case .resetNVSKeepBLE: return "externaldrive.badge.minus"
        case .factoryReset: return "trash"
        }
    }

    var isDestructive: Bool {
        switch self {
        case .factoryReset: return true
        default: return false
        }
    }
}

// MARK: - Connection screen

struct ConnectionSettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsGuide = false
    @State private var showsConsole = false

    private var activeTransportName: String {
        switch environment.activeTransport {
        case .wifi: return "Wi-Fi"
        case .bluetooth: return L10n.t("蓝牙", "Bluetooth")
        case .none: return "—"
        }
    }

    var body: some View {
        _ = environment.language
        return ScrollViewReader { proxy in
            List {
            Section {
                LabeledContent(L10n.t("连接", "Connection")) {
                    HStack(spacing: 8) {
                        LiveDot(
                            color: environment.isOnline ? .p4OK : .p4Err,
                            isLive: environment.isOnline && !environment.isShowingCachedData
                        )
                        Text(environment.isOnline ? L10n.t("在线", "Online") : L10n.t("离线", "Offline"))
                            .foregroundStyle(.primary)
                    }
                }
                LabeledContent(L10n.t("当前承载", "Active path"),
                               value: environment.isOnline ? activeTransportName : "—")
                if environment.isOnline, environment.activeTransport == .bluetooth {
                    LabeledContent(L10n.t("设备", "Device"), value: L10n.t("P4-CAN · 蓝牙直连", "P4-CAN · Bluetooth"))
                } else {
                    LabeledContent(L10n.t("Wi-Fi 地址", "Wi-Fi address"), value: environment.host)
                }
                if let date = environment.lastUpdated {
                    LabeledContent(L10n.t("最近同步", "Last sync"), value: L10n.dateTime(date))
                }
                if environment.isShowingCachedData, let cachedAt = environment.cachedAt {
                    LabeledContent(L10n.t("显示缓存", "Showing cache"), value: L10n.dateTime(cachedAt))
                }
            } header: {
                Text(L10n.t("链路状态", "Link status"))
            } footer: {
                Text(L10n.t("同一份设备数据，两种传输方式。Wi-Fi 与蓝牙同时可用时优先 Wi-Fi。",
                            "One device API, two transports. Wi-Fi is preferred whenever both are available."))
            }

            Section {
                ConnectionAddressForm(showGuideButton: false)
            } header: {
                Text(L10n.t("Wi-Fi · 优先", "Wi-Fi · preferred"))
            } footer: {
                Text(L10n.t("默认接入 P4-CAN 的 Wi-Fi 热点并使用 192.168.4.1。也可以填写 host:port 或完整的 http(s) 地址。",
                            "By default join the P4-CAN hotspot and use 192.168.4.1. A host:port or full http(s) address also works."))
            }

            BluetoothConnectionSection(link: environment.ble)
                .id("bluetooth-section")

            if let status = environment.accessStatus {
                Section(L10n.t("访问控制", "Access")) {
                    NavigationLink {
                        AccessSettingsView()
                    } label: {
                        IconRow(
                            title: L10n.t("连接密码", "Connection password"),
                            subtitle: status.configured
                                ? (status.authorized ? L10n.t("已设置 · 当前会话已授权", "Set · this session is authorized")
                                                     : L10n.t("已设置 · 需要输入密码", "Set · password required"))
                                : L10n.t("未设置", "Not set"),
                            systemImage: "lock.fill",
                            tint: P4Palette.indigo
                        )
                    }
                }
            }

            Section {
                Button {
                    Task { await environment.refreshOnce() }
                } label: {
                    Label(L10n.t("立即重新连接", "Reconnect now"), systemImage: "arrow.clockwise")
                }
                Button {
                    showsGuide = true
                } label: {
                    Label(L10n.t("连接引导", "Connection guide"), systemImage: "questionmark.circle")
                }
            } footer: {
                Text(L10n.t("如果设备刚刚重启，等它重新上线后会自动恢复轮询。",
                            "If the device just restarted, polling resumes automatically once it is back."))
            }

            Section {
                Button {
                    Haptics.impact()
                    showsConsole = true
                } label: {
                    Label(L10n.t("原版蓝牙车控台", "Original Bluetooth console"),
                          systemImage: "rectangle.inset.filled.and.person.filled")
                }
            } header: {
                Text(L10n.t("蓝牙专属功能", "Bluetooth-only features"))
            } footer: {
                Text(L10n.t("原版 v3.17.1 页面提供虚拟 S3XY 按键、蓝牙 OTA 与仪表台布局等完整功能。日常车控可直接使用本 App 的原生页面，它们同样支持蓝牙兜底。",
                            "The original v3.17.1 page provides virtual S3XY buttons, BLE OTA and cluster layout. Everyday controls use this app's native screens, which also work over Bluetooth."))
            }
        }
        .listStyle(.insetGrouped)
        .p4ListStyle()
        .navigationTitle(L10n.t("设备连接", "Device connection"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsGuide) { ConnectionGuideView() }
        .fullScreenCover(isPresented: $showsConsole) {
            NavigationStack {
                BluetoothConsoleView(link: environment.ble)
            }
        }
        .task {
            #if DEBUG
            // Screenshot hook: open the original feature console from the
            // unified connection screen.
            if ProcessInfo.processInfo.environment["P4CAN_BLE_CONSOLE"] == "1" {
                showsConsole = true
            }
            #endif
        }
        .task {
            #if DEBUG
            // Screenshot hook: scroll the unified connection page to the
            // Bluetooth section without needing input automation.
            if ProcessInfo.processInfo.environment["P4CAN_CONNECTION_SCROLL"] == "bluetooth" {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation { proxy.scrollTo("bluetooth-section", anchor: .top) }
            }
            #endif
        }
        }
    }
}

// MARK: - Connection form

/// Text field + action used both by the first-run empty state and the dedicated
/// connection screen. The field uses `.URL` keyboard but accepts hosts with a
/// port, which the URL keyboard can't type directly.
struct ConnectionAddressForm: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var hostField = ""
    @State private var showsGuide = false
    var showGuideButton = true

    private var trimmed: String {
        hostField.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(L10n.t("例如 192.168.4.1", "e.g. 192.168.4.1"), text: $hostField)
                .textFieldStyle(.roundedBorder)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(apply)
                .onAppear { hostField = environment.host }
                .onChange(of: environment.host) { _, next in
                    if next != trimmed { hostField = next }
                }
                .accessibilityLabel(L10n.t("设备 IP 地址", "Device IP address"))

            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        applyButton
                        if showGuideButton { guideButton }
                    }
                } else {
                    HStack(spacing: 12) {
                        applyButton
                        if showGuideButton { guideButton }
                    }
                }
            }

            Text(L10n.t("P4-CAN 热点通常是 192.168.4.1；不需要填写 http://。",
                        "The P4-CAN hotspot is usually 192.168.4.1. No http:// is needed."))
                .font(.footnote)
                .foregroundStyle(Color.nrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(isPresented: $showsGuide) { ConnectionGuideView() }
    }

    private var applyButton: some View {
        Button(action: apply) {
            Label(L10n.t("应用并连接", "Apply and connect"), systemImage: "arrow.right.circle.fill")
                .font(.body.weight(.semibold))
                .frame(minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .disabled(trimmed.isEmpty)
    }

    private var guideButton: some View {
        Button {
            showsGuide = true
        } label: {
            Text(L10n.t("连接引导", "Guide"))
                .font(.body.weight(.semibold))
                .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
    }

    private func apply() {
        guard !trimmed.isEmpty else { return }
        if trimmed == environment.host {
            Task { await environment.refreshOnce() }
        } else {
            _ = environment.updateHost(trimmed)
        }
        hostField = environment.host
    }
}
