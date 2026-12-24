import SwiftUI

private extension P4Tone {
    var nrIsNeutral: Bool {
        if case .neutral = self { return true }
        return false
    }
}

/// Tokens for the No-Reboot companion refresh.
///
/// The app deliberately keeps Apple's semantic colours and text styles instead
/// of introducing a parallel palette. That means Light/Dark, Increase Contrast,
/// Bold Text and Dynamic Type stay correct for free. The only "brand" choices
/// below are spacing, corner radius and the rounded, tabular numerals used for
/// at-a-glance telemetry.
enum NRLayout {
    static let pagePadding: CGFloat = 20
    static let sectionSpacing: CGFloat = 28
    static let stackSpacing: CGFloat = 14
    static let cardPadding: CGFloat = 18
    static let cardRadius: CGFloat = 24
    static let maxContentWidth: CGFloat = 720
}

extension Color {
    /// Secondary copy that clears WCAG AA in both appearances. Composited
    /// against white: 9.29:1 (light); against #1C1C1E: 9.26:1 (dark).
    /// System `secondaryLabel` is Apple's UI default but measures ~3.3:1,
    /// so the new screens use this explicit semantic label for small copy.
    static var nrSecondaryText: Color { Color.primary.opacity(0.72) }

    /// Tertiary labels for non-essential captions. Worst case is 5.33:1 on
    /// white, still above 4.5:1 for 11 pt text.
    static var nrTertiaryText: Color { Color.primary.opacity(0.58) }
}

extension View {
    /// A centred, readable column for custom scroll content. Uses the container
    /// width (not the device idiom) so it also works in iPad Split View and
    /// Mac Catalyst windows.
    func nrContentColumn() -> some View {
        self
            .frame(maxWidth: NRLayout.maxContentWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Surfaces and headings

/// A content-layer card. Uses the shared card surface so light mode gets a
/// quiet elevation and dark mode uses the hairline border instead of shadow.
struct NRCard<Content: View>: View {
    var padding: CGFloat = NRLayout.cardPadding
    var cornerRadius: CGFloat = NRLayout.cardRadius
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .p4CardSurface(cornerRadius: cornerRadius)
    }
}

struct NRSectionHeader: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Color.nrSecondaryText)
                    .multilineTextAlignment(.trailing)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A compact label + value pair for an overview panel. No adornment unless the
/// value itself is in a warning state.
struct NRReadout: View {
    let title: String
    let value: String
    var unit: String? = nil
    var detail: String? = nil
    var valueColor: Color = .primary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.nrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    // At accessibility sizes a unit beside the number forces
                    // the number to truncate in a two-column grid. Let the unit
                    // sit on its own line instead; neither becomes abbreviated.
                    VStack(alignment: .leading, spacing: 1) {
                        valueText
                        if let unit {
                            Text(unit)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.nrSecondaryText)
                        }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        valueText
                        if let unit {
                            Text(unit)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.nrSecondaryText)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(Color.nrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var valueText: some View {
        Text(value)
            .font(.system(.title2, design: .rounded).weight(.bold))
            .monospacedDigit()
            .foregroundStyle(valueColor)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
    }
}

// MARK: - Instrument strip

private struct NRInstrumentValue: Identifiable {
    let id: String
    let title: String
    let value: String
    let unit: String?
}

/// Four live values, separated by hairlines rather than four nested cards.
/// If the available width or text size can't fit the strip, it falls back to
/// a readable two-column grid.
struct NRInstrumentStrip: View {
    let gear: String
    let speed: String
    let torque: String
    let battery: String

    private var values: [NRInstrumentValue] {
        [
            .init(id: "gear", title: L10n.t("挡位", "Gear"), value: gear, unit: nil),
            .init(id: "speed", title: L10n.t("车速", "Speed"), value: speed, unit: "km/h"),
            .init(id: "torque", title: L10n.t("扭矩", "Torque"), value: torque, unit: "N·m"),
            .init(id: "battery", title: L10n.t("电量", "Battery"), value: battery, unit: "%"),
        ]
    }

