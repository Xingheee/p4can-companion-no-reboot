import SwiftUI
import UIKit
import WidgetKit

#if !targetEnvironment(macCatalyst)
@preconcurrency import ActivityKit

/// 灵动岛 + 锁屏实时活动界面。
///
/// 设计约束：
/// - 只用文字、基本形状和车图，不放 SF Symbols，不加内容过渡；
/// - 车图必须小于所在区域：图片大于显示区域时系统可能不启动实时活动（ActivityKit 文档），模拟器不会出现。
///   因此资源按 3x 登记，并在 `VehicleArt` 里重画成固定尺寸的位图；紧凑与最小状态不放车图；
/// - 颜色全部显式指定，不依赖系统材质与深浅色；
/// - 锁屏卡片高度不超过 160 pt，改动布局后用 build/mock/LockScreenSizeProbe.swift 复测；
/// - 固件没有上报的数据（电量、续航等）不显示占位假值。
struct CanActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CanActivityAttributes.self) { context in
            LockScreenView(state: context.state, deviceName: context.attributes.deviceName, isStale: context.isStale)
                .activityBackgroundTint(Palette.card)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let text = Copy(language: state.language)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 4) {
                        GearBadge(gear: state.gear, size: 30, text: text)
                        VehicleArt(state: state, size: CGSize(width: 68, height: 24))
                    }
                    .padding(.leading, 4)
                    .unredacted()
                }
                DynamicIslandExpandedRegion(.center) {
                    TitleBlock(state: state, deviceName: context.attributes.deviceName, isStale: context.isStale, text: text)
                        .unredacted()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    EnergyBlock(state: state)
                        .padding(.trailing, 4)
                        .unredacted()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if state.buses.isEmpty {
                            WaitingText(text: text)
                        } else {
                            MetricRow(state: state, text: text)
                            BusRow(buses: state.buses, text: text)
                        }
                    }
                    .padding(.top, 4)
                    .unredacted()
                }
            } compactLeading: {
                GearBadge(gear: state.gear, size: 22, text: text).unredacted()
            } compactTrailing: {
                CompactValue(state: state).unredacted()
            } minimal: {
                GearBadge(gear: state.gear, size: 22, text: text).unredacted()
            }
            .keylineTint(gearTint(state.gear))
        }
    }
}

// MARK: - 锁屏

struct LockScreenView: View {
    let state: CanActivityAttributes.ContentState
    let deviceName: String
    let isStale: Bool

    var body: some View {
        let text = Copy(language: state.language)
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                GearBadge(gear: state.gear, size: 38, text: text)
                TitleBlock(state: state, deviceName: deviceName, isStale: isStale, text: text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !isStale { VehicleArt(state: state) }
                EnergyBlock(state: state)
            }
            if state.buses.isEmpty {
                WaitingText(text: text)
            } else {
                MetricRow(state: state, text: text)
                BusRow(buses: state.buses, text: text)
            }
            FeatureRow(state: state, text: text)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        // 系统以 placeholder 打码渲染时仍显示真实内容，复测用 build/mock/RedactionProbe.swift。
        .unredacted()
    }
}

// MARK: - 组件

enum Palette {
    static let card = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let cell = Color(red: 0.16, green: 0.16, blue: 0.18)
    static let label = Color(red: 0.66, green: 0.66, blue: 0.70)
    static let green = Color(red: 0.19, green: 0.82, blue: 0.35)
    static let orange = Color(red: 1.00, green: 0.62, blue: 0.04)
    static let red = Color(red: 1.00, green: 0.27, blue: 0.23)
    static let blue = Color(red: 0.04, green: 0.52, blue: 1.00)
    static let gray = Color(red: 0.45, green: 0.45, blue: 0.48)
}

/// 简体、繁体、英文文案：Widget 扩展拿不到 App 的语言设置，由 App 随状态传入。
/// 文案条数少，繁体直接手写，不引入 App 里的转换表。
struct Copy {
    let language: String?
    func t(_ zh: String, _ hant: String, _ en: String) -> String {
        switch language {
        case "en": return en
        case "zh-Hant": return hant
        default: return zh
        }
    }

