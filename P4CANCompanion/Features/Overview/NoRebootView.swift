import SwiftUI

/// The No-Reboot tab: the one screen that explains and verifies the thing this
/// firmware fork exists for. It answers three questions in order:
/// 1. Is it on and are the two prerequisites met?
/// 2. What happens on the next power-on?
/// 3. What did the device actually report (cache, counters, errors)?
struct NoRebootView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var pendingEnable = false
    @State private var busy = false

    private var root: P4JSON? { environment.endpointValue(P4Route.feifanStatus) }
    private var telemetry: NoRebootTelemetry { NoRebootTelemetry(root: root) }

    var body: some View {
        _ = environment.language
        return NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: NRLayout.sectionSpacing) {
                        if !environment.isOnline && !telemetry.present {
                            offlineState
                        } else if telemetry.present {
                            diagnosticContent
                        } else if environment.feifanSupported == false {
                            unavailableState
                        } else {
                            loadingState
                        }
                    }
                    .padding(.horizontal, NRLayout.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                    .nrContentColumn()
                    .id("no-reboot-bottom")
                }
                .background(Color.p4Background.ignoresSafeArea())
                .refreshable { await loadOnce(probeLog: true) }
                .p4RootPage(L10n.t("免重启", "No-Reboot"))
                .task {
                    #if DEBUG
                    guard ProcessInfo.processInfo.environment["P4CAN_SCROLL"] == "bottom" else { return }
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo("no-reboot-bottom", anchor: .bottom)
                    }
                    #endif
                }
                .confirmationDialog(
                    L10n.t("开启 TLSSC 免重启？", "Turn on TLSSC no-reboot?"),
                    isPresented: $pendingEnable,
                    titleVisibility: .visible
                ) {
                    Button(L10n.t("开启", "Turn On")) {
                        Task { await setEnabled(true) }
                    }
                    Button(L10n.t("取消", "Cancel"), role: .cancel) {}
                } message: {
                    Text(L10n.t("它会缓存补丁后的 0x331，并在每次上电时提前补发。仅在已开启「封禁车辆」和「TLSSC 恢复」时生效；只在封闭场地使用。",
                                "It caches the patched 0x331 and replays it at power-on. It only works with Banned Car and TLSSC Restore on; use only on a closed course."))
                }
            }
        }
        .task {
            await loadOnce(probeLog: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await loadOnce(probeLog: false)
            }
        }
        .id(environment.language)
    }

    // MARK: - Content

    @ViewBuilder
    private var diagnosticContent: some View {
        let telemetry = telemetry
        if !environment.isOnline {
            NRInlineBanner(
                systemImage: "wifi.slash",
                title: L10n.t("离线 · 显示最近读数", "Offline · last reading"),
                message: L10n.t("下面的计数可能不是当前状态；连回设备后会自动刷新。",
                                "The counters below may be out of date. They refresh when the device is back.")
            )
        }

        NoRebootHeaderCard(
            telemetry: telemetry,
            busy: busy || !environment.isOnline,
            onToggle: { next in
                if next {
                    Haptics.warning()
                    pendingEnable = true
                } else {
                    Task { await setEnabled(false) }
                }
            }
        )

        prerequisitesSection(telemetry)

        VStack(alignment: .leading, spacing: 10) {
            NRSectionHeader(title: L10n.t("上电补发过程", "Power-on replay"))
            NRCard {
                VStack(alignment: .leading, spacing: 16) {
                    NRBootReplayRail(telemetry: telemetry)
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(L10n.t("缓存帧", "Cached frame"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.nrSecondaryText)
                        Spacer(minLength: 8)
                        Text(telemetry.formattedCacheHex)
                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                            .foregroundStyle(telemetry.cacheValid ? .primary : .secondary)
                            .textSelection(.enabled)
                            .multilineTextAlignment(.trailing)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                            .fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            NRSectionHeader(title: L10n.t("设备读数", "Device counters"),
                            detail: L10n.t("由固件计算，界面不推算", "Reported by firmware"))
            NRCard {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 126), spacing: 18)],
                          alignment: .leading, spacing: 18) {
                    NRReadout(title: L10n.t("车端 0x331", "Stock 0x331"),
                              value: "\(telemetry.stockRx)",
                              detail: L10n.t("收到的原车帧", "Frames from the car"))
                    NRReadout(title: L10n.t("补发成功", "Replayed"),
                              value: "\(telemetry.replayOk)",
                              detail: L10n.t("通过发送闸门", "Passed the TX gate"))
                    NRReadout(title: L10n.t("让位", "Yielded"),
                              value: "\(telemetry.replayBusy)",
                              detail: L10n.t("TX 忙时自动重试", "Retried on TX busy"))
                    NRReadout(title: L10n.t("失败", "Failed"),
                              value: "\(telemetry.replayFail)",
                              detail: L10n.t("下个周期重试", "Retried next period"))
                    NRReadout(title: L10n.t("跳过", "Skipped"),
                              value: "\(telemetry.replaySkip)",
                              detail: L10n.t("门控未放行的周期", "Periods held by gates"))
                    NRReadout(title: L10n.t("本轮补发", "This window"),
                              value: "\(telemetry.burst)",
                              detail: L10n.t("已发出的帧", "Frames sent this window"))
                }
            }
        }

        if let rows = diagnosticRows(telemetry), !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                NRSectionHeader(title: L10n.t("诊断", "Diagnostics"))
                NRCard {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            if index > 0 { Divider() }
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(row.label)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.nrSecondaryText)
                                Spacer(minLength: 12)
                                Text(row.value)
                                    .font(row.monospaced
                                          ? .system(.subheadline, design: .monospaced)
                                          : .subheadline)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 9)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            if environment.endpointValue(P4Route.eapNrStats) != nil {
                NRCard(padding: 0) {
                    NavigationLink {
                        EapNrLogView()
                    } label: {
                        HStack(spacing: 12) {
                            SettingsIcon(systemImage: "list.bullet.rectangle", tint: P4Palette.indigo)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.t("免重启动作日志", "No-reboot event log"))
                                    .font(.body.weight(.medium))
                                Text(L10n.t("上电、唤醒、开窗和补发受阻的最近记录", "Recent power-ups, wake-ups, windows and blocked replays"))
                                    .font(.caption)
                                    .foregroundStyle(Color.nrSecondaryText)
                            }
                            Spacer(minLength: 8)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(L10n.t("补发只能在车机读取配置之前抢到总线时接管；如果车端已先读取，仍需一次重启。以 stockRx、replayOk 和 cacheHex 三个读数为准。",
                        "Replay only wins when the bus comes up before the head unit reads its config. If the car read first, one reboot is still needed. Trust stockRx, replayOk and cacheHex."))
                .font(.footnote)
                .foregroundStyle(Color.nrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func prerequisitesSection(_ telemetry: NoRebootTelemetry) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            NRSectionHeader(title: L10n.t("前提", "Prerequisites"))
            NRCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        NRGateReadout(
                            title: L10n.t("封禁车辆", "Banned Car"),
                            isOn: telemetry.banned,
                            detail: L10n.t("仅限已被封禁的车辆", "For already-banned cars")
                        )
                        Divider().frame(height: 44)
                        NRGateReadout(
                            title: L10n.t("TLSSC 恢复", "TLSSC Restore"),
                            isOn: telemetry.restore,
                            detail: L10n.t("仅封禁车辆可启用", "Needs Banned Car")
                        )
                    }

                    if !telemetry.prereq {
                        NRInlineBanner(
                            systemImage: "exclamationmark.triangle",
                            title: L10n.t("其他开关尚未就绪", "Other switches are not ready"),
                            message: L10n.t("开启「封禁车辆」和「TLSSC 恢复」后，补发才会真正执行。",
                                            "Replay only runs after both Banned Car and TLSSC Restore are on.")
                        )
                    }

                    NavigationLink {
                        SafetyGatesView()
                    } label: {
                        HStack {
                            Label(L10n.t("配置安全前提", "Configure safety gates"),
                                  systemImage: "slider.horizontal.3")
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.nrTertiaryText)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(L10n.t("打开封禁车辆与 TLSSC 恢复开关", "Opens Banned Car and TLSSC Restore switches"))
                }
            }
        }
    }

    // MARK: - Loading / empty states

    private var loadingState: some View {
        NRCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(L10n.t("正在读取免重启状态…", "Reading no-reboot state…"))
                        .font(.subheadline.weight(.semibold))
                }
                Text(L10n.t("这里会显示 TLSSC 缓存、上电补发计数和前提开关。",
                            "This screen shows the TLSSC cache, power-on replay counters and prerequisite switches."))
                    .font(.footnote)
                    .foregroundStyle(Color.nrSecondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var unavailableState: some View {
        NRCard {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "shield.slash")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Color.nrSecondaryText)
                    .accessibilityHidden(true)
                Text(L10n.t("此固件没有免重启接口", "No-reboot API not available"))
                    .font(.title3.weight(.bold))
                Text(L10n.t("当前连接的是普通 P4-CAN 固件。刷入 P4can-No-Reboot 后，这里会显示 0x331 缓存与补发状态。",
                            "The connected device is running stock P4-CAN firmware. Flash P4can-No-Reboot and this page will show the 0x331 cache and replay state."))
                    .font(.subheadline)
                    .foregroundStyle(Color.nrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                NavigationLink {
                    ConnectionSettingsView()
                } label: {
                    Label(L10n.t("检查设备连接", "Check device connection"), systemImage: "network")
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.top, 2)
            }
        }
    }

    private var offlineState: some View {
        VStack(alignment: .leading, spacing: 14) {
            NRInlineBanner(
                systemImage: "wifi.slash",
                title: L10n.t("尚未连接设备", "No device connected"),
                message: L10n.t("免重启状态来自 P4can-No-Reboot 的 /api/feifan/status。先连接设备热点或检查地址。",
                                "No-reboot state comes from /api/feifan/status. Join the device hotspot or check the address first.")
            )
            NavigationLink {
                ConnectionSettingsView()
            } label: {
                Label(L10n.t("打开连接设置", "Open connection settings"), systemImage: "network")
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    // MARK: - Data

    private func loadOnce(probeLog: Bool) async {
        if probeLog {
            _ = await environment.refreshEndpoint(P4Route.eapNrStats)
        }
        _ = await environment.refreshEndpoint(P4Route.feifanStatus)
    }

    private func setEnabled(_ next: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await environment.command(
            next ? L10n.t("开启 TLSSC 免重启", "Turn on TLSSC no-reboot")
                 : L10n.t("关闭 TLSSC 免重启", "Turn off TLSSC no-reboot"),
            path: P4Route.feifanConfig,
            query: [P4Param("id", "eapNr"), P4Param("value", next ? "1" : "0")]
        )
        _ = await environment.refreshEndpoint(P4Route.feifanStatus)
    }

    private func diagnosticRows(_ telemetry: NoRebootTelemetry) -> [(label: String, value: String, tone: P4Tone, monospaced: Bool)]? {
        var rows: [(label: String, value: String, tone: P4Tone, monospaced: Bool)] = []
        rows.append((L10n.t("最近错误", "Last error"), errorText(telemetry.lastErrorName),
                     telemetry.lastErrorName.isEmpty || telemetry.lastErrorName == "OK" || telemetry.lastErrorName == "TX-busy"
                        ? .neutral : .warn, false))
        if let age = telemetry.lastReplayAgeSeconds {
            rows.append((L10n.t("最近补发", "Last replay"), L10n.t("\(age) 秒前", "\(age)s ago"), .neutral, true))
        }
        if let wake = telemetry.wakeRearms {
            rows.append((L10n.t("唤醒重开", "Wake re-arms"), "\(wake)", .neutral, true))
        }
        if let echo = telemetry.echoOk {
            let miss = telemetry.echoMissStreak ?? 0
            rows.append((L10n.t("回显成功 / 连续漏拍", "Echo ok / missed in a row"),
                         "\(echo) / \(miss)", miss > 0 ? .warn : .neutral, true))
        }
        if let wakeCount = telemetry.wakeCount {
            rows.append((L10n.t("唤醒次数", "Wake-ups"), "\(wakeCount)", .neutral, true))
        }
        if let active = telemetry.windowActive {
            rows.append((L10n.t("上电窗口", "Power-on window"),
                         active ? L10n.t("进行中", "Active") : L10n.t("已结束", "Ended"),
                         active ? .info : .neutral, false))
        }
        if let arm = telemetry.armReason, !arm.isEmpty {
            rows.append((L10n.t("本轮触发", "Armed by"), armReasonText(arm), .neutral, false))
        }
        if let end = telemetry.endReason, !end.isEmpty {
            rows.append((L10n.t("收尾原因", "Ended by"), endReasonText(end), .neutral, false))
        }
        return rows.isEmpty ? nil : rows
    }

    private func armReasonText(_ raw: String) -> String {
        switch raw {
        case "wake": return L10n.t("车辆唤醒", "Vehicle wake")
        case "poweron": return L10n.t("断电上电", "Power-on")
        default: return raw
        }
    }

    private func endReasonText(_ raw: String) -> String {
        switch raw {
        case "stock": return L10n.t("车端已接管", "Stock 0x331 took over")
        case "timeout": return L10n.t("60 秒到期", "60 s elapsed")
        case "max-frames": return L10n.t("达到 600 帧", "600 frames")
        case "bus-quiet": return L10n.t("总线又安静", "Bus went quiet")
        case "disabled": return L10n.t("已关闭", "Disabled")
        default: return raw
        }
    }

    private func errorText(_ raw: String) -> String {
        switch raw {
        case "", "OK": return L10n.t("无", "None")
        case "TX-busy": return L10n.t("发送忙 · 已让位", "TX busy · yielded")
        case "gate-closed": return L10n.t("发送门控关闭", "TX gate closed")
        case "send-failed": return L10n.t("发送失败", "Send failed")
        default: return raw
        }
    }
}

// MARK: - Header card

private struct NoRebootHeaderCard: View {
    let telemetry: NoRebootTelemetry
    let busy: Bool
    let onToggle: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NRCard {
            VStack(alignment: .leading, spacing: 15) {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 10) {
                        titleBlock
                        phaseChip
                    }
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        titleBlock
                        Spacer(minLength: 8)
                        phaseChip
                    }
                }

                Text(NRNoRebootPresentation.summary(telemetry.phase))
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("启用补发", "Replay at power-on"))
                            .font(.body.weight(.medium))
                        Text(telemetry.enabled ? L10n.t("已开启 · 设置保存在设备中", "On · stored on the device")
                            : L10n.t("已关闭", "Off"))
                            .font(.caption)
                            .foregroundStyle(Color.nrSecondaryText)
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: Binding(
                        get: { telemetry.enabled },
                        set: { next in onToggle(next) }
                    ))
                        .labelsHidden()
                        .disabled(busy)
                        .accessibilityLabel(L10n.t("TLSSC 免重启", "TLSSC no-reboot"))
                        .accessibilityHint(L10n.t("打开前会再次确认", "You'll be asked to confirm before turning on"))
                }
                .frame(minHeight: 44)
            }
        }
    }

    private var titleBlock: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("P4can-No-Reboot")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.nrSecondaryText)
                    .dynamicTypeSize(.xSmall ... .xxxLarge)
                Text(L10n.t("TLSSC 免重启", "TLSSC no-reboot"))
                    .font(.title3.weight(.bold))
            }
        }
    }

    private var phaseChip: some View {
        StatusChip(
            text: NRNoRebootPresentation.text(telemetry.phase),
            systemImage: NRNoRebootPresentation.symbol(telemetry.phase),
            tone: NRNoRebootPresentation.tone(telemetry.phase)
        )
    }
}

