import SwiftUI

/// 后雾灯爆闪：开始后固件持续注入 0x273（后雾灯位），单次最长 30 秒，结束自动恢复。
///
/// 与固件契约：
/// - `GET  /api/rear-fog-strobe/stats` → active / remainingMs / totalMs / intervalMs / pulses /
///   txOk / txFail / stockFogOn / templateValid / frameAgeMs / stopReason
/// - `POST /api/rear-fog-strobe/start` → 409 表示已在运行或还没收到整车 0x273
/// - `POST /api/rear-fog-strobe/stop`
struct RearFogStrobeView: View {
    @Environment(AppEnvironment.self) private var environment

    /// 与功能列表共用同一份端点缓存。
    private var stats: P4JSON? { environment.endpointValue(P4Route.rearFogStrobeStats) }
    @State private var busy = false
    @State private var errorText: String?

    private let pollInterval: Duration = .milliseconds(500)

    private var object: [String: P4JSON] { stats?.objectValue ?? [:] }
    private var isActive: Bool { object["active"]?.boolValue ?? false }
    private var remainingMs: Int { Int(object["remainingMs"]?.intValue ?? 0) }
    private var totalMs: Int { max(Int(object["totalMs"]?.intValue ?? 30_000), 1) }
    private var intervalMs: Int { Int(object["intervalMs"]?.intValue ?? 100) }
    private var templateValid: Bool { object["templateValid"]?.boolValue ?? false }
    private var setupMode: Bool { object["setupMode"]?.boolValue ?? false }
    /// 触发方式：0 = 双击左滚轮（默认，0x3C2 page1 swcLeftPressed 上升沿 ×2），1 = 手动（仅 App/网页按钮）。
    /// 只有 3.35.3-sru1-all 起的固件返回 `trigger`；旧固件不显示触发方式分区。
    private var configSupported: Bool { object["trigger"] != nil }
    private var triggerMode: Int { Int(object["trigger"]?.intValue ?? 0) }
    private var gestureFlashes: Int { Int(object["gestureFlashes"]?.intValue ?? 20) }
    private var gestureHalfMs: Int { Int(object["gestureHalfMs"]?.intValue ?? 100) }
    private var gestureCount: Int { Int(object["gestureCount"]?.intValue ?? 0) }

    private var progress: Double {
        guard isActive else { return 0 }
        return min(max(1 - Double(remainingMs) / Double(totalMs), 0), 1)
    }

    private var stateText: String {
        if isActive { return L10n.t("运行中", "Running") }
        if setupMode { return L10n.t("Setup 模式不可用", "Unavailable in setup mode") }
        return templateValid ? L10n.t("待机（已收到 0x273）", "Idle (0x273 seen)")
            : L10n.t("等待 0x273 帧", "Waiting for 0x273")
    }

    private var stateTone: P4Tone {
        if isActive { return .ok }
        return templateValid ? .info : .warn
    }

    private var canStart: Bool {
        !isActive && !busy && templateValid && !setupMode
    }

    private var stopReasonText: String {
        switch object["stopReason"]?.stringValue {
        case "USER_STOP": return L10n.t("手动停止", "Stopped manually")
        case "TIMEOUT": return L10n.t("30 秒到时自动停止", "Auto-stopped after 30 s")
        case "NO_FRAME": return L10n.t("收不到整车 0x273，已停止", "Stopped: no 0x273 from the car")
        case "BURST_DONE": return L10n.t("手势连闪完成", "Gesture burst finished")
        default: return L10n.t("—", "—")
        }
    }