    var stale: String { t("数据已过期，打开 App 刷新", "資料已過期，打開 App 重新整理", "Out of date. Open the app to refresh.") }
    var waiting: String { t("等待设备数据，确认手机已连上 P4 热点", "等待裝置資料，確認手機已連上 P4 熱點", "Waiting for the device. Check the phone is on the P4 Wi-Fi.") }
    var torque: String { t("扭矩", "扭矩", "Torque") }
    var active: String { t("已激活", "啟用中", "On") }
    var inactive: String { t("未激活", "未啟用", "Off") }
    var blink: String { t("爆闪", "爆閃", "Strobe") }
    var offline: String { t("离线", "離線", "Offline") }
    var on: String { t("开", "開", "on") }
    var off: String { t("关", "關", "off") }
    func buses(_ online: Int, _ total: Int) -> String { t("总线 \(online)/\(total)", "匯流排 \(online)/\(total)", "CAN \(online)/\(total)") }
    func gear(_ value: String?) -> String {
        guard let value else { return t("挡位未知", "檔位未知", "Gear unknown") }
        return t("挡位 \(value)", "檔位 \(value)", "Gear \(value)")
    }
}

/// 挡位徽章：P 灰、R 橙、N 蓝、D 绿；没有挡位信号时显示短横。
struct GearBadge: View {
    let gear: String
    let size: CGFloat
    let text: Copy

    var body: some View {
        let value = validGear(gear)
        ZStack {
            Circle().fill(gearTint(gear))
            Text(value ?? "–")
                .font(.system(size: size * 0.54, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text.gear(value))
    }
}

/// 「车辆外观」对应的侧视图；没有该组合时用车型图，都没有（或用户关掉车图）时不占位。
struct VehicleArt: View {
    let state: CanActivityAttributes.ContentState

    var size = CGSize(width: 84, height: 29)

    var body: some View {
        if let image = Self.bitmap(named: [state.vehicleVariant, state.vehicleArtwork], size: size) {
            Image(uiImage: image)
                .renderingMode(.original)
                .frame(width: size.width, height: size.height)
                .accessibilityHidden(true)
        }
    }

    /// 重画成 `size` 大小、3x 的普通位图：显示时不再依赖资源目录，尺寸也不会超过显示区域。
    static func bitmap(named names: [String?], size: CGSize) -> UIImage? {
        guard let source = names.lazy.compactMap({ $0 }).compactMap({ UIImage(named: $0) }).first,
              source.size.width > 0, source.size.height > 0 else { return nil }
        let scale = min(size.width / source.size.width, size.height / source.size.height)
        let fitted = CGSize(width: source.size.width * scale, height: source.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            source.draw(in: CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2,
                                   width: fitted.width, height: fitted.height))
        }
    }
}

/// 车型名 + 在线总线数与更新时间。
struct TitleBlock: View {
    let state: CanActivityAttributes.ContentState
    let deviceName: String
    let isStale: Bool
    let text: Copy

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(vehicleTitle(state, fallback: deviceName))
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundColor(isStale ? Palette.orange : Palette.label)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var subtitle: String {
        if isStale { return text.stale }
        let online = state.buses.filter(\.online).count
        let time = state.updatedAt.formatted(date: .omitted, time: .shortened)
        return "\(text.buses(online, state.buses.count)) · \(time)"
    }
}

/// 电量与续航；固件没有上报电量时不占位。
struct EnergyBlock: View {
    let state: CanActivityAttributes.ContentState

    var body: some View {
        if let soc = state.batterySoc {
            VStack(alignment: .trailing, spacing: 2) {
                Text(String(format: "%.0f%%", soc))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(socTint(soc))
                if let range = state.rangeKm {
                    Text(String(format: "%.0f km", range))
                        .font(.system(size: 11))
                        .foregroundColor(Palette.label)
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
    }
}

/// AP / NOA / 扭矩三格。
struct MetricRow: View {
    let state: CanActivityAttributes.ContentState
    let text: Copy

    var body: some View {
        HStack(spacing: 6) {
            cell("AP", onOff(state.apActive), tint: state.apActive == true ? Palette.green : .white)
            cell("NOA", onOff(state.noaActive), tint: state.noaActive == true ? Palette.green : .white)
            cell(text.torque, state.torque.map { String(format: "%.1f N·m", $0) } ?? "–", tint: .white)
        }
    }

    private func cell(_ title: String, _ value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11))
                .foregroundColor(Palette.label)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tint)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.cell))
        .accessibilityElement(children: .combine)
    }

    private func onOff(_ value: Bool?) -> String {
        guard let value else { return "–" }
        return value ? text.active : text.inactive
    }
}