private struct NRGateReadout: View {
    let title: String
    let isOn: Bool
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(isOn ? Color.p4OK : Color.nrSecondaryText)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(isOn ? L10n.t("已开启", "On") : L10n.t("未开启", "Off"))
                .font(.caption.weight(.medium))
                .foregroundStyle(isOn ? Color.primary : Color.nrSecondaryText)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(Color.nrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Safety gates

/// Banned Car and TLSSC Restore are prerequisites for No-Reboot. They are
/// high-consequence switches, so they stay behind an explicit warning and are
/// written with the same query contract as the rest of the firmware API.
struct SafetyGatesView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var pending: Gate?

    private enum Gate: String, Identifiable {
        case banned
        case restore

        var id: String { rawValue }

        var title: String {
            switch self {
            case .banned: return L10n.t("封禁车辆", "Banned Car")
            case .restore: return L10n.t("TLSSC 恢复", "TLSSC Restore")
            }
        }

        var path: String {
            switch self {
            case .banned: return P4Route.featuresBanned
            case .restore: return P4Route.featuresTLSSCRestore
            }
        }

        var help: String {
            switch self {
            case .banned:
                return L10n.t("仅当车辆已被 Tesla 封禁或限制时开启；错误使用可能导致车辆被封禁。",
                              "Enable only for an already-banned or restricted car. Misuse may cause a ban.")
            case .restore:
                return L10n.t("对被封禁车辆尝试 TLSSC 恢复覆盖。必须先开启「封禁车辆」。",
                              "Attempts the TLSSC restore override for a banned car. Banned Car must be on first.")
            }
        }
    }

    private var banned: Bool { environment.featuresStatus?["banned"]?.boolValue ?? false }
    private var restore: Bool { environment.featuresStatus?["tlsscRestore"]?.boolValue ?? false }
    private var bannedSupported: Bool { environment.featuresStatus?["bannedSupported"]?.boolValue ?? false }
    private var restoreSupported: Bool {
        (environment.featuresStatus?["tlsscRestoreSupported"]?.boolValue ?? false) && banned
    }

    var body: some View {
        _ = environment.language
        return List {
            Section {
                gateRow(.banned, isOn: banned, supported: bannedSupported)
                gateRow(.restore, isOn: restore, supported: restoreSupported)
            } header: {
                Text(L10n.t("No-Reboot 前提", "No-Reboot prerequisites"))
            } footer: {
                Text(L10n.t("只有「封禁车辆」和「TLSSC 恢复」都开启时，TLSSC 免重启才会补发 0x331。仅在封闭场地使用。",
                            "TLSSC no-reboot replays 0x331 only when both Banned Car and TLSSC Restore are on. Closed course only."))
            }
        }
        .listStyle(.insetGrouped)
        .p4ListStyle()
        .navigationTitle(L10n.t("安全前提", "Safety gates"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            pending.map { L10n.t("开启「\($0.title)」？", "Turn on \($0.title)?") } ?? "",
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.t("我已知晓，仍然开启", "I Understand, Turn On"), role: .destructive) {
                if let gate = pending { Task { await write(gate, on: true) } }
                pending = nil
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) { pending = nil }
        } message: {
            Text(pending?.help ?? "")
        }
        .task { await environment.refreshFeatures() }
    }

    private func gateRow(_ gate: Gate, isOn: Bool, supported: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(gate.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(isOn ? L10n.t("已开启", "On") : L10n.t("未开启", "Off"))
                    .font(.caption)
                    .foregroundStyle(isOn ? Color.primary : Color.nrSecondaryText)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { isOn },
                set: { next in
                    if next {
                        Haptics.warning()
                        pending = gate
                    } else {
                        Task { await write(gate, on: false) }
                    }
                }
            ))
            .labelsHidden()
            .disabled(!supported || !environment.isOnline || environment.isBusy)
            .accessibilityLabel(gate.title)
        }
        .frame(minHeight: 44)
    }

    private func write(_ gate: Gate, on: Bool) async {
        let label = on ? L10n.t("开启\(gate.title)", "Turn on \(gate.title)")
                       : L10n.t("关闭\(gate.title)", "Turn off \(gate.title)")
        await environment.command(label, path: gate.path,
                                  query: [P4Param("enabled", on ? "1" : "0")])
        await environment.refreshFeatures()
        await environment.refreshEndpoint(P4Route.feifanStatus)
    }
}