    var body: some View {
        NRCard(padding: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(values.enumerated()), id: \.element.id) { index, item in
                        cell(item)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if index < values.count - 1 {
                            Divider()
                                .frame(height: 38)
                                .padding(.horizontal, 10)
                                .accessibilityHidden(true)
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 18)],
                          alignment: .leading, spacing: 16) {
                    ForEach(values) { cell($0) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func cell(_ item: NRInstrumentValue) -> some View {
        NRReadout(title: item.title, value: item.value, unit: item.unit)
    }
}

// MARK: - Status and messages

/// A non-modal, in-place message. Used for offline preview, setup mode, and
/// prerequisites. Colour is paired with an icon and text, never on its own.
struct NRInlineBanner: View {
    let systemImage: String
    let title: String
    let message: String
    var tone: P4Tone = .warn

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tone.nrIsNeutral ? Color.nrSecondaryText : tone.color)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Color.nrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            (tone.nrIsNeutral ? Color(uiColor: .secondarySystemGroupedBackground) : tone.color.opacity(0.10)),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Quick toggles

/// A standard switch row for the handful of settings that are safe and useful
/// to change from the overview. Uses a real `Toggle` so VoiceOver, Switch
/// Control and keyboard access behave like every other iOS switch.
struct NRQuickToggle: View {
    let title: String
    let subtitle: String
    let systemImage: String
    var tint: Color = .p4Accent
    let isOn: Bool
    var isAvailable = true
    var isBusy = false
    let onChange: (Bool) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 12) {
            if !dynamicTypeSize.isAccessibilitySize {
                SettingsIcon(systemImage: systemImage, tint: tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(isAvailable ? subtitle : L10n.t("当前固件未提供此开关", "Not available on this firmware"))
                    .font(.caption)
                    .foregroundStyle(Color.nrSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .dynamicTypeSize(.xSmall ... .xxxLarge)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { isOn }, set: { onChange($0) }))
                .labelsHidden()
                .disabled(!isAvailable || isBusy)
                .accessibilityLabel(title)
                .accessibilityHint(subtitle)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

// MARK: - No-Reboot replay rail

/// Shared wording and semantics for the No-Reboot state. Centralising this is
/// important: the overview chip and the diagnostics page must never disagree
/// about what "ready" or "blocked" means.
@MainActor
enum NRNoRebootPresentation {
    static func text(_ phase: NoRebootTelemetry.Phase) -> String {
        switch phase {
        case .unavailable: return L10n.t("未知", "Unknown")
        case .off: return L10n.t("已关闭", "Off")
        case .blocked: return L10n.t("缺前提", "Needs setup")
        case .waitingForFirstFrame: return L10n.t("等待首帧", "Waiting")
        case .replaying: return L10n.t("补发中", "Replaying")
        case .ready: return L10n.t("已就绪", "Ready")
        case .fault: return L10n.t("需检查", "Check")
        }
    }

    static func symbol(_ phase: NoRebootTelemetry.Phase) -> String {
        switch phase {
        case .unavailable: return "questionmark.circle"
        case .off: return "power"
        case .blocked: return "exclamationmark.triangle"
        case .waitingForFirstFrame: return "hourglass"
        case .replaying: return "paperplane.fill"
        case .ready: return "checkmark.circle.fill"
        case .fault: return "exclamationmark.octagon"
        }
    }

    static func tone(_ phase: NoRebootTelemetry.Phase) -> P4Tone {
        switch phase {
        case .unavailable, .off: return .neutral
        case .blocked, .waitingForFirstFrame: return .warn
        case .replaying: return .info
        case .ready: return .ok
        case .fault: return .err
        }
    }

    static func summary(_ phase: NoRebootTelemetry.Phase) -> String {
        switch phase {
        case .unavailable:
            return L10n.t("固件没有返回 eapNr 状态。", "The firmware did not return eapNr status.")
        case .off:
            return L10n.t("已关闭。开启后，每次上电都会在车机读取前补发 0x331。",
                          "Off. When on, 0x331 is replayed at power-on before the head unit reads it.")
        case .blocked:
            return L10n.t("还需同时开启「封禁车辆」和「TLSSC 恢复」。",
                          "Also turn on Banned Car and TLSSC Restore.")
        case .waitingForFirstFrame:
            return L10n.t("等待车端发出第一条 0x331，拿到后才会缓存补丁帧。",
                          "Waiting for the car's first 0x331 before a patched frame can be cached.")
        case .replaying:
            return L10n.t("上电窗口内正在补发；车端自己开始发 0x331 后会自动让位。",
                          "Replaying inside the power-on window; it yields automatically once the car sends 0x331.")
        case .ready:
            return L10n.t("补丁帧已缓存。下次上电由固件提前补发，车机无需再自动重启。",
                          "The patched frame is cached. On the next power-on it is replayed early, without a head-unit reboot.")
        case .fault:
            return L10n.t("最近一次补发失败。打开诊断查看发送错误和计数。",
                          "The last replay failed. Open diagnostics to inspect the error and counters.")
        }
    }
}

/// The signature element of this app: a literal depiction of what
/// P4can-No-Reboot does at power-on — enable, satisfy prerequisites, cache the
/// patched 0x331, then replay it on the bus. Every state comes from the
/// device's `eapNr` reading; no step is animated or invented.
struct NRReplayStep: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let tone: P4Tone
    let isActive: Bool
}

struct NRBootReplayRail: View {
    let telemetry: NoRebootTelemetry

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var steps: [NRReplayStep] {
        let replaying = telemetry.windowActive == true
        return [
            .init(id: "enable",
                  title: L10n.t("启用", "On"),
                  detail: telemetry.enabled ? L10n.t("已开启", "On") : L10n.t("已关闭", "Off"),
                  symbol: "power",
                  tone: telemetry.enabled ? .ok : .neutral,
                  isActive: telemetry.enabled),
            .init(id: "prereq",
                  title: L10n.t("前提", "Ready"),
                  detail: telemetry.prereq ? L10n.t("已满足", "Met") : L10n.t("未满足", "Missing"),
                  symbol: "checklist",
                  tone: telemetry.prereq ? .ok : .warn,
                  isActive: telemetry.prereq),
            .init(id: "cache",
                  title: "0x331",
                  detail: telemetry.cacheValid ? L10n.t("已缓存", "Cached") : L10n.t("等待首帧", "Waiting"),
                  symbol: "internaldrive",
                  tone: telemetry.cacheValid ? .ok : .warn,
                  isActive: telemetry.cacheValid),
            .init(id: "replay",
                  title: L10n.t("补发", "Replay"),
                  detail: telemetry.replayOk > 0
                      ? L10n.t("\(telemetry.replayOk) 帧", "\(telemetry.replayOk) frames")
                      : (replaying ? L10n.t("进行中", "Active") : L10n.t("待命", "Armed")),
                  symbol: "paperplane",
                  tone: replaying ? .info : (telemetry.replayOk > 0 ? .ok : .neutral),
                  isActive: replaying || telemetry.replayOk > 0),
        ]
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                verticalRail
            } else {
                horizontalRail
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var horizontalRail: some View {
        ZStack(alignment: .top) {
            GeometryReader { geometry in
                Rectangle()
                    .fill(Color.primary.opacity(0.10))
                    .frame(height: 2)
                    .padding(.horizontal, geometry.size.width / 8)
                    .offset(y: 15)
                    .accessibilityHidden(true)
            }

            HStack(alignment: .top, spacing: 0) {
                ForEach(steps) { step in
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(step.tone.nrIsNeutral
                                      ? Color(uiColor: .tertiarySystemFill)
                                      : step.tone.color.opacity(0.14))
                            Image(systemName: step.symbol)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(step.tone.nrIsNeutral ? Color.nrSecondaryText : step.tone.color)
                        }
                        .frame(width: 32, height: 32)
                        .accessibilityHidden(true)

                        Text(step.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(step.detail)
                            .font(.caption2)
                            .foregroundStyle(Color.nrSecondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(minHeight: 84)
    }

    private var verticalRail: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(steps) { step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: step.symbol)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(step.tone.nrIsNeutral ? Color.nrSecondaryText : step.tone.color)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    Text(step.title)
                        .font(.subheadline.weight(.semibold))
                    Text(step.detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.nrSecondaryText)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var accessibilitySummary: String {
        let statuses = steps.map { "\($0.title)：\($0.detail)" }.joined(separator: "，")
        return L10n.t("上电补发流程。\(statuses)", "Power-on replay: \(statuses)")
    }
}