/// 各路总线：状态点 + 总线名 + 每秒收帧数；离线时用文字写明，不只靠颜色。
struct BusRow: View {
    let buses: [CanBusActivityState]
    let text: Copy

    var body: some View {
        HStack(spacing: 6) {
            ForEach(buses) { bus in
                HStack(spacing: 4) {
                    Circle()
                        .fill(bus.online ? Palette.green : Palette.red)
                        .frame(width: 6, height: 6)
                    Text(bus.shortName ?? bus.name)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white)
                        .layoutPriority(1)
                    Spacer(minLength: 1)
                    Text(rate(bus))
                        .font(.system(size: 10))
                        .foregroundColor(bus.online ? Palette.label : Palette.red)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .background(Capsule().fill(Palette.cell))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func rate(_ bus: CanBusActivityState) -> String {
        guard bus.online else { return text.offline }
        guard let rate = bus.rxPerSecond else { return "" }
        return rate >= 1000 ? String(format: "%.1fk/s", Double(rate) / 1000) : "\(rate)/s"
    }
}

/// NAG / 爆闪 / TLSSC 三个功能开关。
struct FeatureRow: View {
    let state: CanActivityAttributes.ContentState
    let text: Copy

    var body: some View {
        HStack(spacing: 12) {
            item("NAG", on: state.nagEnabled)
            item(text.blink, on: state.blinkEnabled)
            item("TLSSC", on: state.tlsscEnabled)
            Spacer(minLength: 0)
        }
    }

    private func item(_ title: String, on: Bool) -> some View {
        HStack(spacing: 3) {
            Text(title).foregroundColor(Palette.label)
            Text(on ? text.on : text.off).foregroundColor(on ? Palette.blue : Palette.gray)
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// 还没收到设备数据时说明原因。
struct WaitingText: View {
    let text: Copy

    var body: some View {
        Text(text.waiting)
            .font(.system(size: 12))
            .foregroundColor(Palette.label)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 灵动岛紧凑区右侧：有电量显示电量，否则显示在线总线数。
struct CompactValue: View {
    let state: CanActivityAttributes.ContentState

    var body: some View {
        let online = state.buses.filter(\.online).count
        let value = state.batterySoc.map { String(format: "%.0f%%", $0) } ?? "\(online)/\(state.buses.count)"
        let tint = state.batterySoc.map(socTint) ?? (online == state.buses.count ? Palette.green : Palette.orange)
        Text(value)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(tint)
    }
}

private func socTint(_ soc: Double) -> Color {
    soc <= 20 ? Palette.red : (soc <= 30 ? Palette.orange : Palette.green)
}

/// 固件在无挡位信号时上报 UNKNOWN；此时不显示挡位字母。
private func validGear(_ gear: String) -> String? {
    let value = gear.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    guard ["P", "R", "N", "D"].contains(value) else { return nil }
    return value
}

private func gearTint(_ gear: String) -> Color {
    switch validGear(gear) {
    case "D": return Palette.green
    case "R": return Palette.orange
    case "N": return Palette.blue
    default: return Palette.gray
    }
}

private func vehicleTitle(_ state: CanActivityAttributes.ContentState, fallback: String) -> String {
    if let model = state.vehicleModel, !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return model
    }
    return fallback
}

#else

// MARK: - Mac Catalyst 回退

/// Mac 上没有灵动岛与锁屏实时活动（ActivityKit 不可用），
/// 扩展仍保留一个静态状态组件，用于「通知中心 / 桌面」查看连接说明。
struct CatalystStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "P4CANStatusWidget", provider: CatalystStatusProvider()) { _ in
            VStack(alignment: .leading, spacing: 4) {
                Label("P4-CAN", systemImage: "cable.connector")
                    .font(.caption.weight(.semibold))
                Text("控制台在 Mac 窗口中运行")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
        }
        .configurationDisplayName("P4-CAN 状态")
        .description("在 Mac 上快速打开 P4-CAN 控制台。")
        .supportedFamilies([.systemSmall])
    }
}

private struct CatalystStatusEntry: TimelineEntry {
    let date: Date
}

private struct CatalystStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> CatalystStatusEntry {
        CatalystStatusEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (CatalystStatusEntry) -> Void) {
        completion(CatalystStatusEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CatalystStatusEntry>) -> Void) {
        completion(Timeline(entries: [CatalystStatusEntry(date: Date())], policy: .never))
    }
}

#endif
