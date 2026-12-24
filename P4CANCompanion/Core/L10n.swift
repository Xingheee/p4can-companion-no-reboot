import Foundation
import os
import UIKit

/// 应用内语言。`system` 跟随系统；`zh` 为简体（rawValue 沿用旧版保存的值）。
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case zh
    case zhHant = "zh-Hant"
    case en

    var id: String { rawValue }

    /// 语言自身的名称（用各自的文字书写，切错语言也认得出来）。
    var nativeName: String {
        switch self {
        case .system: return L10n.t("跟随系统", "System")
        case .zh: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }

    /// 选择器里的名称；跟随系统时附上当前系统对应的语言。
    var displayName: String {
        guard self == .system else { return nativeName }
        let current = L10n.systemLanguage.nativeName
        return L10n.t("跟随系统（\(current)）", "System (\(current))")
    }

    /// 按系统语言列表顺序取第一个中文或英文：繁体脚本（台湾、香港、澳门、粤语）用繁体，
    /// 其余中文用简体；列表里既没有中文也没有英文时用英文。
    static func preferred(from identifiers: [String]) -> AppLanguage {
        for identifier in identifiers {
            let language = Locale.Language(identifier: identifier)
            switch language.languageCode {
            case .chinese, .cantonese:
                return language.script == .hanTraditional ? .zhHant : .zh
            case .english:
                return .en
            default:
                continue
            }
        }
        return .en
    }
}

/// 界面外观（对齐固件网页 Settings → Appearance：跟随手机 / 浅色 / 深色）。
enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    @MainActor var displayName: String {
        switch self {
        case .system: return L10n.t("跟随手机", "Follow phone")
        case .light: return L10n.t("浅色", "Light")
        case .dark: return L10n.t("深色", "Dark")
        }
    }

    /// 网页原始的三段文案（全大写短标签）。
    @MainActor var shortName: String {
        switch self {
        case .system: return L10n.t("跟随", "AUTO")
        case .light: return L10n.t("浅色", "LIGHT")
        case .dark: return L10n.t("深色", "DARK")
        }
    }

    var userInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// 运行时文案切换。
///
/// - 源码里每条文案写简体与英文；繁体由简体经 `TraditionalChinese` 转换（含台湾用语）。
/// - 英文术语沿用固件网页（dashboard_source.html）的原文（Nag Killer / Auto Blinker / TLSSC …）。
/// - 状态加锁保存，View、网络客户端、快捷指令都可以调用；初始选择直接读 UserDefaults，
///   快捷指令在 App 未启动时也能拿到用户的设置。
enum L10n {
    static let defaultsKey = "p4can.language"

    private struct State {
        var selection: AppLanguage
        var resolved: AppLanguage
        var traditional: [String: String] = [:]

        init(selection: AppLanguage) {
            self.selection = selection
            self.resolved = selection == .system ? L10n.systemLanguage : selection
        }
    }

    /// 实时数值会拼出大量不同的句子，缓存到上限就清空。
    private static let cacheLimit = 4000

    private static let state = OSAllocatedUnfairLock(initialState: State(
        selection: AppLanguage(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .system
    ))

    /// 系统语言设置对应的界面语言。
    static var systemLanguage: AppLanguage { AppLanguage.preferred(from: Locale.preferredLanguages) }

    /// 用户选择（由 AppEnvironment 持久化）。
    static var selection: AppLanguage {
        get { state.withLock { $0.selection } }
        set {
            let next = State(selection: newValue)
            state.withLock { $0 = next }
        }
    }

    /// 实际生效的语言，不会是 `.system`。
    static var resolved: AppLanguage { state.withLock { $0.resolved } }

    static var isEnglish: Bool { resolved == .en }

    /// 日期、数字格式：跟随系统时沿用系统区域格式，手动选择时用对应语言。
    static var locale: Locale {
        switch selection {
        case .system: return .autoupdatingCurrent
        case .zh: return Locale(identifier: "zh-Hans")
        case .zhHant: return Locale(identifier: "zh-Hant")
        case .en: return Locale(identifier: "en")
        }
    }

    /// 按界面语言格式化日期时间。
    static func dateTime(_ value: Date,
                         date: Date.FormatStyle.DateStyle = .abbreviated,
                         time: Date.FormatStyle.TimeStyle = .standard) -> String {
        value.formatted(Date.FormatStyle(date: date, time: time).locale(locale))
    }

    /// 按界面语言取文案：简体原文、繁体转换结果或英文。
    static func t(_ zh: String, _ en: String) -> String {
        switch resolved {
        case .en: return en
        case .zhHant: return traditional(zh)
        case .zh, .system: return zh
        }
    }

    /// 只有中文原文的文本（固件字段表、设备错误提示）：繁体界面转成繁体，其余原样返回。
    static func chinese(_ text: String) -> String {
        resolved == .zhHant ? traditional(text) : text
    }

    private static func traditional(_ text: String) -> String {
        if let cached = state.withLock({ $0.traditional[text] }) { return cached }
        let converted = TraditionalChinese.convert(text)
        state.withLock { state in
            if state.traditional.count >= cacheLimit { state.traditional.removeAll(keepingCapacity: true) }
            state.traditional[text] = converted
        }
        return converted
    }
}