    var body: some View {
        List {
            Section {
                countdownCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            if configSupported {
                Section {
                    Picker(L10n.t("触发方式", "Trigger"), selection: Binding(
                        get: { triggerMode },
                        set: { value in Task { await setTrigger(value) } }
                    )) {
                        Text(L10n.t("双击左滚轮", "Double-press left wheel")).tag(0)
                        Text(L10n.t("手动", "Manual")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .disabled(busy)
                } header: {
                    Text(L10n.t("触发方式", "Trigger"))
                } footer: {
                    Text(triggerMode == 0
                         ? L10n.t("快速按两下左滚轮（0x3C2 page1 左侧滚轮按压位），触发一次 \(gestureFlashes) 下、\(gestureHalfMs) ms 半周期的连闪；爆闪中再双击一次立即停止。本页「开始爆闪」按钮仍然可用。设置保存在设备里，断电不丢。",
                                  "Double-press the left scroll wheel (0x3C2 page1 left-wheel press bit) to run \(gestureFlashes) flashes at a \(gestureHalfMs) ms half-period; double-press again while strobing to stop. The manual Start button still works. Stored on the device.")
                         : L10n.t("手动：仅由 App 或固件网页的按钮触发，单次最长 30 秒。改为「双击左滚轮」后，还会响应快速按两下左滚轮。",
                                  "Manual: started only from the App or firmware web page, up to 30 s. Choose Double-press left wheel to also respond to two quick presses of the left scroll wheel."))
                }
            }

            Section {
                Button {
                    Task { await start() }
                } label: {
                    HStack(spacing: Theme.spacing(1)) {
                        Spacer()
                        if busy { ProgressView().controlSize(.small) }
                        Label(isActive ? L10n.t("爆闪中…", "Strobing…") : L10n.t("开始爆闪", "Start strobe"),
                              systemImage: "light.beacon.max")
                            .font(.body.weight(.semibold))
                            .labelStyle(.titleAndIcon)
                        Spacer()
                    }
                }
                .tint(Color.accentColor)
                .disabled(!canStart)

                Button(role: .destructive) {
                    Task { await stop() }
                } label: {
                    HStack(spacing: Theme.spacing(1)) {
                        Spacer()
                        if busy { ProgressView().controlSize(.small) }
                        // 表单里的动作行按系统习惯只用文字，不再挂一个方块图标。
                        Text(L10n.t("停止", "Stop"))
                        Spacer()
                    }
                }
                .tint(Color.p4Err)
                .disabled(!isActive || busy)
            } footer: {
                Text(L10n.t("开始后立即注入 0x273，最长 30 秒后自动停止；停止后整车下一帧即恢复触发前的后雾灯状态。",
                            "Starts injecting 0x273 immediately, auto-stops after 30 s, and the car restores the previous fog state on its next frame."))
            }

            Section {
                // 顶部圆环下方已有「待机 / 爆闪中」胶囊，这里不再重复状态行。
                if configSupported {
                    LabeledContent(L10n.t("触发方式", "Trigger"),
                                   value: triggerMode == 0 ? L10n.t("双击左滚轮", "Double-press left wheel") : L10n.t("手动", "Manual"))
                    if triggerMode == 0 {
                        LabeledContent(L10n.t("手势次数", "Gesture count"), value: "\(gestureCount)")
                    }
                }
                LabeledContent(L10n.t("间隔", "Interval"), value: "\(intervalMs) ms")
                LabeledContent(L10n.t("发送 / 失败", "Sent / failed"),
                               value: "\(object["txOk"]?.intValue ?? 0) / \(object["txFail"]?.intValue ?? 0)")
                LabeledContent(L10n.t("触发前后雾灯", "Fog light before start"),
                               value: (object["stockFogOn"]?.boolValue ?? false)
                                   ? L10n.t("开", "On") : L10n.t("关", "Off"))
                if !isActive {
                    LabeledContent(L10n.t("上次结束", "Last stop reason"), value: stopReasonText)
                }
                if let age = environment.endpointAge(P4Route.rearFogStrobeStats) {
                    LabeledContent(L10n.t("数据", "Data"), value: freshnessText(age))
                        .foregroundStyle(age > 5 ? Color.p4Warn : Color.primary)
                }
            } header: {
                Text(L10n.t("运行状态", "Status"))
            }

            if let errorText {
                Section {
                    Label(errorText, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.p4Err)
                }
            }

            Section {
                Text(L10n.t("需要车辆上电、车身总线在线（能收到整车 0x273）。若一直停在「等待 0x273 帧」，说明这条总线没接或车型不发送该帧。",
                            "The car must be powered and the body bus online (0x273 must be received). If it stays on “Waiting for 0x273”, the bus or the frame is missing."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(L10n.t("后雾灯爆闪", "Rear Fog Strobe"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.p4Background, for: .navigationBar)
        .labelStyle(.p4Row)
        .scrollContentBackground(.hidden)
        .background(Color.p4Background.ignoresSafeArea())
        .overlay(alignment: .bottom) { ToastOverlay() }
        .task { await poll() }
    }

    private var countdownCard: some View {
        VStack(spacing: Theme.spacing(1.5)) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        isActive ? Color.p4OK : Color.secondary.opacity(0.35),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.4), value: progress)
                VStack(spacing: 2) {
                    Text(isActive ? String(format: "%.1f", Double(remainingMs) / 1000) : "30.0")
                        // 语义字号（.largeTitle 默认 34pt）随动态字体缩放，不写死 point size。
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    Text(isActive ? L10n.t("秒后自动停止", "s remaining") : L10n.t("单次上限 30 秒", "30 s max"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 150, height: 150)
            .padding(.top, Theme.spacing(1))

            StatusChip(text: stateText, systemImage: stateTone.symbol, tone: stateTone)
            Text(L10n.t("后雾灯 · 0x273 byte2 bit7", "Rear fog · 0x273 byte2 bit7"))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.bottom, Theme.spacing(1))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.spacing(1))
    }

    // MARK: - 读写

    private func poll() async {
        while !Task.isCancelled {
            if let value = await environment.refreshEndpoint(P4Route.rearFogStrobeStats) {
                if errorText != nil, value.objectValue?["ok"]?.boolValue == true {
                    errorText = nil
                }
            }
            try? await Task.sleep(for: pollInterval)
        }
    }

    private func freshnessText(_ age: TimeInterval) -> String {
        if age < 2 { return L10n.t("刚刚", "now") }
        if age < 60 { return L10n.t("\(Int(age)) s 前", "\(Int(age)) s ago") }
        return L10n.t("\(Int(age / 60)) 分钟前", "\(Int(age / 60)) min ago")
    }

    private func setTrigger(_ value: Int) async {
        guard !busy, value != triggerMode else { return }
        busy = true
        errorText = nil
        Haptics.impact()
        do {
            let reply = try await environment.api.post(P4Route.rearFogStrobeConfig,
                                                       query: [P4Param("trigger", String(value))])
            environment.storeEndpoint(P4Route.rearFogStrobeStats, reply)
            Haptics.success()
        } catch {
            errorText = AppEnvironment.friendly(error)
            Haptics.error()
        }
        busy = false
    }

    private func start() async {
        guard !busy else { return }
        busy = true
        errorText = nil
        Haptics.impact()
        do {
            let value = try await environment.api.post(P4Route.rearFogStrobeStart)
            environment.storeEndpoint(P4Route.rearFogStrobeStats, value)
            Haptics.success()
        } catch {
            // 409 的 body 就是原因（ALREADY_ACTIVE / NO_FRAME），不要再按 templateValid 猜：
            // Setup 模式下 start() 直接返回 false，猜法会给出完全错误的解释。
            switch (error as? P4APIError)?.deviceError {
            case "ALREADY_ACTIVE":
                errorText = L10n.t("上一次爆闪还没结束，请先停止。", "The previous run is still active; stop it first.")
            case "NO_FRAME":
                errorText = setupMode
                    ? L10n.t("Setup 模式下不能开始爆闪，请先完成车型配置。",
                             "Unavailable in setup mode; finish the vehicle profile first.")
                    : L10n.t("还没收到整车 0x273 帧：车辆需上电，车身总线在线。",
                             "No 0x273 frame from the car yet: power the car and check the body bus.")
            default:
                errorText = AppEnvironment.friendly(error)
            }
            Haptics.error()
        }
        busy = false
    }

    private func stop() async {
        guard !busy else { return }
        busy = true
        Haptics.impact()
        if let value = try? await environment.api.post(P4Route.rearFogStrobeStop) {
            environment.storeEndpoint(P4Route.rearFogStrobeStats, value)
            Haptics.success()
        } else {
            errorText = L10n.t("停止请求发送失败，请重试。", "Could not send the stop request. Try again.")
            Haptics.error()
        }
        busy = false
    }
}
